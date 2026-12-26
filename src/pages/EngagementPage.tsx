import { useState, useCallback } from 'react'
import { useParams } from 'react-router-dom'
import { useEngagement } from '@/hooks/useEngagements'
import { StatusLifecycleBar } from '@/components/StatusLifecycleBar'
import { AcceptanceTab } from '@/components/tabs/AcceptanceTab'
import { IndependenceTab } from '@/components/tabs/IndependenceTab'
import { SetupTab } from '@/components/tabs/SetupTab'
import { MaterialityTab } from '@/components/tabs/MaterialityTab'
import { PlanningMemoTab } from '@/components/tabs/PlanningMemoTab'
import { AnalyticsTab } from '@/components/tabs/AnalyticsTab'
import { TimelineTab } from '@/components/tabs/TimelineTab'
import { AuditAreasTab } from '@/components/tabs/AuditAreasTab'
import { TBTab } from '@/components/tabs/TBTab'
import { MisstatementsTab } from '@/components/tabs/MisstatementsTab'
import { CompletionTab } from '@/components/tabs/CompletionTab'
import { WorkspacesTab } from '@/components/tabs/WorkspacesTab'
import { RisksTab } from '@/components/tabs/RisksTab'
import { SamplingTab } from '@/components/tabs/SamplingTab'
import { ControlsTestingTab } from '@/components/tabs/ControlsTestingTab'
import { SubstantiveTestingTab } from '@/components/tabs/SubstantiveTestingTab'
import { ProceduresTab } from '@/components/tabs/ProceduresTab'
import { ConclusionsTab } from '@/components/tabs/ConclusionsTab'
import { ReviewNotesTab } from '@/components/tabs/ReviewNotesTab'

type TabName =
  | 'acceptance'
  | 'independence'
  | 'setup'
  | 'materiality'
  | 'memo'
  | 'analytics'
  | 'timeline'
  | 'areas'
  | 'trial-balance'
  | 'risks'
  | 'procedures'
  | 'sampling'
  | 'controls'
  | 'substantive'
  | 'conclusions'
  | 'misstatements'
  | 'review-notes'
  | 'completion'
  | 'workspaces'

const TABS: { key: TabName; label: string }[] = [
  { key: 'acceptance', label: 'Acceptance' },
  { key: 'independence', label: 'Independence' },
  { key: 'setup', label: 'Setup' },
  { key: 'materiality', label: 'Materiality' },
  { key: 'memo', label: 'Planning memo' },
  { key: 'analytics', label: 'Analytics' },
  { key: 'timeline', label: 'Timeline' },
  { key: 'areas', label: 'Audit areas' },
  { key: 'trial-balance', label: 'Trial balance' },
  { key: 'risks', label: 'Risks' },
  { key: 'procedures', label: 'Procedures' },
  { key: 'sampling', label: 'Sampling' },
  { key: 'controls', label: 'Controls' },
  { key: 'substantive', label: 'Substantive' },
  { key: 'conclusions', label: 'Conclusions' },
  { key: 'misstatements', label: 'Misstatements' },
  { key: 'review-notes', label: 'Review notes' },
  { key: 'completion', label: 'Completion' },
  { key: 'workspaces', label: 'Workspaces' },
]

export function EngagementPage() {
  const { id } = useParams<{ id: string }>()
  const engagementId = id ? parseInt(id, 10) : null
  const { engagement, loading } = useEngagement(engagementId)
  const [activeTab, setActiveTab] = useState<TabName>('acceptance')
  const [engagementStatus, setEngagementStatus] = useState(engagement?.status || 'Setup')

  // Keep local status in sync when engagement loads
  const handleStatusChange = useCallback((newStatus: import('@/types/database').EngagementStatus) => {
    setEngagementStatus(newStatus)
  }, [])

  if (loading) {
    return <p style={{ color: 'var(--fg-muted)' }}>Loading engagement...</p>
  }

  if (!engagement) {
    return <p style={{ color: 'var(--danger)' }}>Engagement not found.</p>
  }

  return (
    <div>
      {/* Engagement header */}
      <div style={{ marginBottom: 24 }}>
        <h1 style={{ marginBottom: 4 }}>{engagement.name}</h1>
        <p style={{ color: 'var(--fg-muted)', fontSize: 14 }}>
          {engagement.entity?.name} · {engagement.template?.audit_type} ·{' '}
          Period end {new Date(engagement.period_end).toLocaleDateString('en-GB')}
        </p>
      </div>

      {/* Status lifecycle bar */}
      <StatusLifecycleBar
        engagementId={engagement.id}
        currentStatus={engagementStatus}
        onStatusChange={handleStatusChange}
      />

      {/* Tab bar */}
      <div style={{
        display: 'flex',
        gap: 0,
        borderBottom: '2px solid var(--border)',
        marginBottom: 24,
        overflowX: 'auto',
      }}>
        {TABS.map(tab => (
          <button
            key={tab.key}
            onClick={() => setActiveTab(tab.key)}
            style={{
              padding: '10px 16px',
              fontSize: 13,
              fontWeight: 500,
              background: 'none',
              border: 'none',
              borderBottom: activeTab === tab.key ? '2px solid var(--accent)' : '2px solid transparent',
              color: activeTab === tab.key ? 'var(--accent)' : 'var(--fg-muted)',
              cursor: 'pointer',
              marginBottom: -2,
              whiteSpace: 'nowrap',
            }}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {/* Tab content */}
      {activeTab === 'acceptance' && <AcceptanceTab engagementId={engagement.id} />}
      {activeTab === 'independence' && <IndependenceTab engagementId={engagement.id} />}
      {activeTab === 'setup' && <SetupTab engagement={engagement} />}
      {activeTab === 'materiality' && <MaterialityTab engagementId={engagement.id} />}
      {activeTab === 'memo' && <PlanningMemoTab engagementId={engagement.id} />}
      {activeTab === 'analytics' && <AnalyticsTab engagementId={engagement.id} />}
      {activeTab === 'timeline' && <TimelineTab engagementId={engagement.id} reportDate={engagement.report_date} />}
      {activeTab === 'areas' && <AuditAreasTab engagementId={engagement.id} />}
      {activeTab === 'trial-balance' && <TBTab engagementId={engagement.id} />}
      {activeTab === 'risks' && <RisksTab engagementId={engagement.id} />}
      {activeTab === 'procedures' && <ProceduresTab engagementId={engagement.id} />}
      {activeTab === 'sampling' && <SamplingTab engagementId={engagement.id} />}
      {activeTab === 'controls' && <ControlsTestingTab engagementId={engagement.id} />}
      {activeTab === 'substantive' && <SubstantiveTestingTab engagementId={engagement.id} />}
      {activeTab === 'conclusions' && <ConclusionsTab engagementId={engagement.id} />}
      {activeTab === 'misstatements' && <MisstatementsTab engagementId={engagement.id} />}
      {activeTab === 'review-notes' && <ReviewNotesTab engagementId={engagement.id} />}
      {activeTab === 'completion' && <CompletionTab engagementId={engagement.id} />}
      {activeTab === 'workspaces' && <WorkspacesTab engagementId={engagement.id} />}
    </div>
  )
}
