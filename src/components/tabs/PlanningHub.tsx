/**
 * PlanningHub.tsx — Planning phase hub
 *
 * Sub-tabs: Materiality, Planning memo, Analytical procedures, Timeline
 */

import { useState } from 'react'
import { MaterialityTab } from '@/components/tabs/MaterialityTab'
import { PlanningMemoTab } from '@/components/tabs/PlanningMemoTab'
import { AnalyticsTab } from '@/components/tabs/AnalyticsTab'
import { TimelineTab } from '@/components/tabs/TimelineTab'

type SubTab = 'materiality' | 'memo' | 'analytics' | 'timeline'

const SUB_TABS: { key: SubTab; label: string }[] = [
  { key: 'materiality', label: 'Materiality' },
  { key: 'memo', label: 'Planning memo' },
  { key: 'analytics', label: 'Analytical procedures' },
  { key: 'timeline', label: 'Timeline' },
]

interface Props {
  engagementId: number
  reportDate?: string
}

export function PlanningHub({ engagementId, reportDate }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('materiality')

  return (
    <div>
      <h2 style={{ marginBottom: 4 }}>Planning</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 300 / ISA 320 — Materiality, analytical procedures, and audit strategy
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

      {subTab === 'materiality' && <MaterialityTab engagementId={engagementId} />}
      {subTab === 'memo' && <PlanningMemoTab engagementId={engagementId} />}
      {subTab === 'analytics' && <AnalyticsTab engagementId={engagementId} />}
      {subTab === 'timeline' && <TimelineTab engagementId={engagementId} reportDate={reportDate || ''} />}
    </div>
  )
}
