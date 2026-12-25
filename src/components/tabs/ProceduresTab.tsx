import { useEffect, useState, useCallback, Fragment } from 'react'
import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'

// Types for library data (not in generated types — using (supabase.from as any) pattern)
interface LibraryProcedure {
  id: string
  area_code: string
  ptype: 'A' | 'D' | 'P'
  body: string
  sort: number
  responds_to: string | null
}

interface LibraryRisk {
  id: string
  area_code: string
  title: string
  sort: number
  risk_classification: string | null
  significant: boolean
  fraud_flag: boolean
  inherent_risk_factors: string | null
}

interface EngagementExclusion {
  id: number
  engagement_id: number
  item_type: 'risk' | 'procedure'
  item_id: string
  rationale: string
}

interface Props { engagementId: number }

const PTYPE_LABELS: Record<string, string> = {
  A: 'Analytical',
  D: 'Substantive detail',
  P: 'Pragmatic / other',
}

const PTYPE_COLORS: Record<string, string> = {
  A: '#8b5cf6',
  D: '#3b82f6',
  P: '#10b981',
}

type ExpandedState = Record<string, boolean>

export function ProceduresTab({ engagementId }: Props) {
  const [procedures, setProcedures] = useState<LibraryProcedure[]>([])
  const [risks, setRisks] = useState<LibraryRisk[]>([])
  const [exclusions, setExclusions] = useState<EngagementExclusion[]>([])
  const [loading, setLoading] = useState(true)
  const [areaFilter, setAreaFilter] = useState<string>('all')
  const [ptypeFilter, setPtypeFilter] = useState<string>('all')
  const [expanded, setExpanded] = useState<ExpandedState>({})
  const [convertingId, setConvertingId] = useState<string | null>(null)
  const [convertTarget, setConvertTarget] = useState<'substantive' | 'control'>('substantive')

  const fetchAll = useCallback(async () => {
    const [procRes, riskRes, exclRes] = await Promise.all([
      (supabase.from as any)('library_procedures').select('*').order('area_code').order('sort'),
      (supabase.from as any)('library_risks').select('*').order('area_code').order('sort'),
      (supabase.from as any)('engagement_exclusions')
        .select('*')
        .eq('engagement_id', engagementId)
        .eq('item_type', 'procedure'),
    ])
    setProcedures(procRes.data ?? [])
    setRisks(riskRes.data ?? [])
    setExclusions(exclRes.data ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])

  // Build a risk lookup
  const riskMap = new Map(risks.map(r => [r.id, r]))

  // Parse responds_to into array
  function getRespondingRisks(proc: LibraryProcedure): LibraryRisk[] {
    if (!proc.responds_to) return []
    return proc.responds_to
      .split(',')
      .map(id => id.trim())
      .map(id => riskMap.get(id))
      .filter((r): r is LibraryRisk => r != null)
  }

  // Check if a procedure is excluded for this engagement
  const excludedIds = new Set(exclusions.map(e => e.item_id))

  async function excludeProcedure(procId: string) {
    const rationale = prompt('Rationale for exclusion (ISA 315R documented judgement):')
    if (!rationale) return
    const { error } = await (supabase.from as any)('engagement_exclusions').insert({
      engagement_id: engagementId,
      item_type: 'procedure',
      item_id: procId,
      rationale,
    })
    if (error) alert(error.message)
    else fetchAll()
  }

  async function reinstateExclusion(procId: string) {
    const excl = exclusions.find(e => e.item_id === procId)
    if (!excl) return
    await (supabase.from as any)('engagement_exclusions').delete().eq('id', excl.id)
    fetchAll()
  }

  async function convertToTest(proc: LibraryProcedure) {
    if (convertTarget === 'substantive') {
      const respondingRisks = getRespondingRisks(proc)
      const { error } = await supabase.from('substantive_tests').insert({
        engagement_id: engagementId,
        area_code: proc.area_code,
        test_type: proc.ptype === 'A' ? 'Substantive analytical procedure' : 'Test of details',
        objective: `Respond to: ${respondingRisks.map(r => r.id).join(', ')}`,
        procedure_description: proc.body,
        assertions_covered: null,
        status: 'Planned',
      } as any)
      if (error) alert(error.message)
      else {
        setConvertingId(null)
        alert('Substantive test created — see the Substantive tab.')
      }
    } else {
      const { error } = await supabase.from('engagement_controls').insert({
        engagement_id: engagementId,
        area_code: proc.area_code,
        control_ref: `${proc.area_code}-C${Date.now() % 1000}`,
        control_description: proc.body,
        control_objective: `From library procedure ${proc.id}`,
        control_type: 'Detective',
        nature: 'Manual',
        frequency: 'Annually',
        design_effective: 'Not assessed',
        implementation_effective: 'Not assessed',
      } as any)
      if (error) alert(error.message)
      else {
        setConvertingId(null)
        alert('Control created — see the Controls tab.')
      }
    }
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading procedures library...</p>

  // Filter
  let filtered = procedures
  if (areaFilter !== 'all') filtered = filtered.filter(p => p.area_code === areaFilter)
  if (ptypeFilter !== 'all') filtered = filtered.filter(p => p.ptype === ptypeFilter)

  // Group by area
  const grouped = filtered.reduce<Record<string, LibraryProcedure[]>>((acc, p) => {
    ;(acc[p.area_code] ??= []).push(p)
    return acc
  }, {})

  // Active areas (those with procedures)
  const activeAreas = [...new Set(procedures.map(p => p.area_code))].sort()

  // Stats
  const totalProcs = procedures.length
  const excludedCount = excludedIds.size
  const activeProcs = totalProcs - excludedCount

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Procedures Library</h2>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 330 — Library audit procedures linked to identified risks. Convert procedures to engagement-level tests.
      </p>

      {/* Summary */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{totalProcs}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Library procedures</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>{activeProcs}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Active for engagement</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: excludedCount > 0 ? '#e67e22' : 'var(--fg)' }}>{excludedCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Excluded</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{risks.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Library risks</div>
        </div>
      </div>

      {/* Filters */}
      <div style={{ display: 'flex', gap: 12, marginBottom: 24, flexWrap: 'wrap' }}>
        <div>
          <label style={{ fontSize: 12 }}>Area</label>
          <select value={areaFilter} onChange={e => setAreaFilter(e.target.value)} style={{ fontSize: 13 }}>
            <option value="all">All areas ({totalProcs})</option>
            {activeAreas.map(a => {
              const count = procedures.filter(p => p.area_code === a).length
              return <option key={a} value={a}>{a} — {AREA_NAMES[a] ?? a} ({count})</option>
            })}
          </select>
        </div>
        <div>
          <label style={{ fontSize: 12 }}>Type</label>
          <select value={ptypeFilter} onChange={e => setPtypeFilter(e.target.value)} style={{ fontSize: 13 }}>
            <option value="all">All types</option>
            <option value="A">A — Analytical ({procedures.filter(p => p.ptype === 'A').length})</option>
            <option value="D">D — Substantive detail ({procedures.filter(p => p.ptype === 'D').length})</option>
            <option value="P">P — Pragmatic ({procedures.filter(p => p.ptype === 'P').length})</option>
          </select>
        </div>
      </div>

      {/* Procedure cards by area */}
      {Object.keys(grouped).length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No procedures match the current filter.
        </div>
      ) : (
        Object.entries(grouped).map(([area, areaProcs]) => (
          <div key={area} className="card" style={{ marginBottom: 16 }}>
            <div
              style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', cursor: 'pointer', marginBottom: expanded[area] ? 12 : 0 }}
              onClick={() => setExpanded(prev => ({ ...prev, [area]: !prev[area] }))}
            >
              <div>
                <span style={{ fontWeight: 700, marginRight: 8 }}>{area}</span>
                <span style={{ fontWeight: 500 }}>{AREA_NAMES[area] ?? area}</span>
                <span style={{ marginLeft: 12, fontSize: 12, color: 'var(--fg-muted)' }}>
                  {areaProcs.length} procedure{areaProcs.length !== 1 ? 's' : ''}
                  {areaProcs.some(p => excludedIds.has(p.id)) && (
                    <span style={{ color: '#e67e22', marginLeft: 4 }}>
                      · {areaProcs.filter(p => excludedIds.has(p.id)).length} excluded
                    </span>
                  )}
                </span>
                {ENTITY_AREAS.has(area) && (
                  <span className="badge" style={{ marginLeft: 8, fontSize: 10, color: '#e67e22' }}>Entity-level</span>
                )}
              </div>
              <span style={{ fontSize: 12 }}>{expanded[area] ? '▾' : '▸'}</span>
            </div>

            {expanded[area] && (
              <div style={{ display: 'grid', gap: 8 }}>
                {areaProcs.map(proc => {
                  const isExcluded = excludedIds.has(proc.id)
                  const respondingRisks = getRespondingRisks(proc)
                  const isConverting = convertingId === proc.id

                  return (
                    <div
                      key={proc.id}
                      style={{
                        padding: 12,
                        borderRadius: 'var(--radius)',
                        background: isExcluded ? 'var(--bg)' : 'var(--bg-subtle)',
                        opacity: isExcluded ? 0.5 : 1,
                        borderLeft: `3px solid ${PTYPE_COLORS[proc.ptype] ?? 'var(--border)'}`,
                      }}
                    >
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 6 }}>
                        <div>
                          <span style={{ fontWeight: 700, fontSize: 13, marginRight: 6 }}>{proc.id}</span>
                          <span className="badge" style={{ fontSize: 10, color: PTYPE_COLORS[proc.ptype] }}>
                            {proc.ptype} — {PTYPE_LABELS[proc.ptype]}
                          </span>
                          {isExcluded && (
                            <span className="badge" style={{ fontSize: 10, color: '#e67e22', marginLeft: 4 }}>Excluded</span>
                          )}
                        </div>
                        <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                          {!isExcluded ? (
                            <>
                              <button
                                className="btn"
                                style={{ fontSize: 11, padding: '3px 8px' }}
                                onClick={(e) => { e.stopPropagation(); setConvertingId(isConverting ? null : proc.id) }}
                              >
                                {isConverting ? '✕ Cancel' : '→ Convert'}
                              </button>
                              <button
                                className="btn"
                                style={{ fontSize: 11, padding: '3px 8px', color: '#e67e22' }}
                                onClick={(e) => { e.stopPropagation(); excludeProcedure(proc.id) }}
                              >
                                Exclude
                              </button>
                            </>
                          ) : (
                            <button
                              className="btn"
                              style={{ fontSize: 11, padding: '3px 8px', color: 'var(--accent)' }}
                              onClick={(e) => { e.stopPropagation(); reinstateExclusion(proc.id) }}
                            >
                              Reinstate
                            </button>
                          )}
                        </div>
                      </div>

                      <p style={{ fontSize: 13, lineHeight: 1.5, marginBottom: 8 }}>{proc.body}</p>

                      {/* Responds to */}
                      {respondingRisks.length > 0 && (
                        <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                          <span style={{ fontWeight: 600 }}>Responds to: </span>
                          {respondingRisks.map((r, i) => (
                            <Fragment key={r.id}>
                              {i > 0 && <span> · </span>}
                              <span
                                style={{
                                  color: r.significant ? '#e67e22' : r.risk_classification === 'Higher' ? '#3b82f6' : 'var(--fg-muted)',
                                  fontWeight: r.significant ? 700 : 400,
                                }}
                                title={r.title}
                              >
                                {r.id}
                                {r.significant && ' ⚠'}
                                {r.fraud_flag && ' 🔴'}
                              </span>
                            </Fragment>
                          ))}
                        </div>
                      )}

                      {/* Convert panel */}
                      {isConverting && (
                        <div style={{ marginTop: 8, padding: 12, background: 'var(--bg)', borderRadius: 'var(--radius)', border: '1px solid var(--border)' }}>
                          <div style={{ fontSize: 13, fontWeight: 600, marginBottom: 8 }}>Convert to engagement-level test</div>
                          <div style={{ display: 'flex', gap: 12, alignItems: 'center' }}>
                            <label style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 13, cursor: 'pointer' }}>
                              <input
                                type="radio"
                                name={`convert-${proc.id}`}
                                checked={convertTarget === 'substantive'}
                                onChange={() => setConvertTarget('substantive')}
                              />
                              Substantive test
                            </label>
                            <label style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 13, cursor: 'pointer' }}>
                              <input
                                type="radio"
                                name={`convert-${proc.id}`}
                                checked={convertTarget === 'control'}
                                onChange={() => setConvertTarget('control')}
                              />
                              Control
                            </label>
                            <button
                              className="btn btn-primary"
                              style={{ fontSize: 12, padding: '4px 12px', marginLeft: 'auto' }}
                              onClick={() => convertToTest(proc)}
                            >
                              Create {convertTarget === 'substantive' ? 'substantive test' : 'control'}
                            </button>
                          </div>
                        </div>
                      )}
                    </div>
                  )
                })}
              </div>
            )}
          </div>
        ))
      )}
    </div>
  )
}
