/**
 * ReviewNotesTab.tsx — Review Notes Workflow (ISA 220)
 *
 * Full review lifecycle:
 *   1. Reviewer raises a note against an area or workpaper
 *   2. Preparer responds with explanation or action taken
 *   3. Reviewer resolves or flags further action
 *
 * Features:
 *   - Filter by area, workpaper, status, priority
 *   - Response tracking with timestamps
 *   - Summary dashboard: open, responded, resolved, clearance rate
 *   - Colour-coded priority badges
 */

import { useState, useEffect, useCallback, useMemo } from 'react'
import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'

/* ------------------------------------------------------------------ */
/*  Workpaper labels — tabs + uploaded documents loaded at runtime     */
/* ------------------------------------------------------------------ */

const TAB_WORKPAPERS: Record<string, string> = {
  acceptance: 'Acceptance',
  materiality: 'Materiality',
  'planning-memo': 'Planning memo',
  'trial-balance': 'Trial balance',
  risks: 'Risks',
  procedures: 'Procedures',
  sampling: 'Sampling',
  controls: 'Controls testing',
  substantive: 'Substantive testing',
  conclusions: 'Conclusions',
  misstatements: 'Misstatements',
  completion: 'Completion',
  analytics: 'Analytics',
  general: 'General',
}

/* ------------------------------------------------------------------ */
/*  Types                                                              */
/* ------------------------------------------------------------------ */

interface ReviewNote {
  id: number
  engagement_id: number
  area_code: string | null
  workpaper_ref: string | null
  section_ref: string | null
  note_text: string
  priority: 'Routine' | 'Significant' | 'Critical'
  raised_by: string | null
  raised_at: string
  response_text: string | null
  responded_by: string | null
  responded_at: string | null
  status: 'Open' | 'Responded' | 'Resolved' | 'Further Action'
  resolved_by: string | null
  resolved_at: string | null
  resolution_note: string | null
}

interface ReviewSummary {
  total_notes: number
  open_count: number
  responded_count: number
  resolved_count: number
  further_action_count: number
  critical_count: number
  significant_count: number
  clearance_rate: number | null
}

type StatusFilter = 'all' | 'Open' | 'Responded' | 'Resolved' | 'Further Action'
type PriorityFilter = 'all' | 'Routine' | 'Significant' | 'Critical'

/* Areas — all 26 (19 account + 7 entity), grouped for dropdowns */
const ACCOUNT_AREAS = Object.entries(AREA_NAMES)
  .filter(([code]) => !ENTITY_AREAS.has(code))
  .sort(([, a], [, b]) => a.localeCompare(b))

const ENTITY_AREA_LIST = Object.entries(AREA_NAMES)
  .filter(([code]) => ENTITY_AREAS.has(code))
  .sort(([, a], [, b]) => a.localeCompare(b))


const PRIORITY_COLORS: Record<string, { bg: string; fg: string }> = {
  Routine: { bg: '#3b82f620', fg: '#3b82f6' },
  Significant: { bg: '#f59e0b20', fg: '#f59e0b' },
  Critical: { bg: '#ef444420', fg: '#ef4444' },
}

const STATUS_COLORS: Record<string, { bg: string; fg: string }> = {
  Open: { bg: '#ef444420', fg: '#ef4444' },
  Responded: { bg: '#3b82f620', fg: '#3b82f6' },
  Resolved: { bg: '#00a86220', fg: '#00c974' },
  'Further Action': { bg: '#f59e0b20', fg: '#f59e0b' },
}

/* ================================================================== */
/*  COMPONENT                                                          */
/* ================================================================== */

export function ReviewNotesTab({ engagementId }: { engagementId: number }) {
  const [notes, setNotes] = useState<ReviewNote[]>([])
  const [summary, setSummary] = useState<ReviewSummary | null>(null)
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)

  // Filters
  const [statusFilter, setStatusFilter] = useState<StatusFilter>('all')
  const [priorityFilter, setPriorityFilter] = useState<PriorityFilter>('all')
  const [areaFilter, setAreaFilter] = useState<string>('all')
  const [searchTerm, setSearchTerm] = useState('')

  // New note form
  const [showForm, setShowForm] = useState(false)
  const [newNote, setNewNote] = useState({
    area_code: '',
    workpaper_ref: 'general',
    section_ref: '',
    note_text: '',
    priority: 'Routine' as ReviewNote['priority'],
  })

  // Response / resolution inline editing
  const [respondingTo, setRespondingTo] = useState<number | null>(null)
  const [responseText, setResponseText] = useState('')
  const [resolvingId, setResolvingId] = useState<number | null>(null)
  const [resolutionNote, setResolutionNote] = useState('')

  // Uploaded documents (for workpaper ref dropdown)
  const [uploadedDocs, setUploadedDocs] = useState<{ title: string; tab_ref: string }[]>([])

  const q = (table: string) => (supabase.from as any)(table)

  // Build combined workpaper labels — tab workpapers + uploaded documents
  const workpaperLabels: Record<string, string> = useMemo(() => {
    const labels = { ...TAB_WORKPAPERS }
    uploadedDocs.forEach(doc => {
      const key = `doc:${doc.title}`
      labels[key] = `📎 ${doc.title}`
    })
    return labels
  }, [uploadedDocs])

  /* ---- data fetching ---- */
  const fetchAll = useCallback(async () => {
    const [notesRes, summaryRes, docsRes] = await Promise.all([
      q('engagement_review_notes')
        .select('*')
        .eq('engagement_id', engagementId)
        .order('raised_at', { ascending: false }),
      q('v_review_notes_summary')
        .select('*')
        .eq('engagement_id', engagementId)
        .maybeSingle(),
      q('engagement_documents')
        .select('title, tab_ref')
        .eq('engagement_id', engagementId)
        .order('title', { ascending: true }),
    ])
    if (notesRes.data) setNotes(notesRes.data as ReviewNote[])
    if (summaryRes.data) setSummary(summaryRes.data as ReviewSummary)
    if (docsRes.data) setUploadedDocs(docsRes.data as { title: string; tab_ref: string }[])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])

  /* ---- filtered list ---- */
  const filtered = useMemo(() => {
    return notes.filter(n => {
      if (statusFilter !== 'all' && n.status !== statusFilter) return false
      if (priorityFilter !== 'all' && n.priority !== priorityFilter) return false
      if (areaFilter !== 'all' && (n.area_code || '') !== areaFilter) return false
      if (searchTerm) {
        const term = searchTerm.toLowerCase()
        const match =
          n.note_text.toLowerCase().includes(term) ||
          (n.response_text || '').toLowerCase().includes(term) ||
          (n.area_code || '').toLowerCase().includes(term) ||
          (n.section_ref || '').toLowerCase().includes(term)
        if (!match) return false
      }
      return true
    })
  }, [notes, statusFilter, priorityFilter, areaFilter, searchTerm])

  /* ---- actions ---- */
  async function raiseNote() {
    if (!newNote.note_text.trim()) return
    setSaving(true)
    const { error } = await q('engagement_review_notes').insert({
      engagement_id: engagementId,
      area_code: newNote.area_code || null,
      workpaper_ref: newNote.workpaper_ref || null,
      section_ref: newNote.section_ref.trim() || null,
      note_text: newNote.note_text,
      priority: newNote.priority,
      status: 'Open',
    })
    if (error) alert(error.message)
    else {
      setNewNote({ area_code: '', workpaper_ref: 'general', section_ref: '', note_text: '', priority: 'Routine' })
      setShowForm(false)
      await fetchAll()
    }
    setSaving(false)
  }

  async function submitResponse(noteId: number) {
    if (!responseText.trim()) return
    setSaving(true)
    await q('engagement_review_notes').update({
      response_text: responseText,
      responded_by: (await supabase.auth.getUser()).data.user?.id,
      responded_at: new Date().toISOString(),
      status: 'Responded',
    }).eq('id', noteId)
    setRespondingTo(null)
    setResponseText('')
    await fetchAll()
    setSaving(false)
  }

  async function resolveNote(noteId: number) {
    setSaving(true)
    await q('engagement_review_notes').update({
      status: 'Resolved',
      resolved_by: (await supabase.auth.getUser()).data.user?.id,
      resolved_at: new Date().toISOString(),
      resolution_note: resolutionNote || null,
    }).eq('id', noteId)
    setResolvingId(null)
    setResolutionNote('')
    await fetchAll()
    setSaving(false)
  }

  async function flagFurtherAction(noteId: number) {
    setSaving(true)
    await q('engagement_review_notes').update({
      status: 'Further Action',
      response_text: null,
      responded_by: null,
      responded_at: null,
    }).eq('id', noteId)
    await fetchAll()
    setSaving(false)
  }

  async function reopenNote(noteId: number) {
    setSaving(true)
    await q('engagement_review_notes').update({
      status: 'Open',
      response_text: null,
      responded_by: null,
      responded_at: null,
      resolved_by: null,
      resolved_at: null,
      resolution_note: null,
    }).eq('id', noteId)
    await fetchAll()
    setSaving(false)
  }

  async function deleteNote(noteId: number) {
    if (!confirm('Delete this review note?')) return
    await q('engagement_review_notes').delete().eq('id', noteId)
    await fetchAll()
  }

  /* ---- helpers ---- */
  function fmtDate(iso: string): string {
    return new Date(iso).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' })
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)', padding: 24 }}>Loading review notes…</p>

  /* ================================================================ */
  /*  RENDER                                                           */
  /* ================================================================ */

  return (
    <div>
      {/* Header */}
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 20 }}>
        <div>
          <h2 style={{ margin: 0, fontSize: 18, fontWeight: 700 }}>Review Notes</h2>
          <p style={{ margin: '4px 0 0', fontSize: 13, color: 'var(--fg-muted)' }}>
            ISA 220 — Quality management review points and responses
          </p>
        </div>
        <button onClick={() => setShowForm(!showForm)} disabled={saving}
          style={{
            padding: '8px 16px', fontSize: 13, fontWeight: 600,
            background: 'var(--accent)', color: '#fff', border: 'none',
            borderRadius: 6, cursor: 'pointer',
          }}>
          {showForm ? '✕ Cancel' : '+ Raise note'}
        </button>
      </div>

      {/* Summary cards */}
      {summary && (
        <div style={{
          display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))',
          gap: 10, marginBottom: 16,
        }}>
          {[
            { label: 'Total', value: summary.total_notes, color: 'var(--fg)' },
            { label: 'Open', value: summary.open_count, color: summary.open_count > 0 ? '#ef4444' : 'var(--fg)' },
            { label: 'Responded', value: summary.responded_count, color: '#3b82f6' },
            { label: 'Resolved', value: summary.resolved_count, color: '#00c974' },
            { label: 'Further action', value: summary.further_action_count, color: summary.further_action_count > 0 ? '#f59e0b' : 'var(--fg)' },
            { label: 'Clearance rate', value: summary.clearance_rate !== null ? `${summary.clearance_rate}%` : '—', color: (summary.clearance_rate ?? 0) >= 80 ? '#00c974' : '#f59e0b' },
          ].map(s => (
            <div key={s.label} style={{
              background: 'var(--bg-card)', border: '1px solid var(--border)',
              borderRadius: 8, padding: 12, textAlign: 'center',
            }}>
              <div style={{ fontSize: 20, fontWeight: 700, color: s.color, fontFamily: 'monospace' }}>
                {s.value}
              </div>
              <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginTop: 2 }}>{s.label}</div>
            </div>
          ))}
        </div>
      )}

      {/* New note form */}
      {showForm && (
        <div style={{
          background: 'var(--bg-card)', border: '1px solid var(--border)',
          borderRadius: 8, padding: 16, marginBottom: 16,
        }}>
          <h3 style={{ margin: '0 0 12px', fontSize: 14, fontWeight: 600 }}>Raise a review note</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 10 }}>
              <div>
                <label style={{ fontSize: 12, color: 'var(--fg-muted)', display: 'block', marginBottom: 4 }}>Area (optional)</label>
                <select value={newNote.area_code} onChange={e => setNewNote({ ...newNote, area_code: e.target.value })}
                  style={{ width: '100%', padding: '7px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
                  <option value="">General (no area)</option>
                  <optgroup label="Account areas">
                    {ACCOUNT_AREAS.map(([code, name]) => (
                      <option key={code} value={code}>{code} — {name}</option>
                    ))}
                  </optgroup>
                  <optgroup label="Entity-level areas">
                    {ENTITY_AREA_LIST.map(([code, name]) => (
                      <option key={code} value={code}>{code} — {name}</option>
                    ))}
                  </optgroup>
                </select>
              </div>
              <div>
                <label style={{ fontSize: 12, color: 'var(--fg-muted)', display: 'block', marginBottom: 4 }}>Workpaper</label>
                <select value={newNote.workpaper_ref} onChange={e => setNewNote({ ...newNote, workpaper_ref: e.target.value })}
                  style={{ width: '100%', padding: '7px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
                  <optgroup label="Audit workpapers">
                    {Object.entries(TAB_WORKPAPERS).map(([k, v]) => (
                      <option key={k} value={k}>{v}</option>
                    ))}
                  </optgroup>
                  {uploadedDocs.length > 0 && (
                    <optgroup label="Uploaded documents">
                      {uploadedDocs.map(doc => (
                        <option key={`doc:${doc.title}`} value={`doc:${doc.title}`}>📎 {doc.title}</option>
                      ))}
                    </optgroup>
                  )}
                </select>
              </div>
              <div>
                <label style={{ fontSize: 12, color: 'var(--fg-muted)', display: 'block', marginBottom: 4 }}>Priority</label>
                <select value={newNote.priority} onChange={e => setNewNote({ ...newNote, priority: e.target.value as ReviewNote['priority'] })}
                  style={{ width: '100%', padding: '7px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
                  <option value="Routine">Routine</option>
                  <option value="Significant">Significant</option>
                  <option value="Critical">Critical</option>
                </select>
              </div>
            </div>
            <div>
              <label style={{ fontSize: 12, color: 'var(--fg-muted)', display: 'block', marginBottom: 4 }}>
                Section / Reference <span style={{ fontWeight: 400 }}>(specific question, ISA para, document name)</span>
              </label>
              <input
                value={newNote.section_ref}
                onChange={e => setNewNote({ ...newNote, section_ref: e.target.value })}
                placeholder="e.g. Competence — ISA 220.25, Bank confirmation letter, Sample item 3…"
                style={{ width: '100%', padding: '7px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}
              />
            </div>
            <div>
              <label style={{ fontSize: 12, color: 'var(--fg-muted)', display: 'block', marginBottom: 4 }}>Review note</label>
              <textarea
                value={newNote.note_text}
                onChange={e => setNewNote({ ...newNote, note_text: e.target.value })}
                rows={3}
                placeholder="Describe the review point, what needs to be addressed…"
                style={{ width: '100%', padding: '8px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, resize: 'vertical', fontFamily: 'inherit' }}
              />
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button onClick={raiseNote} disabled={saving || !newNote.note_text.trim()}
                style={{
                  padding: '8px 16px', fontSize: 13, fontWeight: 600,
                  background: 'var(--accent)', color: '#fff', border: 'none',
                  borderRadius: 6, cursor: 'pointer', opacity: !newNote.note_text.trim() ? 0.5 : 1,
                }}>
                Raise note
              </button>
              <button onClick={() => setShowForm(false)}
                style={{ padding: '8px 16px', fontSize: 13, background: 'transparent', color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 6, cursor: 'pointer' }}>
                Cancel
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Filters */}
      <div style={{ display: 'flex', gap: 8, marginBottom: 16, flexWrap: 'wrap', alignItems: 'center' }}>
        <input
          placeholder="Search notes…"
          value={searchTerm}
          onChange={e => setSearchTerm(e.target.value)}
          style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, width: 180 }}
        />
        <select value={statusFilter} onChange={e => setStatusFilter(e.target.value as StatusFilter)}
          style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
          <option value="all">All statuses</option>
          <option value="Open">Open</option>
          <option value="Responded">Responded</option>
          <option value="Resolved">Resolved</option>
          <option value="Further Action">Further Action</option>
        </select>
        <select value={priorityFilter} onChange={e => setPriorityFilter(e.target.value as PriorityFilter)}
          style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
          <option value="all">All priorities</option>
          <option value="Critical">Critical</option>
          <option value="Significant">Significant</option>
          <option value="Routine">Routine</option>
        </select>
        <select value={areaFilter} onChange={e => setAreaFilter(e.target.value)}
          style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
          <option value="all">All areas</option>
          <option value="">General</option>
          <optgroup label="Account areas">
            {ACCOUNT_AREAS.map(([code, name]) => (
              <option key={code} value={code}>{code} — {name}</option>
            ))}
          </optgroup>
          <optgroup label="Entity-level areas">
            {ENTITY_AREA_LIST.map(([code, name]) => (
              <option key={code} value={code}>{code} — {name}</option>
            ))}
          </optgroup>
        </select>
        <div style={{ flex: 1 }} />
        <span style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
          {filtered.length} of {notes.length} notes
        </span>
      </div>

      {/* Notes list */}
      {filtered.length === 0 ? (
        <div style={{
          background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8,
          padding: 48, textAlign: 'center',
        }}>
          <div style={{ fontSize: 32, marginBottom: 12 }}>📋</div>
          <p style={{ fontSize: 15, fontWeight: 600, marginBottom: 4 }}>
            {notes.length === 0 ? 'No review notes raised yet' : 'No notes match the current filters'}
          </p>
          <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>
            {notes.length === 0
              ? 'Raise review notes during the file review process to track issues and responses.'
              : 'Adjust your filters to see more notes.'}
          </p>
        </div>
      ) : (
        <div style={{ display: 'grid', gap: 10 }}>
          {filtered.map(note => {
            const priorityStyle = PRIORITY_COLORS[note.priority]
            const statusStyle = STATUS_COLORS[note.status]

            return (
              <div key={note.id} style={{
                background: 'var(--bg-card)', border: '1px solid var(--border)',
                borderRadius: 8, padding: 14,
                borderLeft: `3px solid ${priorityStyle.fg}`,
              }}>
                {/* Note header */}
                <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 8, flexWrap: 'wrap' }}>
                  <span style={{
                    padding: '2px 8px', borderRadius: 4, fontSize: 11, fontWeight: 600,
                    background: statusStyle.bg, color: statusStyle.fg,
                  }}>
                    {note.status}
                  </span>
                  <span style={{
                    padding: '2px 8px', borderRadius: 4, fontSize: 11, fontWeight: 600,
                    background: priorityStyle.bg, color: priorityStyle.fg,
                  }}>
                    {note.priority}
                  </span>
                  {note.area_code && (
                    <span style={{
                      padding: '2px 8px', borderRadius: 4, fontSize: 11,
                      background: '#8b5cf620', color: '#a78bfa', fontFamily: 'monospace',
                    }}>
                      {note.area_code} — {AREA_NAMES[note.area_code] || note.area_code}
                    </span>
                  )}
                  {note.workpaper_ref && note.workpaper_ref !== 'general' && (
                    <span style={{
                      padding: '2px 8px', borderRadius: 4, fontSize: 11,
                      background: 'var(--bg)', color: 'var(--fg-muted)',
                    }}>
                      {workpaperLabels[note.workpaper_ref] || note.workpaper_ref}
                    </span>
                  )}
                  {note.section_ref && (
                    <span style={{
                      padding: '2px 8px', borderRadius: 4, fontSize: 11,
                      background: '#f59e0b10', color: '#f59e0b', fontStyle: 'italic',
                    }}>
                      § {note.section_ref}
                    </span>
                  )}
                  <div style={{ flex: 1 }} />
                  <span style={{ fontSize: 11, color: 'var(--fg-muted)' }}>
                    {fmtDate(note.raised_at)}
                  </span>
                </div>

                {/* Note body */}
                <p style={{ margin: '0 0 8px', fontSize: 13, lineHeight: 1.5 }}>
                  {note.note_text}
                </p>

                {/* Response section */}
                {note.response_text && (
                  <div style={{
                    background: '#3b82f608', border: '1px solid #3b82f620',
                    borderRadius: 6, padding: 10, marginBottom: 8,
                  }}>
                    <div style={{ fontSize: 11, color: '#3b82f6', fontWeight: 600, marginBottom: 4 }}>
                      Response {note.responded_at ? `· ${fmtDate(note.responded_at)}` : ''}
                    </div>
                    <p style={{ margin: 0, fontSize: 13, lineHeight: 1.5 }}>{note.response_text}</p>
                  </div>
                )}

                {/* Resolution note */}
                {note.resolution_note && note.status === 'Resolved' && (
                  <div style={{
                    background: '#00a86208', border: '1px solid #00a86220',
                    borderRadius: 6, padding: 10, marginBottom: 8,
                  }}>
                    <div style={{ fontSize: 11, color: '#00c974', fontWeight: 600, marginBottom: 4 }}>
                      Resolution note {note.resolved_at ? `· ${fmtDate(note.resolved_at)}` : ''}
                    </div>
                    <p style={{ margin: 0, fontSize: 13, lineHeight: 1.5 }}>{note.resolution_note}</p>
                  </div>
                )}

                {/* Inline response form */}
                {respondingTo === note.id && (
                  <div style={{ marginBottom: 8 }}>
                    <textarea
                      value={responseText}
                      onChange={e => setResponseText(e.target.value)}
                      rows={2}
                      placeholder="Enter your response to this review note…"
                      style={{ width: '100%', padding: '8px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, resize: 'vertical', fontFamily: 'inherit', marginBottom: 6 }}
                      autoFocus
                    />
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button onClick={() => submitResponse(note.id)} disabled={saving || !responseText.trim()}
                        style={{ padding: '6px 12px', fontSize: 12, fontWeight: 600, background: '#3b82f6', color: '#fff', border: 'none', borderRadius: 4, cursor: 'pointer' }}>
                        Submit response
                      </button>
                      <button onClick={() => { setRespondingTo(null); setResponseText('') }}
                        style={{ padding: '6px 12px', fontSize: 12, background: 'transparent', color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 4, cursor: 'pointer' }}>
                        Cancel
                      </button>
                    </div>
                  </div>
                )}

                {/* Inline resolve form */}
                {resolvingId === note.id && (
                  <div style={{ marginBottom: 8 }}>
                    <textarea
                      value={resolutionNote}
                      onChange={e => setResolutionNote(e.target.value)}
                      rows={2}
                      placeholder="Resolution note (optional)…"
                      style={{ width: '100%', padding: '8px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, resize: 'vertical', fontFamily: 'inherit', marginBottom: 6 }}
                      autoFocus
                    />
                    <div style={{ display: 'flex', gap: 6 }}>
                      <button onClick={() => resolveNote(note.id)} disabled={saving}
                        style={{ padding: '6px 12px', fontSize: 12, fontWeight: 600, background: '#00a862', color: '#fff', border: 'none', borderRadius: 4, cursor: 'pointer' }}>
                        Resolve
                      </button>
                      <button onClick={() => { setResolvingId(null); setResolutionNote('') }}
                        style={{ padding: '6px 12px', fontSize: 12, background: 'transparent', color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 4, cursor: 'pointer' }}>
                        Cancel
                      </button>
                    </div>
                  </div>
                )}

                {/* Action buttons */}
                <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                  {note.status === 'Open' && respondingTo !== note.id && (
                    <button onClick={() => { setRespondingTo(note.id); setResponseText(note.response_text || '') }}
                      style={{ padding: '5px 10px', fontSize: 11, background: '#3b82f615', color: '#3b82f6', border: '1px solid #3b82f640', borderRadius: 4, cursor: 'pointer' }}>
                      Respond
                    </button>
                  )}
                  {note.status === 'Responded' && resolvingId !== note.id && (
                    <>
                      <button onClick={() => { setResolvingId(note.id); setResolutionNote('') }}
                        style={{ padding: '5px 10px', fontSize: 11, background: '#00a86215', color: '#00c974', border: '1px solid #00a86240', borderRadius: 4, cursor: 'pointer' }}>
                        Resolve
                      </button>
                      <button onClick={() => flagFurtherAction(note.id)} disabled={saving}
                        style={{ padding: '5px 10px', fontSize: 11, background: '#f59e0b15', color: '#f59e0b', border: '1px solid #f59e0b40', borderRadius: 4, cursor: 'pointer' }}>
                        Further action needed
                      </button>
                    </>
                  )}
                  {note.status === 'Further Action' && respondingTo !== note.id && (
                    <button onClick={() => { setRespondingTo(note.id); setResponseText('') }}
                      style={{ padding: '5px 10px', fontSize: 11, background: '#3b82f615', color: '#3b82f6', border: '1px solid #3b82f640', borderRadius: 4, cursor: 'pointer' }}>
                      Respond again
                    </button>
                  )}
                  {note.status === 'Resolved' && (
                    <button onClick={() => reopenNote(note.id)} disabled={saving}
                      style={{ padding: '5px 10px', fontSize: 11, background: 'transparent', color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 4, cursor: 'pointer' }}>
                      Reopen
                    </button>
                  )}
                  {note.status === 'Open' && (
                    <button onClick={() => deleteNote(note.id)}
                      style={{ padding: '5px 10px', fontSize: 11, background: 'transparent', color: '#ef4444', border: '1px solid #ef444430', borderRadius: 4, cursor: 'pointer' }}>
                      Delete
                    </button>
                  )}
                </div>
              </div>
            )
          })}
        </div>
      )}
    </div>
  )
}
