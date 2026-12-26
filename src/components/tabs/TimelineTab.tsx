import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import type { Phase, ReviewSprint, ReviewPoint, Stakeholder } from '@/types/database'

interface Milestone {
  milestone: string
  calculated_date: string
  source: string
  enforcement: string
  min_gap_met: boolean
}

interface SprintWithPoints extends ReviewSprint {
  open_points: number
}

type PointWithRaiser = Omit<ReviewPoint, 'raised_by_stakeholder'> & {
  raised_by_stakeholder: Stakeholder | null
}

type SubSection = 'phases' | 'sprints' | 'points'

interface Props {
  engagementId: number
  reportDate: string
}

export function TimelineTab({ engagementId, reportDate }: Props) {
  const [phases, setPhases] = useState<Phase[]>([])
  const [milestones, setMilestones] = useState<Milestone[]>([])
  const [sprints, setSprints] = useState<SprintWithPoints[]>([])
  const [points, setPoints] = useState<PointWithRaiser[]>([])
  const [loading, setLoading] = useState(true)
  const [activeSection, setActiveSection] = useState<SubSection>('phases')
  const [showPointForm, setShowPointForm] = useState(false)
  const [newPointDesc, setNewPointDesc] = useState('')
  const [newPointPriority, setNewPointPriority] = useState('Normal')

  const fetchAll = useCallback(async () => {
    const [phasesRes, milestonesRes, sprintsData, pointsData] = await Promise.all([
      supabase.from('phases').select('*').eq('engagement_id', engagementId).order('sort'),
      supabase.rpc('fn_calculate_milestones', { p_engagement_id: engagementId }),
      supabase.from('review_sprints').select('*').eq('engagement_id', engagementId).order('start_date'),
      supabase.from('review_points').select('*, raised_by_stakeholder:stakeholders!review_points_raised_by_fkey (*)').eq('engagement_id', engagementId).order('raised_at', { ascending: false }),
    ])

    if (phasesRes.data) setPhases(phasesRes.data)
    if (milestonesRes.data) setMilestones(milestonesRes.data as Milestone[])

    const pts = (pointsData.data as unknown as PointWithRaiser[]) ?? []
    setPoints(pts)

    // Enrich sprints with open point counts
    const openCounts: Record<number, number> = {}
    pts.filter(p => p.status === 'Open').forEach(p => {
      if (p.sprint_id) openCounts[p.sprint_id] = (openCounts[p.sprint_id] ?? 0) + 1
    })
    setSprints((sprintsData.data ?? []).map((s: ReviewSprint) => ({
      ...s,
      open_points: openCounts[s.id] ?? 0,
    })))

    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('phases', fetchAll, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('review_sprints', fetchAll, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('review_points', fetchAll, `engagement_id=eq.${engagementId}`)

  async function closeSprint(sprintId: number) {
    const { error } = await supabase.from('review_sprints').update({ status: 'Closed' }).eq('id', sprintId)
    if (error) alert(error.message)
  }

  async function raisePoint() {
    if (!newPointDesc.trim()) return
    const { error } = await supabase.from('review_points').insert({
      engagement_id: engagementId,
      description: newPointDesc,
      priority: newPointPriority as ReviewPoint['priority'],
      status: 'Open',
    })
    if (error) alert(error.message)
    else { setNewPointDesc(''); setShowPointForm(false) }
  }

  async function clearPoint(id: number) {
    await supabase.from('review_points').update({ status: 'Cleared', cleared_at: new Date().toISOString() }).eq('id', id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading timeline...</p>

  const reportDateObj = new Date(reportDate)
  const today = new Date()
  const daysToReport = Math.ceil((reportDateObj.getTime() - today.getTime()) / (1000 * 60 * 60 * 24))
  const openPoints = points.filter(p => p.status === 'Open').length

  return (
    <div>
      <h2 style={{ marginBottom: 20 }}>Timeline</h2>

      {/* Hero card */}
      <div className="card" style={{
        marginBottom: 24,
        background: daysToReport < 0 ? 'var(--danger-bg)' : daysToReport < 30 ? 'var(--warning-bg)' : 'var(--accent-bg)',
        borderColor: 'transparent',
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 24, flexWrap: 'wrap' }}>
          <div>
            <div style={{
              fontSize: 42, fontFamily: 'var(--font-heading)', fontWeight: 700,
              color: daysToReport < 0 ? 'var(--danger)' : 'var(--accent)',
            }}>
              {Math.abs(daysToReport)}
            </div>
            <div style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
              {daysToReport < 0 ? 'days overdue' : 'days to report'}
            </div>
          </div>
          <div style={{ fontSize: 14 }}>
            <strong>Report date:</strong> {reportDateObj.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' })}
          </div>
          {openPoints > 0 && (
            <span className="badge badge-danger">{openPoints} open review point{openPoints !== 1 ? 's' : ''}</span>
          )}
        </div>
      </div>

      {/* Sub-section toggle */}
      <div style={{ display: 'flex', gap: 0, borderBottom: '2px solid var(--border)', marginBottom: 24 }}>
        {([
          { key: 'phases' as SubSection, label: `Phases & milestones` },
          { key: 'sprints' as SubSection, label: `Sprints (${sprints.length})` },
          { key: 'points' as SubSection, label: `Review points (${openPoints} open)` },
        ]).map(t => (
          <button
            key={t.key}
            onClick={() => setActiveSection(t.key)}
            style={{
              padding: '8px 16px', fontSize: 13, fontWeight: 500,
              background: 'none', border: 'none',
              borderBottom: activeSection === t.key ? '2px solid var(--accent)' : '2px solid transparent',
              color: activeSection === t.key ? 'var(--accent)' : 'var(--fg-muted)',
              cursor: 'pointer', marginBottom: -2, whiteSpace: 'nowrap',
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* PHASES & MILESTONES */}
      {activeSection === 'phases' && (
        <>
          {milestones.length > 0 && (
            <div className="card" style={{ marginBottom: 24 }}>
              <h3 style={{ marginBottom: 16 }}>Milestones</h3>
              <table>
                <thead>
                  <tr><th>Milestone</th><th>Date</th><th>Source</th><th>Enforcement</th><th>Gap OK</th></tr>
                </thead>
                <tbody>
                  {milestones.map((m, i) => (
                    <tr key={i}>
                      <td style={{ fontWeight: 500 }}>{m.milestone}</td>
                      <td>{m.calculated_date ? new Date(m.calculated_date).toLocaleDateString('en-GB') : '—'}</td>
                      <td><span className="badge">{m.source}</span></td>
                      <td><span className={`badge ${m.enforcement === 'block' ? 'badge-danger' : ''}`}>{m.enforcement}</span></td>
                      <td>{m.min_gap_met ? '✓' : <span style={{ color: 'var(--danger)' }}>✗</span>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          <div className="card">
            <h3 style={{ marginBottom: 16 }}>Phases</h3>
            {phases.length === 0 ? (
              <p style={{ color: 'var(--fg-muted)' }}>No phases yet. Save the setup form to generate core phases.</p>
            ) : (
              <div style={{ display: 'grid', gap: 12 }}>
                {phases.map(phase => (
                  <div key={phase.id} style={{
                    display: 'flex', alignItems: 'center', justifyContent: 'space-between',
                    padding: '12px 16px', border: '1px solid var(--border)', borderRadius: 'var(--radius)',
                    borderLeftWidth: 4,
                    borderLeftColor: phase.status === 'Closed' ? 'var(--accent)' : phase.status === 'In progress' ? '#3b82f6' : 'var(--border)',
                  }}>
                    <div>
                      <div style={{ fontWeight: 500 }}>
                        {phase.name}
                        {phase.is_core && <span style={{ fontSize: 11, color: 'var(--fg-muted)', marginLeft: 8 }}>core</span>}
                      </div>
                      <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                        {phase.planned_start && phase.planned_end
                          ? `${new Date(phase.planned_start).toLocaleDateString('en-GB')} → ${new Date(phase.planned_end).toLocaleDateString('en-GB')}`
                          : 'Dates not set'}
                      </div>
                    </div>
                    <span className={`badge ${phase.status === 'Blocked' ? 'badge-danger' : ''}`}>{phase.status}</span>
                  </div>
                ))}
              </div>
            )}
          </div>
        </>
      )}

      {/* SPRINTS */}
      {activeSection === 'sprints' && (
        <>
          <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
            Each sprint blocks reviewer time. A sprint <strong>cannot be closed</strong> while it has open review points.
          </p>
          {sprints.length === 0 ? (
            <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
              No sprints yet. They are generated when you set up the engagement dates.
            </div>
          ) : (
            <div style={{ display: 'grid', gap: 16 }}>
              {sprints.map(sprint => (
                <div key={sprint.id} className="card" style={{
                  borderLeftWidth: 4,
                  borderLeftColor: sprint.status === 'Closed' ? 'var(--accent)' : sprint.open_points > 0 ? 'var(--danger)' : 'var(--accent)',
                }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', flexWrap: 'wrap', gap: 12 }}>
                    <div>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 4 }}>
                        <strong>{sprint.sprint_name}</strong>
                        {sprint.open_points > 0 && sprint.status !== 'Closed' && (
                          <span className="badge badge-danger">{sprint.open_points} open — cannot close</span>
                        )}
                        <span className={`badge ${sprint.status === 'Closed' ? '' : 'badge-warning'}`}>{sprint.status}</span>
                      </div>
                      <div style={{ fontSize: 13, color: 'var(--fg-muted)' }}>
                        {new Date(sprint.start_date).toLocaleDateString('en-GB')} → {new Date(sprint.end_date).toLocaleDateString('en-GB')}
                      </div>
                    </div>
                    {sprint.status !== 'Closed' && (
                      <button className="btn" onClick={() => closeSprint(sprint.id)} disabled={sprint.open_points > 0} style={{ fontSize: 13 }}>
                        Close sprint
                      </button>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </>
      )}

      {/* REVIEW POINTS */}
      {activeSection === 'points' && (
        <>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 12, flex: 1, maxWidth: 400 }}>
              {[
                { label: 'Open', value: openPoints, color: openPoints > 0 ? 'var(--danger)' : 'var(--fg)' },
                { label: 'Cleared', value: points.filter(p => p.status === 'Cleared').length, color: 'var(--accent)' },
                { label: 'Total', value: points.length, color: 'var(--fg)' },
              ].map(s => (
                <div key={s.label} className="card" style={{ padding: 10, textAlign: 'center' }}>
                  <div style={{ fontSize: 22, fontFamily: 'var(--font-heading)', fontWeight: 700, color: s.color }}>{s.value}</div>
                  <div style={{ fontSize: 11, color: 'var(--fg-muted)' }}>{s.label}</div>
                </div>
              ))}
            </div>
            <button className="btn btn-primary" onClick={() => setShowPointForm(true)}>+ Raise a point</button>
          </div>

          {showPointForm && (
            <div className="card" style={{ marginBottom: 24 }}>
              <h3 style={{ marginBottom: 12 }}>Raise a review point</h3>
              <div style={{ display: 'grid', gap: 12 }}>
                <div>
                  <label>Description</label>
                  <textarea value={newPointDesc} onChange={e => setNewPointDesc(e.target.value)} rows={3} placeholder="Describe the issue..." />
                </div>
                <div style={{ maxWidth: 200 }}>
                  <label>Priority</label>
                  <select value={newPointPriority} onChange={e => setNewPointPriority(e.target.value)}>
                    {['Low', 'Normal', 'High', 'Critical'].map(p => <option key={p} value={p}>{p}</option>)}
                  </select>
                </div>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button className="btn btn-primary" onClick={raisePoint}>Raise point</button>
                  <button className="btn" onClick={() => setShowPointForm(false)}>Cancel</button>
                </div>
              </div>
            </div>
          )}

          {points.length === 0 ? (
            <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
              No review points raised yet.
            </div>
          ) : (
            <div style={{ display: 'grid', gap: 12 }}>
              {points.map(point => (
                <div key={point.id} className="card" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 16 }}>
                  <div style={{ flex: 1 }}>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 4 }}>
                      <span style={{
                        width: 8, height: 8, borderRadius: '50%', display: 'inline-block',
                        background: point.status === 'Open' ? 'var(--danger)' : 'var(--accent)',
                      }} />
                      <strong style={{ fontSize: 14 }}>{point.description}</strong>
                      {point.priority !== 'Normal' && (
                        <span className={`badge ${point.priority === 'Critical' ? 'badge-danger' : point.priority === 'High' ? 'badge-warning' : ''}`}>
                          {point.priority}
                        </span>
                      )}
                    </div>
                    <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                      Raised {point.raised_by_stakeholder ? `by ${point.raised_by_stakeholder.name}` : ''} on {new Date(point.raised_at).toLocaleDateString('en-GB')}
                      {point.cleared_at && ` · Cleared ${new Date(point.cleared_at).toLocaleDateString('en-GB')}`}
                    </div>
                  </div>
                  {point.status === 'Open' ? (
                    <button className="btn btn-primary" onClick={() => clearPoint(point.id)} style={{ fontSize: 13 }}>Clear</button>
                  ) : (
                    <span className="badge">Cleared</span>
                  )}
                </div>
              ))}
            </div>
          )}
        </>
      )}
      <RaiseReviewNote engagementId={engagementId} workpaperRef="timeline" />
    </div>
  )
}
