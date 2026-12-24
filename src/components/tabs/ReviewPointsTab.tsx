import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type { ReviewPoint, Stakeholder } from '@/types/database'

type PointWithRaiser = Omit<ReviewPoint, 'raised_by_stakeholder'> & {
  raised_by_stakeholder: Stakeholder | null
}

interface Props {
  engagementId: number
}

export function ReviewPointsTab({ engagementId }: Props) {
  const [points, setPoints] = useState<PointWithRaiser[]>([])
  const [loading, setLoading] = useState(true)
  const [showForm, setShowForm] = useState(false)
  const [newDesc, setNewDesc] = useState('')
  const [newPriority, setNewPriority] = useState<string>('Normal')

  const fetchPoints = useCallback(async () => {
    const { data } = await supabase
      .from('review_points')
      .select(`
        *,
        raised_by_stakeholder:stakeholders!review_points_raised_by_fkey (*)
      `)
      .eq('engagement_id', engagementId)
      .order('raised_at', { ascending: false })

    setPoints((data as unknown as PointWithRaiser[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchPoints() }, [fetchPoints])
  useRealtimeSubscription('review_points', fetchPoints, `engagement_id=eq.${engagementId}`)

  async function raisePoint() {
    if (!newDesc.trim()) return
    const { error } = await supabase.from('review_points').insert({
      engagement_id: engagementId,
      description: newDesc,
      priority: newPriority as ReviewPoint['priority'],
      status: 'Open',
    })
    if (error) alert(error.message)
    else {
      setNewDesc('')
      setShowForm(false)
    }
  }

  async function clearPoint(id: number) {
    await supabase.from('review_points').update({
      status: 'Cleared',
      cleared_at: new Date().toISOString(),
    }).eq('id', id)
  }

  const openCount = points.filter(p => p.status === 'Open').length
  const clearedCount = points.filter(p => p.status === 'Cleared').length

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading review points...</p>

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 20 }}>
        <h2>Review points</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>
          + Raise a point
        </button>
      </div>

      {/* Stats */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 16, marginBottom: 24 }}>
        {[
          { label: 'Open', value: openCount, color: openCount > 0 ? 'var(--danger)' : 'var(--fg)' },
          { label: 'Cleared', value: clearedCount, color: 'var(--accent)' },
          { label: 'Total raised', value: points.length, color: 'var(--fg)' },
        ].map(s => (
          <div key={s.label} className="card" style={{ padding: 16 }}>
            <div style={{ fontSize: 28, fontFamily: 'var(--font-heading)', fontWeight: 700, color: s.color }}>
              {s.value}
            </div>
            <div style={{ fontSize: 13, color: 'var(--fg-muted)' }}>{s.label}</div>
          </div>
        ))}
      </div>

      {/* New point form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Raise a review point</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div>
              <label>Description</label>
              <textarea
                value={newDesc}
                onChange={e => setNewDesc(e.target.value)}
                rows={3}
                placeholder="Describe the issue..."
              />
            </div>
            <div style={{ maxWidth: 200 }}>
              <label>Priority</label>
              <select value={newPriority} onChange={e => setNewPriority(e.target.value)}>
                {['Low', 'Normal', 'High', 'Critical'].map(p => (
                  <option key={p} value={p}>{p}</option>
                ))}
              </select>
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={raisePoint}>Raise point</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* Points list */}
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
                    width: 8, height: 8, borderRadius: '50%',
                    background: point.status === 'Open' ? 'var(--danger)' : 'var(--accent)',
                    display: 'inline-block',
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
                <button className="btn btn-primary" onClick={() => clearPoint(point.id)} style={{ fontSize: 13 }}>
                  Clear
                </button>
              ) : (
                <span className="badge">Cleared</span>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
