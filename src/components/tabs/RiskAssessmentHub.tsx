/**
 * RiskAssessmentHub.tsx — Risk assessment phase hub
 *
 * Sub-tabs: Audit areas, Risk register
 */

import { useState } from 'react'
import { AuditAreasTab } from '@/components/tabs/AuditAreasTab'
import { RisksTab } from '@/components/tabs/RisksTab'

type SubTab = 'areas' | 'risks'

const SUB_TABS: { key: SubTab; label: string }[] = [
  { key: 'areas', label: 'Audit areas' },
  { key: 'risks', label: 'Risk register' },
]

interface Props {
  engagementId: number
}

export function RiskAssessmentHub({ engagementId }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('areas')

  return (
    <div>
      <h2 style={{ marginBottom: 4 }}>Risk assessment</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 315 — Identify areas, assess risks of material misstatement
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

      {subTab === 'areas' && <AuditAreasTab engagementId={engagementId} />}
      {subTab === 'risks' && <RisksTab engagementId={engagementId} />}
    </div>
  )
}
