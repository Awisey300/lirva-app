/**
 * RaiseReviewNote.tsx — Inline review note raiser
 *
 * Drop into any tab to let reviewers raise a note in context.
 * Pre-fills workpaper_ref and optionally area_code from the host tab.
 *
 * Usage:
 *   <RaiseReviewNote
 *     engagementId={123}
 *     workpaperRef="substantive"
 *     areaCode="CSH"           // optional — pre-selects area
 *   />
 */

import { useState } from 'react'
import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'

type Priority = 'Routine' | 'Significant' | 'Critical'

interface Props {
  engagementId: number
  workpaperRef: string
  areaCode?: string | null
}

const q = (table: string) => (supabase.from as any)(table)

const ACCOUNT_AREAS = Object.entries(AREA_NAMES)
  .filter(([code]) => !ENTITY_AREAS.has(code))
  .sort(([, a], [, b]) => a.localeCompare(b))

const ENTITY_AREA_LIST = Object.entries(AREA_NAMES)
  .filter(([code]) => ENTITY_AREAS.has(code))
  .sort(([, a], [, b]) => a.localeCompare(b))

const PRIORITY_STYLES: Record<Priority, { bg: string; border: string }> = {
  Routine: { bg: '#3b82f610', border: '#3b82f640' },
  Significant: { bg: '#f59e0b10', border: '#f59e0b40' },
  Critical: { bg: '#ef444410', border: '#ef444440' },
}

export function RaiseReviewNote({ engagementId, workpaperRef, areaCode }: Props) {
  const [open, setOpen] = useState(false)
  const [noteText, setNoteText] = useState('')
  const [sectionRef, setSectionRef] = useState('')
  const [priority, setPriority] = useState<Priority>('Routine')
  const [selectedArea, setSelectedArea] = useState(areaCode || '')
  const [saving, setSaving] = useState(false)
  const [success, setSuccess] = useState(false)

  async function handleSubmit() {
    if (!noteText.trim()) return
    setSaving(true)
    const { error } = await q('engagement_review_notes').insert({
      engagement_id: engagementId,
      workpaper_ref: workpaperRef,
      area_code: selectedArea || null,
      section_ref: sectionRef.trim() || null,
      note_text: noteText.trim(),
      priority,
      status: 'Open',
    })
    setSaving(false)
    if (error) {
      alert(error.message)
    } else {
      setNoteText('')
      setSectionRef('')
      setPriority('Routine')
      setSelectedArea(areaCode || '')
      setSuccess(true)
      setTimeout(() => { setSuccess(false); setOpen(false) }, 1500)
    }
  }

  if (success) {
    return (
      <div style={{
        position: 'fixed', bottom: 24, right: 24, zIndex: 100,
        padding: '12px 20px', borderRadius: 8,
        background: '#00a86220', border: '1px solid #00a86240',
        color: '#00c974', fontSize: 13, fontWeight: 600,
        display: 'flex', alignItems: 'center', gap: 8,
      }}>
        ✓ Review note raised
      </div>
    )
  }

  if (!open) {
    return (
      <button
        onClick={() => setOpen(true)}
        title="Raise a review note on this workpaper"
        style={{
          position: 'fixed', bottom: 24, right: 24, zIndex: 100,
          display: 'flex', alignItems: 'center', gap: 6,
          padding: '10px 16px', borderRadius: 8,
          background: 'var(--accent)', color: '#fff',
          border: 'none', cursor: 'pointer',
          fontSize: 13, fontWeight: 600,
          boxShadow: '0 4px 12px rgba(0,0,0,0.3)',
        }}
      >
        📝 Raise review note
      </button>
    )
  }

  return (
    <div style={{
      position: 'fixed', bottom: 24, right: 24, zIndex: 100,
      width: 380, maxWidth: 'calc(100vw - 48px)',
      background: 'var(--bg-card)', border: '1px solid var(--border)',
      borderRadius: 12, boxShadow: '0 8px 32px rgba(0,0,0,0.4)',
      overflow: 'hidden',
    }}>
      {/* Header */}
      <div style={{
        display: 'flex', justifyContent: 'space-between', alignItems: 'center',
        padding: '12px 16px', borderBottom: '1px solid var(--border)',
      }}>
        <div style={{ fontSize: 14, fontWeight: 700 }}>Raise review note</div>
        <button onClick={() => setOpen(false)} style={{
          background: 'none', border: 'none', color: 'var(--fg-muted)',
          cursor: 'pointer', fontSize: 18, lineHeight: 1,
        }}>×</button>
      </div>

      {/* Form */}
      <div style={{ padding: 16, display: 'grid', gap: 12 }}>
        {/* Priority */}
        <div style={{ display: 'flex', gap: 6 }}>
          {(['Routine', 'Significant', 'Critical'] as Priority[]).map(p => (
            <button
              key={p}
              onClick={() => setPriority(p)}
              style={{
                flex: 1, padding: '6px 0', fontSize: 12, fontWeight: 600,
                borderRadius: 6, cursor: 'pointer',
                border: `1px solid ${priority === p ? PRIORITY_STYLES[p].border : 'var(--border)'}`,
                background: priority === p ? PRIORITY_STYLES[p].bg : 'transparent',
                color: priority === p
                  ? (p === 'Routine' ? '#3b82f6' : p === 'Significant' ? '#f59e0b' : '#ef4444')
                  : 'var(--fg-muted)',
              }}
            >
              {p}
            </button>
          ))}
        </div>

        {/* Area (optional, pre-filled if host tab provides one) */}
        <select
          value={selectedArea}
          onChange={e => setSelectedArea(e.target.value)}
          style={{ fontSize: 13 }}
        >
          <option value="">No specific area</option>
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

        {/* Section / Reference */}
        <input
          value={sectionRef}
          onChange={e => setSectionRef(e.target.value)}
          placeholder="Section ref — e.g. ISA 220.25, Bank confirmation, Sample item 3"
          style={{ fontSize: 13, padding: '7px 10px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)' }}
        />

        {/* Note text */}
        <textarea
          value={noteText}
          onChange={e => setNoteText(e.target.value)}
          rows={3}
          placeholder="Describe the review point..."
          style={{ fontSize: 13, resize: 'vertical' }}
          autoFocus
        />

        {/* Workpaper indicator + submit */}
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span style={{
            fontSize: 11, color: 'var(--fg-muted)',
            padding: '3px 8px', background: 'var(--bg)', borderRadius: 4,
          }}>
            Workpaper: {workpaperRef}
          </span>
          <div style={{ display: 'flex', gap: 8 }}>
            <button onClick={() => setOpen(false)} style={{
              padding: '6px 12px', fontSize: 12, background: 'transparent',
              color: 'var(--fg-muted)', border: '1px solid var(--border)',
              borderRadius: 6, cursor: 'pointer',
            }}>Cancel</button>
            <button
              onClick={handleSubmit}
              disabled={saving || !noteText.trim()}
              style={{
                padding: '6px 14px', fontSize: 12, fontWeight: 600,
                background: 'var(--accent)', color: '#fff',
                border: 'none', borderRadius: 6,
                cursor: noteText.trim() ? 'pointer' : 'not-allowed',
                opacity: saving ? 0.6 : 1,
              }}
            >
              {saving ? 'Raising…' : 'Raise note'}
            </button>
          </div>
        </div>
      </div>
    </div>
  )
}
