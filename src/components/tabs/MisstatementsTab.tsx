import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type { EngagementMisstatement, MisstatementSummary, MisstatementType } from '@/types/database'

const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash', REC: 'Receivables', INV: 'Inventory', PPE: 'PPE',
  PAY: 'Payables', LON: 'Loans', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', GCN: 'Going concern', MOJ: 'Judgments',
  RPT: 'Reporting', EST: 'Estimates',
}

interface Props {
  engagementId: number
}

const EMPTY = {
  area_code: '',
  misstatement_type: 'Factual' as MisstatementType,
  description: '',
  amount_dr: '',
  amount_cr: '',
  tax_effect: '0',
}

export function MisstatementsTab({ engagementId }: Props) {
  const [items, setItems] = useState<EngagementMisstatement[]>([])
  const [summary, setSummary] = useState<MisstatementSummary | null>(null)
  const [newRow, setNewRow] = useState({ ...EMPTY })
  const [showForm, setShowForm] = useState(false)
  const [loading, setLoading] = useState(true)

  const fetchAll = useCallback(async () => {
    const [itemsRes, summaryRes] = await Promise.all([
      supabase
        .from('engagement_misstatements')
        .select('*')
        .eq('engagement_id', engagementId)
        .order('raised_at', { ascending: false }),
      supabase
        .from('v_misstatement_summary')
        .select('*')
        .eq('engagement_id', engagementId)
        .maybeSingle(),
    ])
    setItems((itemsRes.data as EngagementMisstatement[]) ?? [])
    if (summaryRes.data) setSummary(summaryRes.data as MisstatementSummary)
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_misstatements', fetchAll, `engagement_id=eq.${engagementId}`)

  async function addMisstatement() {
    if (!newRow.description.trim()) return
    const { error } = await supabase.from('engagement_misstatements').insert({
      engagement_id: engagementId,
      area_code: newRow.area_code || null,
      misstatement_type: newRow.misstatement_type,
      description: newRow.description,
      amount_dr: parseFloat(newRow.amount_dr) || 0,
      amount_cr: parseFloat(newRow.amount_cr) || 0,
      tax_effect: parseFloat(newRow.tax_effect) || 0,
      corrected: false,
    })
    if (error) alert(error.message)
    else { setNewRow({ ...EMPTY }); setShowForm(false) }
  }

  async function toggleCorrected(id: number, corrected: boolean) {
    await supabase.from('engagement_misstatements').update({
      corrected: !corrected,
      corrected_at: !corrected ? new Date().toISOString() : null,
    }).eq('id', id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading misstatements...</p>

  const exceeds = summary?.exceeds_materiality ?? false

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Misstatements</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ Record misstatement</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 450 — Track identified misstatements and evaluate their effect on the audit.
      </p>

      {/* Summary cards */}
      {summary && (
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(150px, 1fr))', gap: 16, marginBottom: 24 }}>
          <div className="card" style={{ padding: 16 }}>
            <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{summary.total_misstatements}</div>
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Total identified</div>
          </div>
          <div className="card" style={{ padding: 16, borderColor: exceeds ? 'var(--danger)' : undefined }}>
            <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: exceeds ? 'var(--danger)' : 'var(--fg)' }}>
              £{Math.abs(summary.uncorrected_total).toLocaleString()}
            </div>
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Uncorrected ({summary.uncorrected_count})</div>
          </div>
          <div className="card" style={{ padding: 16 }}>
            <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>
              £{Math.abs(summary.corrected_total).toLocaleString()}
            </div>
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Corrected</div>
          </div>
          <div className="card" style={{ padding: 16 }}>
            <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>
              {summary.uncorrected_pct_of_materiality != null ? `${summary.uncorrected_pct_of_materiality.toFixed(0)}%` : '—'}
            </div>
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>of Overall materiality</div>
          </div>
        </div>
      )}

      {exceeds && (
        <div style={{
          padding: '12px 16px', marginBottom: 20, borderRadius: 'var(--radius)',
          background: 'var(--danger-bg)', border: '1px solid var(--danger)',
          fontSize: 14, color: 'var(--danger)',
        }}>
          Uncorrected misstatements exceed overall materiality. The audit opinion may need modification (ISA 450.11).
        </div>
      )}

      {/* Add form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Record a misstatement</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={newRow.area_code} onChange={e => setNewRow(r => ({ ...r, area_code: e.target.value }))}>
                  <option value="">— Entity-level —</option>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Type</label>
                <select value={newRow.misstatement_type} onChange={e => setNewRow(r => ({ ...r, misstatement_type: e.target.value as MisstatementType }))}>
                  <option value="Factual">Factual</option>
                  <option value="Judgemental">Judgemental</option>
                  <option value="Projected">Projected</option>
                </select>
              </div>
            </div>
            <div>
              <label>Description</label>
              <textarea
                value={newRow.description}
                onChange={e => setNewRow(r => ({ ...r, description: e.target.value }))}
                rows={2}
                placeholder="Nature and cause of the misstatement..."
              />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Debit (£)</label>
                <input type="number" value={newRow.amount_dr} onChange={e => setNewRow(r => ({ ...r, amount_dr: e.target.value }))} placeholder="0" />
              </div>
              <div>
                <label>Credit (£)</label>
                <input type="number" value={newRow.amount_cr} onChange={e => setNewRow(r => ({ ...r, amount_cr: e.target.value }))} placeholder="0" />
              </div>
              <div>
                <label>Tax effect (£)</label>
                <input type="number" value={newRow.tax_effect} onChange={e => setNewRow(r => ({ ...r, tax_effect: e.target.value }))} placeholder="0" />
              </div>
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addMisstatement}>Record</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* Table */}
      {items.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No misstatements recorded yet.
        </div>
      ) : (
        <div style={{ overflowX: 'auto' }}>
          <table>
            <thead>
              <tr>
                <th>Area</th>
                <th>Type</th>
                <th>Description</th>
                <th style={{ textAlign: 'right' }}>Dr</th>
                <th style={{ textAlign: 'right' }}>Cr</th>
                <th style={{ textAlign: 'right' }}>Net</th>
                <th>Corrected</th>
              </tr>
            </thead>
            <tbody>
              {items.map(m => (
                <tr key={m.id} style={{ opacity: m.corrected ? 0.6 : 1 }}>
                  <td style={{ fontWeight: 500 }}>{m.area_code ?? 'Entity'}</td>
                  <td><span className="badge">{m.misstatement_type}</span></td>
                  <td style={{ maxWidth: 300 }}>{m.description}</td>
                  <td style={{ textAlign: 'right' }}>£{m.amount_dr.toLocaleString()}</td>
                  <td style={{ textAlign: 'right' }}>£{m.amount_cr.toLocaleString()}</td>
                  <td style={{ textAlign: 'right', fontWeight: 600 }}>£{m.net_impact.toLocaleString()}</td>
                  <td>
                    <button
                      className={`btn ${m.corrected ? '' : 'btn-primary'}`}
                      onClick={() => toggleCorrected(m.id, m.corrected)}
                      style={{ fontSize: 12, padding: '4px 10px' }}
                    >
                      {m.corrected ? 'Undo' : 'Mark corrected'}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  )
}
