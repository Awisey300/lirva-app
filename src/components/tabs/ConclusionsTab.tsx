import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  AreaConclusion,
  AreaConclusionResult,
  EngagementRisk,
  SubstantiveTest,
  ControlTest,
  EngagementControl,
} from '@/types/database'

const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash', REC: 'Receivables', INV: 'Inventory', PPE: 'PPE',
  PAY: 'Payables', LON: 'Loans', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', GCN: 'Going concern', MOJ: 'Judgments',
  RPT: 'Reporting', EST: 'Estimates',
}

const FS_GROUPS: Record<string, string[]> = {
  Assets: ['CSH', 'REC', 'INV', 'PPE'],
  Liabilities: ['PAY', 'LON', 'PRV', 'LEA'],
  Equity: ['EQY'],
  'Revenue & Income': ['REV'],
  Expenses: ['PUR', 'EXP', 'PRL', 'TAX'],
  'Cross-cutting': ['GCN', 'MOJ', 'RPT', 'EST'],
}

interface Props { engagementId: number }

interface AreaSummary {
  area_code: string
  conclusion: AreaConclusion | null
  risks: EngagementRisk[]
  controlTests: ControlTest[]
  substantiveTests: SubstantiveTest[]
  controls: EngagementControl[]
}

export function ConclusionsTab({ engagementId }: Props) {
  const [conclusions, setConclusions] = useState<AreaConclusion[]>([])
  const [risks, setRisks] = useState<EngagementRisk[]>([])
  const [controls, setControls] = useState<EngagementControl[]>([])
  const [controlTests, setControlTests] = useState<ControlTest[]>([])
  const [substantiveTests, setSubstantiveTests] = useState<SubstantiveTest[]>([])
  const [loading, setLoading] = useState(true)
  const [expandedArea, setExpandedArea] = useState<string | null>(null)

  const fetchAll = useCallback(async () => {
    const [concRes, riskRes, ctrlRes, ctrlTestRes, subRes] = await Promise.all([
      supabase.from('area_conclusions').select('*').eq('engagement_id', engagementId),
      supabase.from('engagement_risks').select('*').eq('engagement_id', engagementId),
      supabase.from('engagement_controls').select('*').eq('engagement_id', engagementId),
      supabase.from('control_tests').select('*').eq('engagement_id', engagementId),
      supabase.from('substantive_tests').select('*').eq('engagement_id', engagementId),
    ])
    setConclusions((concRes.data as AreaConclusion[]) ?? [])
    setRisks((riskRes.data as EngagementRisk[]) ?? [])
    setControls((ctrlRes.data as EngagementControl[]) ?? [])
    setControlTests((ctrlTestRes.data as ControlTest[]) ?? [])
    setSubstantiveTests((subRes.data as SubstantiveTest[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('area_conclusions', fetchAll, `engagement_id=eq.${engagementId}`)

  function getAreaSummary(areaCode: string): AreaSummary {
    const areaControls = controls.filter(c => c.area_code === areaCode)
    const controlIds = new Set(areaControls.map(c => c.id))
    return {
      area_code: areaCode,
      conclusion: conclusions.find(c => c.area_code === areaCode) ?? null,
      risks: risks.filter(r => r.area_code === areaCode),
      controls: areaControls,
      controlTests: controlTests.filter(t => controlIds.has(t.control_id)),
      substantiveTests: substantiveTests.filter(t => t.area_code === areaCode),
    }
  }

  async function upsertConclusion(areaCode: string, field: string, value: unknown) {
    const existing = conclusions.find(c => c.area_code === areaCode)
    if (existing) {
      await supabase.from('area_conclusions').update({ [field]: value } as any).eq('id', existing.id)
    } else {
      await supabase.from('area_conclusions').insert({
        engagement_id: engagementId,
        area_code: areaCode,
        [field]: value,
      } as any)
    }
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading conclusions...</p>

  // Active areas: those that have any risks, controls or tests
  const activeAreas = new Set([
    ...risks.map(r => r.area_code),
    ...controls.map(c => c.area_code),
    ...substantiveTests.map(t => t.area_code),
    ...conclusions.map(c => c.area_code),
  ])

  const concludedCount = conclusions.filter(c => c.overall_conclusion).length
  const satisfactoryCount = conclusions.filter(c => c.overall_conclusion === 'Satisfactory').length
  const furtherWorkCount = conclusions.filter(c =>
    c.overall_conclusion === 'Further work required' || c.overall_conclusion === 'Unsatisfactory'
  ).length

  const conclusionColor = (c: string | null) =>
    c === 'Satisfactory' ? 'var(--accent)'
    : c === 'Satisfactory with reservations' ? '#e67e22'
    : c === 'Unsatisfactory' ? 'var(--danger)'
    : c === 'Further work required' ? '#e67e22'
    : 'var(--fg-muted)'

  return (
    <div>
      <h2 style={{ marginBottom: 8 }}>Area Conclusions</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 330.25 — Evaluate whether sufficient appropriate audit evidence has been obtained.{' '}
        {concludedCount} of {activeAreas.size} areas concluded.
      </p>

      {/* Summary */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{activeAreas.size}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Active areas</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>{satisfactoryCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Satisfactory</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: furtherWorkCount > 0 ? 'var(--danger)' : 'var(--fg)' }}>{furtherWorkCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Needs attention</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{activeAreas.size - concludedCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Outstanding</div>
        </div>
      </div>

      {activeAreas.size === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No areas with risks or tests found. Add risks and tests first.
        </div>
      ) : (
        Object.entries(FS_GROUPS).map(([groupName, areaCodes]) => {
          const groupAreas = areaCodes.filter(a => activeAreas.has(a))
          if (groupAreas.length === 0) return null
          return (
            <div key={groupName} style={{ marginBottom: 24 }}>
              <h3 style={{ marginBottom: 12, color: 'var(--fg-muted)', fontSize: 13, textTransform: 'uppercase', letterSpacing: '0.05em' }}>
                {groupName}
              </h3>
              <div style={{ display: 'grid', gap: 12 }}>
                {groupAreas.map(areaCode => {
                  const summary = getAreaSummary(areaCode)
                  const isOpen = expandedArea === areaCode
                  const ctCompleted = summary.controlTests.filter(t => t.status === 'Completed').length
                  const stCompleted = summary.substantiveTests.filter(t => t.status === 'Completed').length
                  const ctDeviations = summary.controlTests.reduce((n, t) => n + (t.deviations_found ?? 0), 0)
                  const stExceptions = summary.substantiveTests.reduce((n, t) => n + (t.exceptions_found ?? 0), 0)

                  return (
                    <div key={areaCode} className="card" style={{ padding: 0, overflow: 'hidden' }}>
                      <div
                        style={{
                          display: 'flex', justifyContent: 'space-between', alignItems: 'center',
                          padding: '12px 16px', cursor: 'pointer',
                          borderLeft: `4px solid ${conclusionColor(summary.conclusion?.overall_conclusion ?? null)}`,
                        }}
                        onClick={() => setExpandedArea(isOpen ? null : areaCode)}
                      >
                        <div>
                          <span style={{ fontWeight: 700, marginRight: 8 }}>{areaCode}</span>
                          <span style={{ fontWeight: 500 }}>{AREA_NAMES[areaCode]}</span>
                          <span style={{ marginLeft: 12, fontSize: 12, color: 'var(--fg-muted)' }}>
                            {summary.risks.length} risk{summary.risks.length !== 1 ? 's' : ''} ·{' '}
                            {summary.controls.length} control{summary.controls.length !== 1 ? 's' : ''} ·{' '}
                            {summary.substantiveTests.length} test{summary.substantiveTests.length !== 1 ? 's' : ''}
                          </span>
                        </div>
                        <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                          {summary.conclusion?.overall_conclusion ? (
                            <span className="badge" style={{ color: conclusionColor(summary.conclusion.overall_conclusion) }}>
                              {summary.conclusion.overall_conclusion}
                            </span>
                          ) : (
                            <span className="badge" style={{ color: 'var(--fg-muted)' }}>Not concluded</span>
                          )}
                          <span style={{ fontSize: 12 }}>{isOpen ? '▾' : '▸'}</span>
                        </div>
                      </div>

                      {isOpen && (
                        <div style={{ padding: '0 16px 16px', borderTop: '1px solid var(--border)' }}>
                          {/* Evidence summary */}
                          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 16, margin: '16px 0' }}>
                            <div style={{ padding: 12, background: 'var(--bg-subtle)', borderRadius: 'var(--radius)' }}>
                              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Controls testing</div>
                              <div style={{ fontSize: 14 }}>
                                {ctCompleted}/{summary.controlTests.length} completed ·{' '}
                                <span style={{ color: ctDeviations > 0 ? 'var(--danger)' : 'var(--accent)' }}>
                                  {ctDeviations} deviation{ctDeviations !== 1 ? 's' : ''}
                                </span>
                              </div>
                            </div>
                            <div style={{ padding: 12, background: 'var(--bg-subtle)', borderRadius: 'var(--radius)' }}>
                              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Substantive testing</div>
                              <div style={{ fontSize: 14 }}>
                                {stCompleted}/{summary.substantiveTests.length} completed ·{' '}
                                <span style={{ color: stExceptions > 0 ? '#e67e22' : 'var(--accent)' }}>
                                  {stExceptions} exception{stExceptions !== 1 ? 's' : ''}
                                </span>
                              </div>
                            </div>
                          </div>

                          {/* Conclusion fields */}
                          <div style={{ display: 'grid', gap: 12 }}>
                            <div>
                              <label>Controls reliance conclusion</label>
                              <textarea
                                value={summary.conclusion?.controls_reliance_conclusion ?? ''}
                                onChange={e => upsertConclusion(areaCode, 'controls_reliance_conclusion', e.target.value || null)}
                                rows={2}
                                placeholder="Summary of controls testing results and whether reliance is maintained..."
                              />
                            </div>
                            <div>
                              <label>Substantive testing conclusion</label>
                              <textarea
                                value={summary.conclusion?.substantive_conclusion ?? ''}
                                onChange={e => upsertConclusion(areaCode, 'substantive_conclusion', e.target.value || null)}
                                rows={2}
                                placeholder="Summary of substantive testing results..."
                              />
                            </div>
                            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
                              <div>
                                <label>Unadjusted misstatements (£)</label>
                                <input
                                  type="number"
                                  value={summary.conclusion?.unadjusted_misstatements ?? ''}
                                  onChange={e => upsertConclusion(areaCode, 'unadjusted_misstatements', e.target.value ? parseFloat(e.target.value) : 0)}
                                />
                              </div>
                              <div>
                                <label>Tolerable misstatement (£)</label>
                                <input
                                  type="number"
                                  value={summary.conclusion?.tolerable_misstatement ?? ''}
                                  onChange={e => upsertConclusion(areaCode, 'tolerable_misstatement', e.target.value ? parseFloat(e.target.value) : null)}
                                />
                              </div>
                              <div>
                                <label>Sufficient evidence?</label>
                                <select
                                  value={summary.conclusion?.sufficient_evidence == null ? '' : summary.conclusion.sufficient_evidence ? 'Yes' : 'No'}
                                  onChange={e => upsertConclusion(areaCode, 'sufficient_evidence', e.target.value === '' ? null : e.target.value === 'Yes')}
                                >
                                  <option value="">—</option>
                                  <option value="Yes">Yes</option>
                                  <option value="No">No</option>
                                </select>
                              </div>
                            </div>
                            <div>
                              <label>Overall conclusion</label>
                              <select
                                value={summary.conclusion?.overall_conclusion ?? ''}
                                onChange={e => upsertConclusion(areaCode, 'overall_conclusion', e.target.value || null)}
                                style={{ color: conclusionColor(summary.conclusion?.overall_conclusion ?? null) }}
                              >
                                <option value="">— Not concluded —</option>
                                {(['Satisfactory', 'Satisfactory with reservations', 'Unsatisfactory', 'Further work required'] as AreaConclusionResult[]).map(c => (
                                  <option key={c} value={c}>{c}</option>
                                ))}
                              </select>
                            </div>
                          </div>
                        </div>
                      )}
                    </div>
                  )
                })}
              </div>
            </div>
          )
        })
      )}
    </div>
  )
}
