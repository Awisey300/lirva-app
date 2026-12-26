import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { EvidenceAttachments } from '@/components/EvidenceAttachments'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import type {
  EngagementAcceptance,
  EngagementAcceptanceResponse,
  LibraryAcceptanceItem,
  AcceptanceDecision,
  AcceptanceResponse,
} from '@/types/database'

interface ResponseWithItem extends EngagementAcceptanceResponse {
  item: LibraryAcceptanceItem
}

interface Props {
  engagementId: number
}

export function AcceptanceTab({ engagementId }: Props) {
  const [acceptance, setAcceptance] = useState<EngagementAcceptance | null>(null)
  const [responses, setResponses] = useState<ResponseWithItem[]>([])
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<string | null>(null)

  const fetch = useCallback(async () => {
    const [accRes, respRes] = await Promise.all([
      supabase
        .from('engagement_acceptance')
        .select('*')
        .eq('engagement_id', engagementId)
        .maybeSingle(),
      supabase
        .from('engagement_acceptance_responses')
        .select('*, item:library_acceptance_items!engagement_acceptance_responses_item_id_fkey (*)')
        .eq('engagement_id', engagementId)
        .order('id'),
    ])
    if (accRes.data) setAcceptance(accRes.data as EngagementAcceptance)
    if (respRes.data) setResponses(respRes.data as unknown as ResponseWithItem[])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetch() }, [fetch])
  useRealtimeSubscription('engagement_acceptance', fetch, `engagement_id=eq.${engagementId}`)

  async function initAcceptance() {
    setSaving(true)
    // Create the acceptance record
    const { error } = await supabase.from('engagement_acceptance').insert({
      engagement_id: engagementId,
      decision: 'Pending' as AcceptanceDecision,
      engagement_letter_sent: false,
      engagement_letter_signed: false,
    })
    if (error) { setMessage(`Error: ${error.message}`); setSaving(false); return }

    // Fetch library items and create response rows
    const { data: items } = await supabase
      .from('library_acceptance_items')
      .select('id')
      .order('sort')

    if (items && items.length > 0) {
      await supabase.from('engagement_acceptance_responses').insert(
        items.map(item => ({
          engagement_id: engagementId,
          item_id: item.id,
        }))
      )
    }
    setSaving(false)
    fetch()
  }

  async function updateResponse(responseId: number, response: AcceptanceResponse, comments: string) {
    // Optimistic update — reflect change in UI immediately
    setResponses(prev => prev.map(r =>
      r.id === responseId ? { ...r, response, comments: comments || null } : r
    ))
    const { error } = await supabase.from('engagement_acceptance_responses').update({
      response,
      comments: comments || null,
      responded_at: new Date().toISOString(),
    }).eq('id', responseId)
    if (error) {
      setMessage(`Error: ${error.message}`)
      fetch() // revert on error
    }
  }

  async function updateDecision(decision: AcceptanceDecision, rationale: string) {
    if (!acceptance) return
    setSaving(true)
    const { error } = await supabase.from('engagement_acceptance').update({
      decision,
      decision_rationale: rationale || null,
      decided_at: new Date().toISOString(),
    }).eq('id', acceptance.id)
    if (error) setMessage(`Error: ${error.message}`)
    else setMessage('Decision saved')
    setSaving(false)
  }

  async function updateLetterStatus(field: 'engagement_letter_sent' | 'engagement_letter_signed', value: boolean) {
    if (!acceptance) return
    const update: Partial<EngagementAcceptance> = { [field]: value }
    if (field === 'engagement_letter_signed' && value) {
      update.engagement_letter_date = new Date().toISOString().split('T')[0]
    }
    await supabase.from('engagement_acceptance').update(update as any).eq('id', acceptance.id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading acceptance...</p>

  if (!acceptance) {
    return (
      <div>
        <h2 style={{ marginBottom: 8 }}>Client acceptance</h2>
        <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
          ISA 220 / ISQM 1 — Evaluate whether to accept or continue the engagement.
        </p>
        <div className="card" style={{ textAlign: 'center', padding: 48 }}>
          <p style={{ color: 'var(--fg-muted)', marginBottom: 16 }}>
            No acceptance checklist started yet. Initialise to populate the ISA checklist items.
          </p>
          <button className="btn btn-primary" onClick={initAcceptance} disabled={saving}>
            {saving ? 'Setting up...' : 'Start acceptance checklist'}
          </button>
        </div>
      </div>
    )
  }

  // Group responses by category
  const grouped = responses.reduce<Record<string, ResponseWithItem[]>>((acc, r) => {
    const cat = r.item?.category ?? 'Other'
    ;(acc[cat] ??= []).push(r)
    return acc
  }, {})

  const answeredCount = responses.filter(r => r.response).length
  const totalRequired = responses.filter(r => r.item?.required).length
  const answeredRequired = responses.filter(r => r.item?.required && r.response).length
  const allRequiredDone = answeredRequired === totalRequired

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Client acceptance</h2>
        <span className={`badge ${acceptance.decision === 'Accepted' ? '' : acceptance.decision === 'Declined' ? 'badge-danger' : 'badge-warning'}`}>
          {acceptance.decision}
        </span>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 220 / ISQM 1 — {answeredCount}/{responses.length} items answered ({answeredRequired}/{totalRequired} required)
      </p>

      {message && (
        <div style={{ marginBottom: 16, padding: '8px 12px', borderRadius: 'var(--radius)', background: message.startsWith('Error') ? 'var(--danger-bg)' : 'var(--accent-bg)', fontSize: 13 }}>
          {message}
        </div>
      )}

      {/* Checklist by category */}
      {Object.entries(grouped).map(([category, items]) => (
        <div key={category} className="card" style={{ marginBottom: 16 }}>
          <h3 style={{ marginBottom: 12 }}>{category}</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            {items.map(r => (
              <div key={r.id} style={{
                padding: '8px 0',
                borderBottom: '1px solid var(--border)',
              }}>
                <div style={{
                  display: 'grid',
                  gridTemplateColumns: '1fr 120px 1fr',
                  gap: 12,
                  alignItems: 'start',
                }}>
                  <div>
                    <span style={{ fontSize: 14 }}>{r.item?.question}</span>
                    {r.item?.required && <span style={{ color: 'var(--danger)', marginLeft: 4 }}>*</span>}
                    {r.item?.isa_ref && (
                      <span style={{ display: 'block', fontSize: 11, color: 'var(--fg-muted)', marginTop: 2 }}>
                        {r.item.isa_ref}
                      </span>
                    )}
                  </div>
                  <select
                    value={r.response ?? ''}
                    onChange={e => updateResponse(r.id, e.target.value as AcceptanceResponse, r.comments ?? '')}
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
                    onChange={e => updateResponse(r.id, r.response as AcceptanceResponse, e.target.value)}
                    style={{ fontSize: 13 }}
                  />
                </div>
                {/* Evidence attachments */}
                <EvidenceAttachments
                  engagementId={engagementId}
                  sourceTable="engagement_acceptance_responses"
                  sourceId={r.id}
                />
              </div>
            ))}
          </div>
        </div>
      ))}

      {/* Engagement letter */}
      <div className="card" style={{ marginBottom: 16 }}>
        <h3 style={{ marginBottom: 12 }}>Engagement letter</h3>
        <div style={{ display: 'grid', gap: 12, maxWidth: 400 }}>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, cursor: 'pointer' }}>
            <input
              type="checkbox"
              checked={acceptance.engagement_letter_sent}
              onChange={e => updateLetterStatus('engagement_letter_sent', e.target.checked)}
              style={{ width: 'auto' }}
            />
            <span style={{ fontSize: 14, color: 'var(--fg)' }}>Engagement letter sent</span>
          </label>
          <label style={{ display: 'flex', alignItems: 'center', gap: 8, cursor: 'pointer' }}>
            <input
              type="checkbox"
              checked={acceptance.engagement_letter_signed}
              onChange={e => updateLetterStatus('engagement_letter_signed', e.target.checked)}
              style={{ width: 'auto' }}
            />
            <span style={{ fontSize: 14, color: 'var(--fg)' }}>Engagement letter signed</span>
          </label>
          {acceptance.engagement_letter_date && (
            <span style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
              Signed: {new Date(acceptance.engagement_letter_date).toLocaleDateString('en-GB')}
            </span>
          )}
        </div>
      </div>

      {/* Decision */}
      <div className="card">
        <h3 style={{ marginBottom: 12 }}>Acceptance decision</h3>
        {!allRequiredDone && (
          <p style={{ color: 'var(--warning)', fontSize: 13, marginBottom: 12 }}>
            Complete all required checklist items before making a decision.
          </p>
        )}
        <div style={{ display: 'grid', gap: 12, maxWidth: 400 }}>
          <div>
            <label>Decision</label>
            <select
              value={acceptance.decision}
              onChange={e => updateDecision(e.target.value as AcceptanceDecision, acceptance.decision_rationale ?? '')}
              disabled={saving}
            >
              <option value="Pending">Pending</option>
              <option value="Accepted">Accepted</option>
              <option value="Declined">Declined</option>
              <option value="Referred">Referred</option>
            </select>
          </div>
          <div>
            <label>Rationale</label>
            <textarea
              value={acceptance.decision_rationale ?? ''}
              onChange={e => {
                const val = e.target.value
                setAcceptance(a => a ? { ...a, decision_rationale: val } : a)
              }}
              onBlur={e => {
                if (acceptance) updateDecision(acceptance.decision, e.target.value)
              }}
              rows={3}
              placeholder="Rationale for the decision..."
            />
          </div>
        </div>
      </div>
      <RaiseReviewNote engagementId={engagementId} workpaperRef="acceptance" />
    </div>
  )
}
