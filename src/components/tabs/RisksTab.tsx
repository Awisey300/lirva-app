import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  EngagementRisk,
  Assertion,
  InherentRisk,
  ControlRisk,
  PlannedResponse,
} from '@/types/database'

const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash', REC: 'Receivables', INV: 'Inventory', PPE: 'PPE',
  PAY: 'Payables', LON: 'Loans', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', GCN: 'Going concern', MOJ: 'Judgments',
  RPT: 'Reporting', EST: 'Estimates',
}

const ASSERTIONS: Assertion[] = [
  'Existence', 'Completeness', 'Accuracy', 'Valuation',
  'Rights & obligations', 'Presentation', 'Cut-off', 'Occurrence',
]

interface Props { engagementId: number }

const EMPTY = {
  area_code: 'REV',
  assertion: 'Completeness' as Assertion,
  risk_description: '',
  fraud_risk: false,
  inherent_risk: 'Higher' as InherentRisk,
  control_risk: 'Higher' as ControlRisk,
  planned_response: 'Combined' as PlannedResponse,
}

export function RisksTab({ engagementId }: Props) {
  const [risks, setRisks] = useState<EngagementRisk[]>([])
  const [loading, setLoading] = useState(true)
  const [showForm, setShowForm] = useState(false)
  const [form, setForm] = useState({ ...EMPTY })

  const fetchAll = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_risks')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('area_code')
      .order('assertion')
    setRisks((data as EngagementRisk[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_risks', fetchAll, `engagement_id=eq.${engagementId}`)

  async function addRisk() {
    if (!form.risk_description.trim()) return
    const { error } = await supabase.from('engagement_risks').insert({
      engagement_id: engagementId,
      area_code: form.area_code,
      assertion: form.assertion,
      risk_description: form.risk_description,
      fraud_risk: form.fraud_risk,
      inherent_risk: form.inherent_risk,
      control_risk: form.control_risk,
      planned_response: form.planned_response,
      status: 'Identified',
    })
    if (error) alert(error.message)
    else { setForm({ ...EMPTY }); setShowForm(false) }
  }

  async function updateRisk(id: number, field: string, value: unknown) {
    await supabase.from('engagement_risks').update({ [field]: value } as any).eq('id', id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading risks...</p>

  // Group by area
  const grouped = risks.reduce<Record<string, EngagementRisk[]>>((acc, r) => {
    ;(acc[r.area_code] ??= []).push(r)
    return acc
  }, {})

  const riskColor = (level: string) =>
    level === 'Significant' ? 'var(--danger)' : level === 'Higher' ? '#e67e22' : 'var(--accent)'

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Risk Register</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ Add risk</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 315R — Identified risks at assertion level. {risks.length} risk{risks.length !== 1 ? 's' : ''} across {Object.keys(grouped).length} area{Object.keys(grouped).length !== 1 ? 's' : ''}.
      </p>

      {/* Summary cards */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{risks.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Total risks</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--danger)' }}>
            {risks.filter(r => r.inherent_risk === 'Significant').length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Significant</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: '#e67e22' }}>
            {risks.filter(r => r.fraud_risk).length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Fraud risks</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>
            {risks.filter(r => r.status === 'Concluded').length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Concluded</div>
        </div>
      </div>

      {/* Add form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Identify a risk</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={form.area_code} onChange={e => setForm(f => ({ ...f, area_code: e.target.value }))}>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Assertion</label>
                <select value={form.assertion} onChange={e => setForm(f => ({ ...f, assertion: e.target.value as Assertion }))}>
                  {ASSERTIONS.map(a => <option key={a} value={a}>{a}</option>)}
                </select>
              </div>
              <div style={{ display: 'flex', alignItems: 'end', gap: 8 }}>
                <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                  <input type="checkbox" checked={form.fraud_risk} onChange={e => setForm(f => ({ ...f, fraud_risk: e.target.checked }))} />
                  Fraud risk (ISA 240)
                </label>
              </div>
            </div>
            <div>
              <label>Risk description</label>
              <textarea
                value={form.risk_description}
                onChange={e => setForm(f => ({ ...f, risk_description: e.target.value }))}
                rows={2}
                placeholder="Describe the identified risk..."
              />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Inherent risk</label>
                <select value={form.inherent_risk} onChange={e => setForm(f => ({ ...f, inherent_risk: e.target.value as InherentRisk }))}>
                  {(['Higher', 'Lower', 'Significant'] as InherentRisk[]).map(r => <option key={r} value={r}>{r}</option>)}
                </select>
              </div>
              <div>
                <label>Control risk</label>
                <select value={form.control_risk} onChange={e => setForm(f => ({ ...f, control_risk: e.target.value as ControlRisk }))}>
                  {(['Higher', 'Lower', 'Maximum'] as ControlRisk[]).map(r => <option key={r} value={r}>{r}</option>)}
                </select>
              </div>
              <div>
                <label>Planned response</label>
                <select value={form.planned_response} onChange={e => setForm(f => ({ ...f, planned_response: e.target.value as PlannedResponse }))}>
                  {(['Controls reliance', 'Substantive only', 'Combined'] as PlannedResponse[]).map(r => <option key={r} value={r}>{r}</option>)}
                </select>
              </div>
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addRisk}>Add risk</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {risks.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No risks identified yet. Add risks to generate test plans.
        </div>
      ) : (
        Object.entries(grouped).map(([area, areaRisks]) => (
          <div key={area} className="card" style={{ marginBottom: 16 }}>
            <h3 style={{ marginBottom: 12 }}>{area} — {AREA_NAMES[area] ?? area}</h3>
            <div style={{ overflowX: 'auto' }}>
              <table style={{ fontSize: 13 }}>
                <thead>
                  <tr>
                    <th>Assertion</th>
                    <th>Risk</th>
                    <th>IR</th>
                    <th>CR</th>
                    <th>Response</th>
                    <th>Status</th>
                  </tr>
                </thead>
                <tbody>
                  {areaRisks.map(r => (
                    <tr key={r.id}>
                      <td>
                        <span className="badge">{r.assertion}</span>
                        {r.fraud_risk && <span style={{ marginLeft: 4, fontSize: 10, color: 'var(--danger)', fontWeight: 700 }}>FRAUD</span>}
                      </td>
                      <td style={{ maxWidth: 300 }}>{r.risk_description}</td>
                      <td><span style={{ color: riskColor(r.inherent_risk), fontWeight: 600 }}>{r.inherent_risk}</span></td>
                      <td><span style={{ color: riskColor(r.control_risk), fontWeight: 600 }}>{r.control_risk}</span></td>
                      <td>
                        <select
                          value={r.planned_response}
                          onChange={e => updateRisk(r.id, 'planned_response', e.target.value)}
                          style={{ fontSize: 12, padding: '4px 8px' }}
                        >
                          {(['Controls reliance', 'Substantive only', 'Combined'] as PlannedResponse[]).map(p => <option key={p} value={p}>{p}</option>)}
                        </select>
                      </td>
                      <td>
                        <select
                          value={r.status}
                          onChange={e => updateRisk(r.id, 'status', e.target.value)}
                          style={{ fontSize: 12, padding: '4px 8px' }}
                        >
                          {(['Identified', 'Controls designed', 'Testing planned', 'Concluded'] as const).map(s => <option key={s} value={s}>{s}</option>)}
                        </select>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        ))
      )}
    </div>
  )
}
