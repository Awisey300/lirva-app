import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { AttachmentsPanel } from '@/components/AttachmentsPanel'
import type { EngagementPlanningMemo, PlanningMemoStatus } from '@/types/database'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'

interface Props {
  engagementId: number
}

const SECTIONS: { key: keyof EngagementPlanningMemo; label: string; placeholder: string; rows?: number }[] = [
  { key: 'overall_strategy', label: 'Overall audit strategy', placeholder: 'Scope, timing and direction of the audit...', rows: 5 },
  { key: 'key_risks_summary', label: 'Key risks and significant matters', placeholder: 'Summary of identified risks of material misstatement...', rows: 4 },
  { key: 'industry_considerations', label: 'Industry considerations', placeholder: 'Industry-specific risks, regulations, standards...', rows: 3 },
  { key: 'regulatory_considerations', label: 'Regulatory considerations', placeholder: 'FRC, FCA, HMRC or other regulatory matters...', rows: 3 },
  { key: 'group_considerations', label: 'Group audit considerations', placeholder: 'Component auditors, group instructions, intercompany...', rows: 3 },
  { key: 'going_concern_indicators', label: 'Going concern indicators', placeholder: 'ISA 570 — financial, operational and other indicators...', rows: 3 },
  { key: 'fraud_risk_factors', label: 'Fraud risk factors', placeholder: 'ISA 240 — incentives/pressures, opportunities, rationalisations...', rows: 3 },
  { key: 'team_and_expertise', label: 'Team and expertise', placeholder: 'Engagement team composition, specialist needs, competence...', rows: 3 },
  { key: 'timing_considerations', label: 'Timing', placeholder: 'Interim vs final, key dates, coordination...', rows: 3 },
  { key: 'technology_tools', label: 'Technology and tools', placeholder: 'CAATs, data analytics, specialist software...', rows: 2 },
  { key: 'additional_matters', label: 'Additional matters', placeholder: 'Other matters relevant to planning...', rows: 3 },
]

export function PlanningMemoTab({ engagementId }: Props) {
  const [memo, setMemo] = useState<EngagementPlanningMemo | null>(null)
  const [form, setForm] = useState<Record<string, string>>({})
  const [status, setStatus] = useState<PlanningMemoStatus>('Draft')
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<string | null>(null)

  const fetchMemo = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_planning_memo')
      .select('*')
      .eq('engagement_id', engagementId)
      .maybeSingle()
    if (data) {
      setMemo(data as EngagementPlanningMemo)
      setStatus(data.status as PlanningMemoStatus)
      const f: Record<string, string> = {}
      SECTIONS.forEach(s => { f[s.key] = (data as Record<string, unknown>)[s.key] as string ?? '' })
      setForm(f)
    }
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchMemo() }, [fetchMemo])
  useRealtimeSubscription('engagement_planning_memo', fetchMemo, `engagement_id=eq.${engagementId}`)

  async function handleSave() {
    setSaving(true)
    setMessage(null)

    const payload: Record<string, unknown> = { engagement_id: engagementId, status }
    SECTIONS.forEach(s => { payload[s.key] = form[s.key] || null })

    if (memo) {
      payload.updated_at = new Date().toISOString()
      if (status === 'Partner approved') payload.approved_at = new Date().toISOString()
      const { error } = await supabase.from('engagement_planning_memo').update(payload as any).eq('id', memo.id)
      if (error) setMessage(`Error: ${error.message}`)
      else setMessage('Saved')
    } else {
      const { error } = await supabase.from('engagement_planning_memo').insert(payload as any)
      if (error) setMessage(`Error: ${error.message}`)
      else { setMessage('Created'); fetchMemo() }
    }
    setSaving(false)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading planning memo...</p>

  const statusColor = status === 'Partner approved' ? 'var(--accent)' : status === 'Manager reviewed' ? '#3b82f6' : 'var(--fg-muted)'

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Planning memo</h2>
        {memo && (
          <span className="badge" style={{ background: `${statusColor}20`, color: statusColor }}>
            {status}
          </span>
        )}
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 300 — Document the overall audit strategy and audit plan.
      </p>

      {message && (
        <div style={{ marginBottom: 16, padding: '8px 12px', borderRadius: 'var(--radius)', background: message.startsWith('Error') ? 'var(--danger-bg)' : 'var(--accent-bg)', fontSize: 13 }}>
          {message}
        </div>
      )}

      <div style={{ maxWidth: 800 }}>
        {SECTIONS.map(section => (
          <div key={section.key} className="card" style={{ marginBottom: 12 }}>
            <label style={{ fontSize: 14, fontWeight: 600, color: 'var(--fg)', marginBottom: 6 }}>
              {section.label}
            </label>
            <textarea
              value={form[section.key] ?? ''}
              onChange={e => setForm(f => ({ ...f, [section.key]: e.target.value }))}
              rows={section.rows ?? 3}
              placeholder={section.placeholder}
            />
          </div>
        ))}

        {/* Status and save */}
        <div className="card" style={{ marginBottom: 16 }}>
          <div style={{ display: 'flex', gap: 16, alignItems: 'end', flexWrap: 'wrap' }}>
            <div style={{ minWidth: 200 }}>
              <label>Memo status</label>
              <select value={status} onChange={e => setStatus(e.target.value as PlanningMemoStatus)}>
                <option value="Draft">Draft</option>
                <option value="Manager reviewed">Manager reviewed</option>
                <option value="Partner approved">Partner approved</option>
              </select>
            </div>
            <button className="btn btn-primary" onClick={handleSave} disabled={saving}>
              {saving ? 'Saving...' : memo ? 'Save changes' : 'Create planning memo'}
            </button>
          </div>
          {memo?.approved_at && (
            <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginTop: 8 }}>
              Approved: {new Date(memo.approved_at).toLocaleDateString('en-GB')}
            </div>
          )}
        </div>

        {/* Attachments — planning memos, strategy documents, etc. */}
        <AttachmentsPanel
          engagementId={engagementId}
          tabRef="planning-memo"
          label="Supporting documents"
        />
      </div>

      <RaiseReviewNote engagementId={engagementId} workpaperRef="planning-memo" />
    </div>
  )
}
