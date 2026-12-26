import { useState } from 'react'
import { supabase } from '@/lib/supabase'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import type { Engagement, EngagementStatus } from '@/types/database'

interface Props {
  engagement: Engagement
}

export function SetupTab({ engagement }: Props) {
  const [form, setForm] = useState({
    name: engagement.name,
    period_end: engagement.period_end,
    start_date: engagement.start_date ?? '',
    clearance_date: engagement.clearance_date ?? '',
    report_date: engagement.report_date,
    status: engagement.status,
  })
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<string | null>(null)

  async function handleSave() {
    setSaving(true)
    setMessage(null)
    const { error } = await supabase
      .from('engagements')
      .update({
        name: form.name,
        period_end: form.period_end,
        start_date: form.start_date || null,
        clearance_date: form.clearance_date || null,
        report_date: form.report_date,
        status: form.status as Engagement['status'],
        updated_at: new Date().toISOString(),
      })
      .eq('id', engagement.id)

    if (error) {
      setMessage(`Error: ${error.message}`)
    } else {
      setMessage('Saved')
      // After saving report_date, recalculate phases
      await supabase.rpc('fn_populate_phases', { p_engagement_id: engagement.id })
    }
    setSaving(false)
  }

  return (
    <div>
      <h2 style={{ marginBottom: 20 }}>Engagement setup</h2>

      <div className="card" style={{ maxWidth: 640 }}>
        <div style={{ display: 'grid', gap: 16 }}>
          <div>
            <label htmlFor="eng-name">Engagement name</label>
            <input
              id="eng-name"
              value={form.name}
              onChange={e => setForm(f => ({ ...f, name: e.target.value }))}
            />
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 16 }}>
            <div>
              <label htmlFor="eng-period">Period end</label>
              <input
                id="eng-period"
                type="date"
                value={form.period_end}
                onChange={e => setForm(f => ({ ...f, period_end: e.target.value }))}
              />
            </div>
            <div>
              <label htmlFor="eng-status">Status</label>
              <select
                id="eng-status"
                value={form.status}
                onChange={e => setForm(f => ({ ...f, status: e.target.value as EngagementStatus }))}
              >
                {['Setup', 'Planning', 'Fieldwork', 'Review', 'Completion', 'Signed off', 'Archived'].map(s => (
                  <option key={s} value={s}>{s}</option>
                ))}
              </select>
            </div>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 16 }}>
            <div>
              <label htmlFor="eng-start">Start date</label>
              <input
                id="eng-start"
                type="date"
                value={form.start_date}
                onChange={e => setForm(f => ({ ...f, start_date: e.target.value }))}
              />
            </div>
            <div>
              <label htmlFor="eng-clearance">Clearance date</label>
              <input
                id="eng-clearance"
                type="date"
                value={form.clearance_date}
                onChange={e => setForm(f => ({ ...f, clearance_date: e.target.value }))}
              />
            </div>
            <div>
              <label htmlFor="eng-report">Report date (anchor)</label>
              <input
                id="eng-report"
                type="date"
                value={form.report_date}
                onChange={e => setForm(f => ({ ...f, report_date: e.target.value }))}
              />
              <span style={{ fontSize: 11, color: 'var(--fg-muted)' }}>
                All milestones calculate backward from this
              </span>
            </div>
          </div>

          <div style={{ display: 'flex', gap: 12, alignItems: 'center', marginTop: 8 }}>
            <button className="btn btn-primary" onClick={handleSave} disabled={saving}>
              {saving ? 'Saving...' : 'Save changes'}
            </button>
            {message && (
              <span style={{
                fontSize: 13,
                color: message.startsWith('Error') ? 'var(--danger)' : 'var(--accent)',
              }}>
                {message}
              </span>
            )}
          </div>
        </div>
      </div>

      {/* Entity info (read-only summary) */}
      {engagement.entity && (
        <div className="card" style={{ maxWidth: 640, marginTop: 20 }}>
          <h3 style={{ marginBottom: 12 }}>Entity</h3>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8, fontSize: 14 }}>
            <div><span style={{ color: 'var(--fg-muted)' }}>Name:</span> {engagement.entity.name}</div>
            <div><span style={{ color: 'var(--fg-muted)' }}>Type:</span> {engagement.entity.entity_type}</div>
            <div><span style={{ color: 'var(--fg-muted)' }}>Jurisdiction:</span> {engagement.entity.jurisdiction ?? '—'}</div>
            <div><span style={{ color: 'var(--fg-muted)' }}>Regulator:</span> {engagement.entity.regulator ?? '—'}</div>
          </div>
        </div>
      )}
      <RaiseReviewNote engagementId={engagement.id} workpaperRef="setup" />
    </div>
  )
}
