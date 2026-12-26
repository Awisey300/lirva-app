import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type { EngagementAnalytic, AnalyticsStage } from '@/types/database'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'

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

const EMPTY_ROW = {
  area_code: '',
  metric: '',
  current_year: '',
  prior_year: '',
  budget: '',
  industry_benchmark: '',
  expectation: '',
  variance_explanation: '',
  significant: false,
  follow_up_action: '',
  stage: 'Planning' as AnalyticsStage,
}

export function AnalyticsTab({ engagementId }: Props) {
  const [analytics, setAnalytics] = useState<EngagementAnalytic[]>([])
  const [newRow, setNewRow] = useState({ ...EMPTY_ROW })
  const [loading, setLoading] = useState(true)
  const [showForm, setShowForm] = useState(false)
  const [stageFilter, setStageFilter] = useState<AnalyticsStage | 'All'>('All')

  const fetchAnalytics = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_analytics')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('created_at', { ascending: false })
    setAnalytics((data as EngagementAnalytic[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAnalytics() }, [fetchAnalytics])
  useRealtimeSubscription('engagement_analytics', fetchAnalytics, `engagement_id=eq.${engagementId}`)

  async function addAnalytic() {
    if (!newRow.metric.trim()) return
    const { error } = await supabase.from('engagement_analytics').insert({
      engagement_id: engagementId,
      area_code: newRow.area_code || null,
      metric: newRow.metric,
      current_year: newRow.current_year ? parseFloat(newRow.current_year) : null,
      prior_year: newRow.prior_year ? parseFloat(newRow.prior_year) : null,
      budget: newRow.budget ? parseFloat(newRow.budget) : null,
      industry_benchmark: newRow.industry_benchmark ? parseFloat(newRow.industry_benchmark) : null,
      expectation: newRow.expectation,
      variance_explanation: newRow.variance_explanation || null,
      significant: newRow.significant,
      follow_up_action: newRow.follow_up_action || null,
      stage: newRow.stage,
      performed_at: new Date().toISOString(),
    })
    if (error) alert(error.message)
    else { setNewRow({ ...EMPTY_ROW }); setShowForm(false) }
  }

  async function toggleSignificant(id: number, current: boolean) {
    await supabase.from('engagement_analytics').update({ significant: !current }).eq('id', id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading analytics...</p>

  const filtered = stageFilter === 'All' ? analytics : analytics.filter(a => a.stage === stageFilter)
  const significantCount = analytics.filter(a => a.significant).length

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Analytical procedures</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ Add analytic</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 520 — Planning and final analytics. {analytics.length} recorded, {significantCount} significant.
      </p>

      {/* Filter */}
      <div style={{ display: 'flex', gap: 8, marginBottom: 16 }}>
        {(['All', 'Planning', 'Final'] as const).map(s => (
          <button
            key={s}
            className="btn"
            onClick={() => setStageFilter(s)}
            style={{
              background: stageFilter === s ? 'var(--accent)' : undefined,
              color: stageFilter === s ? 'white' : undefined,
              borderColor: stageFilter === s ? 'var(--accent)' : undefined,
              fontSize: 13,
            }}
          >
            {s}
          </button>
        ))}
      </div>

      {/* New analytic form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>New analytical procedure</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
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
                <label>Stage</label>
                <select value={newRow.stage} onChange={e => setNewRow(r => ({ ...r, stage: e.target.value as AnalyticsStage }))}>
                  <option value="Planning">Planning</option>
                  <option value="Final">Final</option>
                </select>
              </div>
              <div>
                <label>Metric / ratio</label>
                <input
                  value={newRow.metric}
                  onChange={e => setNewRow(r => ({ ...r, metric: e.target.value }))}
                  placeholder="e.g. Gross margin %, Revenue growth..."
                />
              </div>
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 12 }}>
              <div>
                <label>Current year</label>
                <input type="number" value={newRow.current_year} onChange={e => setNewRow(r => ({ ...r, current_year: e.target.value }))} />
              </div>
              <div>
                <label>Prior year</label>
                <input type="number" value={newRow.prior_year} onChange={e => setNewRow(r => ({ ...r, prior_year: e.target.value }))} />
              </div>
              <div>
                <label>Budget</label>
                <input type="number" value={newRow.budget} onChange={e => setNewRow(r => ({ ...r, budget: e.target.value }))} />
              </div>
              <div>
                <label>Industry benchmark</label>
                <input type="number" value={newRow.industry_benchmark} onChange={e => setNewRow(r => ({ ...r, industry_benchmark: e.target.value }))} />
              </div>
            </div>
            <div>
              <label>Expectation</label>
              <textarea
                value={newRow.expectation}
                onChange={e => setNewRow(r => ({ ...r, expectation: e.target.value }))}
                rows={2}
                placeholder="What we expected and why..."
              />
            </div>
            <div>
              <label>Variance explanation</label>
              <textarea
                value={newRow.variance_explanation}
                onChange={e => setNewRow(r => ({ ...r, variance_explanation: e.target.value }))}
                rows={2}
                placeholder="Explanation for any variance from expectation..."
              />
            </div>
            <div style={{ display: 'flex', gap: 12, alignItems: 'center' }}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', marginBottom: 0 }}>
                <input
                  type="checkbox"
                  checked={newRow.significant}
                  onChange={e => setNewRow(r => ({ ...r, significant: e.target.checked }))}
                  style={{ width: 'auto' }}
                />
                <span style={{ fontSize: 14, color: 'var(--fg)' }}>Significant variance</span>
              </label>
            </div>
            {newRow.significant && (
              <div>
                <label>Follow-up action</label>
                <input
                  value={newRow.follow_up_action}
                  onChange={e => setNewRow(r => ({ ...r, follow_up_action: e.target.value }))}
                  placeholder="What substantive response is needed..."
                />
              </div>
            )}
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addAnalytic}>Add</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* Analytics table */}
      {filtered.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No analytics recorded{stageFilter !== 'All' ? ` for ${stageFilter} stage` : ''} yet.
        </div>
      ) : (
        <div style={{ overflowX: 'auto' }}>
          <table>
            <thead>
              <tr>
                <th>Area</th>
                <th>Metric</th>
                <th>CY</th>
                <th>PY</th>
                <th>Variance</th>
                <th>Stage</th>
                <th>Sig.</th>
                <th>Expectation</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map(a => {
                const variance = a.current_year != null && a.prior_year != null
                  ? a.current_year - a.prior_year
                  : null
                const pctChange = a.prior_year && variance != null
                  ? ((variance / Math.abs(a.prior_year)) * 100)
                  : null
                return (
                  <tr key={a.id}>
                    <td>
                      <span style={{ fontWeight: 500 }}>
                        {a.area_code ? `${a.area_code}` : 'Entity'}
                      </span>
                    </td>
                    <td>{a.metric}</td>
                    <td style={{ textAlign: 'right' }}>{a.current_year?.toLocaleString() ?? '—'}</td>
                    <td style={{ textAlign: 'right' }}>{a.prior_year?.toLocaleString() ?? '—'}</td>
                    <td style={{ textAlign: 'right', color: variance && variance < 0 ? 'var(--danger)' : 'var(--fg)' }}>
                      {variance != null ? (
                        <>
                          {variance.toLocaleString()}
                          {pctChange != null && (
                            <span style={{ fontSize: 11, color: 'var(--fg-muted)', marginLeft: 4 }}>
                              ({pctChange > 0 ? '+' : ''}{pctChange.toFixed(1)}%)
                            </span>
                          )}
                        </>
                      ) : '—'}
                    </td>
                    <td><span className="badge">{a.stage}</span></td>
                    <td>
                      <button
                        onClick={() => toggleSignificant(a.id, a.significant)}
                        style={{
                          background: 'none', border: 'none', cursor: 'pointer', fontSize: 16,
                          color: a.significant ? 'var(--danger)' : 'var(--border)',
                        }}
                        title={a.significant ? 'Significant — click to remove' : 'Click to mark significant'}
                      >
                        {a.significant ? '⚠' : '○'}
                      </button>
                    </td>
                    <td style={{ fontSize: 13, maxWidth: 200, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                      {a.expectation || '—'}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="analytics" />
    </div>
  )
}
