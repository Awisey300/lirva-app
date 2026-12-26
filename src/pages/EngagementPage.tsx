import { useState, useCallback } from 'react'
import { useParams } from 'react-router-dom'
import { useEngagement } from '@/hooks/useEngagements'
import { StatusLifecycleBar } from '@/components/StatusLifecycleBar'
import { IndependenceTab } from '@/components/tabs/IndependenceTab'
import { SetupTab } from '@/components/tabs/SetupTab'
import { PlanningHub } from '@/components/tabs/PlanningHub'
import { TBTab } from '@/components/tabs/TBTab'
import { RiskAssessmentHub } from '@/components/tabs/RiskAssessmentHub'
import { TestingHub } from '@/components/tabs/TestingHub'
import { CompletionHub } from '@/components/tabs/CompletionHub'
import { WorkspacesTab } from '@/components/tabs/WorkspacesTab'

type TabName =
  | 'acceptance-ethics'
  | 'setup'
  | 'planning'
  | 'trial-balance'
  | 'risk-assessment'
  | 'testing'
  | 'completion'
  | 'workspaces'

const TABS: { key: TabName; label: string }[] = [
  { key: 'acceptance-ethics', label: 'Acceptance & Ethics' },
  { key: 'setup', label: 'Setup' },
  { key: 'planning', label: 'Planning' },
  { key: 'trial-balance', label: 'Trial balance' },
  { key: 'risk-assessment', label: 'Risk assessment' },
  { key: 'testing', label: 'Testing' },
  { key: 'completion', label: 'Completion' },
  { key: 'workspaces', label: 'Workspaces' },
]

export function EngagementPage() {
  const { id } = useParams<{ id: string }>()
  const engagementId = id ? parseInt(id, 10) : null
  const { engagement, loading } = useEngagement(engagementId)
  const [activeTab, setActiveTab] = useState<TabName>('acceptance-ethics')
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
      {activeTab === 'acceptance-ethics' && <IndependenceTab engagementId={engagement.id} />}
      {activeTab === 'setup' && <SetupTab engagement={engagement} />}
      {activeTab === 'planning' && <PlanningHub engagementId={engagement.id} reportDate={engagement.report_date} />}
      {activeTab === 'trial-balance' && <TBTab engagementId={engagement.id} />}
      {activeTab === 'risk-assessment' && <RiskAssessmentHub engagementId={engagement.id} />}
      {activeTab === 'testing' && <TestingHub engagementId={engagement.id} />}
      {activeTab === 'completion' && <CompletionHub engagementId={engagement.id} />}
      {activeTab === 'workspaces' && <WorkspacesTab engagementId={engagement.id} />}
    </div>
  )
}
