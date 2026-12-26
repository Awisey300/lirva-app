import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { fetchAllEngagementData, generatePDF, generateExcel } from '@/lib/generateAuditMemo'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import type {
  EngagementCompletionResponse,
  LibraryCompletionItem,
  CompletionResponse,
  EngagementTCWG,
  TCWGCommunicationType,
  TCWGMethod,
} from '@/types/database'

interface ResponseWithItem extends EngagementCompletionResponse {
  item: LibraryCompletionItem
}

interface Props {
  engagementId: number
}

type SubTab = 'checklist' | 'tcwg' | 'export'

export function CompletionTab({ engagementId }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('checklist')
  const [responses, setResponses] = useState<ResponseWithItem[]>([])
  const [tcwg, setTcwg] = useState<EngagementTCWG[]>([])
  const [loading, setLoading] = useState(true)
  const [showTcwgForm, setShowTcwgForm] = useState(false)
  const [exporting, setExporting] = useState<'pdf' | 'excel' | null>(null)
  const [tcwgForm, setTcwgForm] = useState({
    communication_type: 'Significant findings' as TCWGCommunicationType,
    subject: '',
    details: '',
    method: 'Letter' as TCWGMethod,
    communicated_to: '',
    communicated_at: new Date().toISOString().split('T')[0],
  })

  const fetchAll = useCallback(async () => {
    const [compRes, tcwgRes] = await Promise.all([
      supabase
        .from('engagement_completion')
        .select('*, item:library_completion_items!engagement_completion_item_id_fkey (*)')
        .eq('engagement_id', engagementId)
        .order('id'),
      supabase
        .from('engagement_tcwg')
        .select('*')
        .eq('engagement_id', engagementId)
        .order('communicated_at', { ascending: false }),
    ])
    if (compRes.data) setResponses(compRes.data as unknown as ResponseWithItem[])
    if (tcwgRes.data) setTcwg(tcwgRes.data as EngagementTCWG[])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_completion', fetchAll, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('engagement_tcwg', fetchAll, `engagement_id=eq.${engagementId}`)

  async function initChecklist() {
    const { data: items } = await supabase
      .from('library_completion_items')
      .select('id')
      .order('sort')
    if (items && items.length > 0) {
      await supabase.from('engagement_completion').insert(
        items.map(item => ({
          engagement_id: engagementId,
          item_id: item.id,
        }))
      )
      fetchAll()
    }
  }

  async function updateResponse(responseId: number, response: CompletionResponse, comments: string) {
    await supabase.from('engagement_completion').update({
      response,
      comments: comments || null,
      responded_at: new Date().toISOString(),
    }).eq('id', responseId)
  }

  async function addTcwg() {
    if (!tcwgForm.subject.trim()) return
    const { error } = await supabase.from('engagement_tcwg').insert({
      engagement_id: engagementId,
      communication_type: tcwgForm.communication_type,
      subject: tcwgForm.subject,
      details: tcwgForm.details || null,
      method: tcwgForm.method,
      communicated_to: tcwgForm.communicated_to,
      communicated_at: tcwgForm.communicated_at,
      response_received: false,
    })
    if (error) alert(error.message)
    else {
      setTcwgForm({ communication_type: 'Significant findings', subject: '', details: '', method: 'Letter', communicated_to: '', communicated_at: new Date().toISOString().split('T')[0] })
      setShowTcwgForm(false)
    }
  }

  async function markResponseReceived(id: number, summary: string) {
    await supabase.from('engagement_tcwg').update({
      response_received: true,
      response_summary: summary || null,
      response_date: new Date().toISOString().split('T')[0],
    }).eq('id', id)
  }

  async function handleExport(format: 'pdf' | 'excel') {
    setExporting(format)
    try {
      const data = await fetchAllEngagementData(engagementId)
      if (format === 'pdf') {
        generatePDF(data)
      } else {
        generateExcel(data)
      }
    } catch (err: any) {
      alert(`Export error: ${err.message}`)
    }
    setExporting(null)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading completion...</p>

  // Group checklist by category
  const grouped = responses.reduce<Record<string, ResponseWithItem[]>>((acc, r) => {
    const cat = r.item?.category ?? 'Other'
    ;(acc[cat] ??= []).push(r)
    return acc
  }, {})

  const blockingItems = responses.filter(r => r.item?.blocks_signoff && r.response !== 'Yes')
  const answeredCount = responses.filter(r => r.response).length

  return (
    <div>
      <h2 style={{ marginBottom: 8 }}>Completion</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 700 — Completion procedures and communications with TCWG (ISA 260).
      </p>

      {/* Sub-tab toggle */}
      <div style={{ display: 'flex', gap: 0, borderBottom: '2px solid var(--border)', marginBottom: 24 }}>
        {([
          { key: 'checklist' as SubTab, label: `Completion checklist (${answeredCount}/${responses.length})` },
          { key: 'tcwg' as SubTab, label: `TCWG communications (${tcwg.length})` },
          { key: 'export' as SubTab, label: '📄 Export audit memo' },
        ]).map(t => (
          <button
            key={t.key}
            onClick={() => setSubTab(t.key)}
            style={{
              padding: '8px 16px', fontSize: 13, fontWeight: 500,
              background: 'none', border: 'none',
              borderBottom: subTab === t.key ? '2px solid var(--accent)' : '2px solid transparent',
              color: subTab === t.key ? 'var(--accent)' : 'var(--fg-muted)',
              cursor: 'pointer', marginBottom: -2,
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* CHECKLIST */}
      {subTab === 'checklist' && (
        <>
          {responses.length === 0 ? (
            <div className="card" style={{ textAlign: 'center', padding: 48 }}>
              <p style={{ color: 'var(--fg-muted)', marginBottom: 16 }}>
                No completion checklist started. Initialise to populate the ISA items.
              </p>
              <button className="btn btn-primary" onClick={initChecklist}>
                Start completion checklist
              </button>
            </div>
          ) : (
            <>
              {blockingItems.length > 0 && (
                <div style={{
                  padding: '12px 16px', marginBottom: 20, borderRadius: 'var(--radius)',
                  background: 'var(--danger-bg)', border: '1px solid var(--danger)',
                  fontSize: 13,
                }}>
                  <strong style={{ color: 'var(--danger)' }}>{blockingItems.length} sign-off blocker{blockingItems.length > 1 ? 's' : ''}</strong>
                  <span style={{ color: 'var(--fg-muted)' }}> — these must be confirmed before the engagement can be signed off.</span>
                </div>
              )}

              {Object.entries(grouped).map(([category, items]) => (
                <div key={category} className="card" style={{ marginBottom: 16 }}>
                  <h3 style={{ marginBottom: 12 }}>{category}</h3>
                  <div style={{ display: 'grid', gap: 10 }}>
                    {items.map(r => (
                      <div key={r.id} style={{
                        display: 'grid',
                        gridTemplateColumns: '1fr 120px 1fr',
                        gap: 12,
                        alignItems: 'start',
                        padding: '8px 0',
                        borderBottom: '1px solid var(--border)',
                      }}>
                        <div>
                          <span style={{ fontSize: 14 }}>{r.item?.question}</span>
                          {r.item?.blocks_signoff && (
                            <span style={{ display: 'inline-block', marginLeft: 6, fontSize: 10, color: 'var(--danger)', fontWeight: 600 }}>
                              BLOCKS SIGN-OFF
                            </span>
                          )}
                          {r.item?.isa_ref && (
                            <span style={{ display: 'block', fontSize: 11, color: 'var(--fg-muted)', marginTop: 2 }}>
                              {r.item.isa_ref}
                            </span>
                          )}
                        </div>
                        <select
                          value={r.response ?? ''}
                          onChange={e => updateResponse(r.id, e.target.value as CompletionResponse, r.comments ?? '')}
                          style={{ fontSize: 13 }}
                        >
                          <option value="">—</option>
                          <option value="Yes">Yes</option>
                          <option value="No">No</option>
                          <option value="N/A">N/A</option>
                        </select>
                        <input
                          value={r.comments ?? ''}
                          placeholder="Comments..."
                          onChange={e => updateResponse(r.id, r.response as CompletionResponse, e.target.value)}
                          style={{ fontSize: 13 }}
                        />
                      </div>
                    ))}
                  </div>
                </div>
              ))}
            </>
          )}
        </>
      )}

      {/* TCWG */}
      {subTab === 'tcwg' && (
        <>
          <div style={{ display: 'flex', justifyContent: 'flex-end', marginBottom: 16 }}>
            <button className="btn btn-primary" onClick={() => setShowTcwgForm(true)}>+ Add communication</button>
          </div>

          {showTcwgForm && (
            <div className="card" style={{ marginBottom: 24 }}>
              <h3 style={{ marginBottom: 12 }}>Record TCWG communication</h3>
              <div style={{ display: 'grid', gap: 12 }}>
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                  <div>
                    <label>Type</label>
                    <select value={tcwgForm.communication_type} onChange={e => setTcwgForm(f => ({ ...f, communication_type: e.target.value as TCWGCommunicationType }))}>
                      {['Planned scope and timing', 'Significant findings', 'Independence', 'Significant deficiencies', 'Uncorrected misstatements', 'Other'].map(t => (
                        <option key={t} value={t}>{t}</option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label>Method</label>
                    <select value={tcwgForm.method} onChange={e => setTcwgForm(f => ({ ...f, method: e.target.value as TCWGMethod }))}>
                      {['Letter', 'Meeting', 'Email', 'Report', 'Other'].map(m => (
                        <option key={m} value={m}>{m}</option>
                      ))}
                    </select>
                  </div>
                </div>
                <div>
                  <label>Subject</label>
                  <input value={tcwgForm.subject} onChange={e => setTcwgForm(f => ({ ...f, subject: e.target.value }))} placeholder="Subject of communication..." />
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                  <div>
                    <label>Communicated to</label>
                    <input value={tcwgForm.communicated_to} onChange={e => setTcwgForm(f => ({ ...f, communicated_to: e.target.value }))} placeholder="Recipient name(s)..." />
                  </div>
                  <div>
                    <label>Date</label>
                    <input type="date" value={tcwgForm.communicated_at} onChange={e => setTcwgForm(f => ({ ...f, communicated_at: e.target.value }))} />
                  </div>
                </div>
                <div>
                  <label>Details</label>
                  <textarea value={tcwgForm.details} onChange={e => setTcwgForm(f => ({ ...f, details: e.target.value }))} rows={3} placeholder="Summary of matters communicated..." />
                </div>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button className="btn btn-primary" onClick={addTcwg}>Add</button>
                  <button className="btn" onClick={() => setShowTcwgForm(false)}>Cancel</button>
                </div>
              </div>
            </div>
          )}

          {tcwg.length === 0 ? (
            <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
              No TCWG communications recorded yet.
            </div>
          ) : (
            <div style={{ display: 'grid', gap: 12 }}>
              {tcwg.map(c => (
                <div key={c.id} className="card">
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 8 }}>
                    <div>
                      <span className="badge" style={{ marginRight: 8 }}>{c.communication_type}</span>
                      <span className="badge">{c.method}</span>
                    </div>
                    <span style={{ fontSize: 12, color: 'var(--fg-muted)', whiteSpace: 'nowrap' }}>
                      {new Date(c.communicated_at).toLocaleDateString('en-GB')}
                    </span>
                  </div>
                  <div style={{ fontWeight: 500, marginBottom: 4 }}>{c.subject}</div>
                  {c.details && <div style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 8 }}>{c.details}</div>}
                  <div style={{ fontSize: 13 }}>
                    <span style={{ color: 'var(--fg-muted)' }}>To:</span> {c.communicated_to}
                  </div>
                  <div style={{ marginTop: 8, paddingTop: 8, borderTop: '1px solid var(--border)' }}>
                    {c.response_received ? (
                      <div style={{ fontSize: 13 }}>
                        <span className="badge">Response received</span>
                        {c.response_summary && <span style={{ marginLeft: 8, color: 'var(--fg-muted)' }}>{c.response_summary}</span>}
                      </div>
                    ) : (
                      <button
                        className="btn"
                        onClick={() => {
                          const summary = prompt('Response summary (optional):')
                          markResponseReceived(c.id, summary ?? '')
                        }}
                        style={{ fontSize: 12 }}
                      >
                        Mark response received
                      </button>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </>
      )}

      {/* EXPORT AUDIT MEMO */}
      {subTab === 'export' && (
        <div style={{ maxWidth: 720 }}>
          <div className="card" style={{ padding: 32, textAlign: 'center', marginBottom: 24 }}>
            <div style={{ fontSize: 48, marginBottom: 12 }}>📋</div>
            <h3 style={{ marginBottom: 8 }}>Audit Planning & Summary Memo</h3>
            <p style={{ color: 'var(--fg-muted)', fontSize: 14, marginBottom: 24, maxWidth: 500, margin: '0 auto 24px' }}>
              Generate a comprehensive summary of all audit work from planning to conclusion.
              Suitable for FRC, ICAEW, or peer firm quality reviews.
            </p>

            <div style={{ display: 'flex', gap: 16, justifyContent: 'center', flexWrap: 'wrap' }}>
              <button
                className="btn btn-primary"
                onClick={() => handleExport('pdf')}
                disabled={exporting !== null}
                style={{ padding: '12px 28px', fontSize: 14 }}
              >
                {exporting === 'pdf' ? 'Generating...' : '📕 Download PDF'}
              </button>
              <button
                className="btn"
                onClick={() => handleExport('excel')}
                disabled={exporting !== null}
                style={{ padding: '12px 28px', fontSize: 14, border: '1px solid var(--accent)', color: 'var(--accent)' }}
              >
                {exporting === 'excel' ? 'Generating...' : '📊 Download Excel'}
              </button>
            </div>
          </div>

          {/* What's included */}
          <div className="card">
            <h3 style={{ marginBottom: 16 }}>What's included</h3>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8, fontSize: 13 }}>
              {[
                { num: '1', label: 'Engagement overview & team', isa: 'ISA 220' },
                { num: '2', label: 'Materiality determination', isa: 'ISA 320' },
                { num: '3', label: 'Planning memo & strategy', isa: 'ISA 300' },
                { num: '4', label: 'Risk assessment summary', isa: 'ISA 315' },
                { num: '5', label: 'Scoping & areas', isa: 'ISA 315' },
                { num: '6', label: 'Trial balance & analytics', isa: 'ISA 520' },
                { num: '7', label: 'Audit procedures performed', isa: 'ISA 330' },
                { num: '8', label: 'Controls testing', isa: 'ISA 330' },
                { num: '9', label: 'Substantive testing', isa: 'ISA 330' },
                { num: '10', label: 'Sampling', isa: 'ISA 530' },
                { num: '11', label: 'Misstatements schedule', isa: 'ISA 450' },
                { num: '12', label: 'Completion & TCWG', isa: 'ISA 700/260' },
                { num: '13', label: 'Area conclusions', isa: 'ISA 700' },
              ].map(item => (
                <div key={item.num} style={{
                  display: 'flex', gap: 8, alignItems: 'center',
                  padding: '6px 8px', borderRadius: 'var(--radius)',
                  background: 'var(--bg-raised)',
                }}>
                  <span style={{
                    width: 24, height: 24, borderRadius: '50%',
                    background: 'var(--accent)', color: '#fff',
                    display: 'flex', alignItems: 'center', justifyContent: 'center',
                    fontSize: 11, fontWeight: 700, flexShrink: 0,
                  }}>
                    {item.num}
                  </span>
                  <div>
                    <div style={{ fontWeight: 500 }}>{item.label}</div>
                    <div style={{ fontSize: 11, color: 'var(--fg-muted)' }}>{item.isa}</div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="completion" />
    </div>
  )
}
