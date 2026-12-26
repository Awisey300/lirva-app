/**
 * CompletionHub.tsx — Completion phase hub
 *
 * Sub-tabs: Conclusions, Misstatements, Review notes, Completion checklist
 */

import { useState } from 'react'
import { ConclusionsTab } from '@/components/tabs/ConclusionsTab'
import { MisstatementsTab } from '@/components/tabs/MisstatementsTab'
import { ReviewNotesTab } from '@/components/tabs/ReviewNotesTab'
import { CompletionTab } from '@/components/tabs/CompletionTab'

type SubTab = 'conclusions' | 'misstatements' | 'review-notes' | 'completion'

const SUB_TABS: { key: SubTab; label: string }[] = [
  { key: 'conclusions', label: 'Conclusions' },
  { key: 'misstatements', label: 'Misstatements' },
  { key: 'review-notes', label: 'Review notes' },
  { key: 'completion', label: 'Completion checklist' },
]

interface Props {
  engagementId: number
}

export function CompletionHub({ engagementId }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('conclusions')

  return (
    <div>
      <h2 style={{ marginBottom: 4 }}>Completion</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 450 / ISA 700 — Conclusions, misstatements, review, and sign-off
      </p>

      <div style={{ display: 'flex', gap: 4, marginBottom: 20, flexWrap: 'wrap' }}>
        {SUB_TABS.map(t => (
          <button
            key={t.key}
            onClick={() => setSubTab(t.key)}
            style={{
              padding: '6px 14px',
              borderRadius: 'var(--radius)',
              border: 'none',
              cursor: 'pointer',
              fontSize: 13,
              fontWeight: subTab === t.key ? 600 : 400,
              background: subTab === t.key ? 'var(--accent)' : 'var(--card-bg)',
              color: subTab === t.key ? '#fff' : 'var(--fg)',
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {subTab === 'conclusions' && <ConclusionsTab engagementId={engagementId} />}
      {subTab === 'misstatements' && <MisstatementsTab engagementId={engagementId} />}
      {subTab === 'review-notes' && <ReviewNotesTab engagementId={engagementId} />}
      {subTab === 'completion' && <CompletionTab engagementId={engagementId} />}
    </div>
  )
}
