/**
 * TestingHub.tsx — Fieldwork / testing phase hub
 *
 * Sub-tabs: Procedures, Sampling, Controls testing, Substantive testing
 */

import { useState } from 'react'
import { ProceduresTab } from '@/components/tabs/ProceduresTab'
import { SamplingTab } from '@/components/tabs/SamplingTab'
import { ControlsTestingTab } from '@/components/tabs/ControlsTestingTab'
import { SubstantiveTestingTab } from '@/components/tabs/SubstantiveTestingTab'

type SubTab = 'procedures' | 'sampling' | 'controls' | 'substantive'

const SUB_TABS: { key: SubTab; label: string }[] = [
  { key: 'procedures', label: 'Procedures' },
  { key: 'sampling', label: 'Sampling' },
  { key: 'controls', label: 'Controls testing' },
  { key: 'substantive', label: 'Substantive testing' },
]

interface Props {
  engagementId: number
}

export function TestingHub({ engagementId }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('procedures')

  return (
    <div>
      <h2 style={{ marginBottom: 4 }}>Testing</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 330 / ISA 500 / ISA 530 — Audit procedures, sampling, and evidence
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

      {subTab === 'procedures' && <ProceduresTab engagementId={engagementId} />}
      {subTab === 'sampling' && <SamplingTab engagementId={engagementId} />}
      {subTab === 'controls' && <ControlsTestingTab engagementId={engagementId} />}
      {subTab === 'substantive' && <SubstantiveTestingTab engagementId={engagementId} />}
    </div>
  )
}
