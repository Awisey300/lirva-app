import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useEngagements } from '@/hooks/useEngagements'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type { EngagementStatus } from '@/types/database'

const STATUS_COLORS: Record<EngagementStatus, string> = {
  'Setup': 'var(--fg-muted)',
  'Planning': '#3b82f6',
  'Fieldwork': '#8b5cf6',
  'Review': '#d69e2e',
  'Completion': '#00a862',
  'Signed off': '#059669',
  'Archived': '#94a3b8',
}

export function PortfolioPage() {
  const { engagements, loading, refetch } = useEngagements()
  const [filter, setFilter] = useState<EngagementStatus | ''>('')
  const navigate = useNavigate()

  // Live updates
  useRealtimeSubscription('engagements', refetch)

  const filtered = filter
    ? engagements.filter(e => e.status === filter)
    : engagements

  // Portfolio stats
  const stats = {
    total: engagements.length,
    active: engagements.filter(e => !['Signed off', 'Archived'].includes(e.status)).length,
    fieldwork: engagements.filter(e => e.status === 'Fieldwork').length,
    overdue: engagements.filter(e => {
      const report = new Date(e.report_date)
      return report < new Date() && e.status !== 'Signed off' && e.status !== 'Archived'
    }).length,
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading portfolio...</p>

  return (
    <div>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 24 }}>
        <h1>Portfolio</h1>
        <button className="btn btn-primary" onClick={() => navigate('/engagement/new')}>
          + New engagement
        </button>
      </div>

      {/* Stat tiles */}
      <div style={{
        display: 'grid',
        gridTemplateColumns: 'repeat(auto-fit, minmax(160px, 1fr))',
        gap: 16,
        marginBottom: 32,
      }}>
        {[
          { label: 'Total', value: stats.total },
          { label: 'Active', value: stats.active },
          { label: 'In fieldwork', value: stats.fieldwork },
          { label: 'Past report date', value: stats.overdue, danger: stats.overdue > 0 },
        ].map(s => (
          <div key={s.label} className="card" style={{ padding: 16 }}>
            <div style={{
              fontSize: 28,
              fontFamily: 'var(--font-heading)',
              fontWeight: 700,
              color: s.danger ? 'var(--danger)' : 'var(--fg)',
            }}>
              {s.value}
            </div>
            <div style={{ fontSize: 13, color: 'var(--fg-muted)' }}>{s.label}</div>
          </div>
        ))}
      </div>

      {/* Filter */}
      <div style={{ marginBottom: 16, display: 'flex', gap: 8, flexWrap: 'wrap' }}>
        <button
          className={`btn ${!filter ? 'btn-primary' : ''}`}
          onClick={() => setFilter('')}
          style={{ fontSize: 13 }}
        >
          All
        </button>
        {(['Planning', 'Fieldwork', 'Review', 'Completion', 'Signed off'] as EngagementStatus[]).map(s => (
          <button
            key={s}
            className={`btn ${filter === s ? 'btn-primary' : ''}`}
            onClick={() => setFilter(s)}
            style={{ fontSize: 13 }}
          >
            {s}
          </button>
        ))}
      </div>

      {/* Engagement table */}
      {filtered.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          {engagements.length === 0
            ? 'No engagements yet. Create your first one to get started.'
            : 'No engagements match this filter.'
          }
        </div>
      ) : (
        <div style={{ overflowX: 'auto' }}>
          <table>
            <thead>
              <tr>
                <th>Engagement</th>
                <th>Entity</th>
                <th>Type</th>
                <th>Period end</th>
                <th>Report date</th>
                <th>Status</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map(eng => (
                <tr
                  key={eng.id}
                  onClick={() => navigate(`/engagement/${eng.id}`)}
                  style={{ cursor: 'pointer' }}
                >
                  <td style={{ fontWeight: 500 }}>{eng.name}</td>
                  <td>{eng.entity?.name}</td>
                  <td>{eng.template?.audit_type}</td>
                  <td>{new Date(eng.period_end).toLocaleDateString('en-GB')}</td>
                  <td>{new Date(eng.report_date).toLocaleDateString('en-GB')}</td>
                  <td>
                    <span
                      className="badge"
                      style={{
                        background: `${STATUS_COLORS[eng.status]}20`,
                        color: STATUS_COLORS[eng.status],
                      }}
                    >
                      {eng.status}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  )
}
