import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import type { EngagementArea, Stakeholder, AreaStatus, RiskLevel } from '@/types/database'

/** The 18 canonical Lirva audit areas */
const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash and bank', REC: 'Trade receivables', INV: 'Inventory',
  PPE: 'Property, plant & equipment', PAY: 'Trade payables',
  LON: 'Loans and borrowings', PRV: 'Provisions', LEA: 'Leases (IFRS 16)',
  EQY: 'Equity and reserves', REV: 'Revenue', PUR: 'Purchases and expenses',
  EXP: 'Other expenses', PRL: 'Payroll', TAX: 'Tax',
  GCN: 'Going concern', MOJ: 'Material overstatement judgments',
  RPT: 'Reporting', EST: 'Accounting estimates',
}

/** Financial statement classification groups */
interface FSGroup {
  label: string
  color: string
  codes: string[]
}

const FS_GROUPS: FSGroup[] = [
  { label: 'Assets', color: '#3b82f6', codes: ['CSH', 'REC', 'INV', 'PPE'] },
  { label: 'Liabilities', color: '#ef4444', codes: ['PAY', 'LON', 'PRV', 'LEA'] },
  { label: 'Equity', color: '#8b5cf6', codes: ['EQY'] },
  { label: 'Revenue & Income', color: '#10b981', codes: ['REV'] },
  { label: 'Expenses', color: '#f59e0b', codes: ['PUR', 'EXP', 'PRL', 'TAX'] },
  { label: 'Cross-cutting', color: '#6b7280', codes: ['GCN', 'MOJ', 'RPT', 'EST'] },
]

const STATUS_ORDER: AreaStatus[] = [
  'Not started', 'In progress', 'Prepared', 'Under review', 'Review points raised', 'Cleared', 'Signed off',
]

type AreaWithPeople = Omit<EngagementArea, 'preparer' | 'reviewer'> & {
  preparer: Stakeholder | null
  reviewer: Stakeholder | null
}

interface Props {
  engagementId: number
}

function statusProgress(status: AreaStatus): number {
  const idx = STATUS_ORDER.indexOf(status)
  return idx >= 0 ? Math.round((idx / (STATUS_ORDER.length - 1)) * 100) : 0
}

function statusColor(status: AreaStatus): string {
  if (status === 'Signed off' || status === 'Cleared') return 'var(--accent)'
  if (status === 'Under review' || status === 'Prepared') return '#3b82f6'
  if (status === 'Review points raised') return 'var(--danger)'
  if (status === 'In progress') return 'var(--warning)'
  return 'var(--border)'
}

export function AuditAreasTab({ engagementId }: Props) {
  const [areas, setAreas] = useState<AreaWithPeople[]>([])
  const [loading, setLoading] = useState(true)
  const [expandedGroups, setExpandedGroups] = useState<Set<string>>(new Set(FS_GROUPS.map(g => g.label)))

  const fetchAreas = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_areas')
      .select(`
        *,
        preparer:stakeholders!engagement_areas_preparer_id_fkey (*),
        reviewer:stakeholders!engagement_areas_reviewer_id_fkey (*)
      `)
      .eq('engagement_id', engagementId)
      .order('area_code')

    setAreas((data as unknown as AreaWithPeople[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAreas() }, [fetchAreas])
  useRealtimeSubscription('engagement_areas', fetchAreas, `engagement_id=eq.${engagementId}`)

  async function updateArea(areaId: number, field: string, value: string) {
    await supabase.from('engagement_areas').update({ [field]: value } as any).eq('id', areaId)
  }

  function toggleGroup(label: string) {
    setExpandedGroups(prev => {
      const next = new Set(prev)
      if (next.has(label)) next.delete(label)
      else next.add(label)
      return next
    })
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading audit areas...</p>

  if (areas.length === 0) {
    return (
      <div>
        <h2 style={{ marginBottom: 8 }}>Audit areas</h2>
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No areas assigned yet. They are created when you set up the engagement.
        </div>
      </div>
    )
  }

  // Build a lookup
  const areaMap = new Map(areas.map(a => [a.area_code, a]))

  // Overall stats
  const totalScoped = areas.length
  const signedOff = areas.filter(a => a.status === 'Signed off').length
  const inProgress = areas.filter(a => a.status !== 'Not started' && a.status !== 'Signed off').length
  const higherRisk = areas.filter(a => a.risk_level === 'Higher').length

  return (
    <div>
      <h2 style={{ marginBottom: 8 }}>Audit areas</h2>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        {totalScoped} areas scoped for testing, grouped by financial statement classification.
      </p>

      {/* Summary strip */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        {[
          { label: 'Scoped', value: totalScoped, color: 'var(--fg)' },
          { label: 'In progress', value: inProgress, color: 'var(--warning)' },
          { label: 'Signed off', value: signedOff, color: 'var(--accent)' },
          { label: 'Higher risk', value: higherRisk, color: 'var(--danger)' },
        ].map(s => (
          <div key={s.label} className="card" style={{ padding: 12, textAlign: 'center' }}>
            <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: s.color }}>
              {s.value}
            </div>
            <div style={{ fontSize: 11, color: 'var(--fg-muted)' }}>{s.label}</div>
          </div>
        ))}
      </div>

      {/* FS Classification groups */}
      {FS_GROUPS.map(group => {
        const groupAreas = group.codes
          .map(code => areaMap.get(code))
          .filter((a): a is AreaWithPeople => !!a)

        if (groupAreas.length === 0) return null

        const groupSignedOff = groupAreas.filter(a => a.status === 'Signed off').length
        const groupProgress = groupAreas.length > 0
          ? Math.round(groupAreas.reduce((sum, a) => sum + statusProgress(a.status), 0) / groupAreas.length)
          : 0
        const expanded = expandedGroups.has(group.label)

        return (
          <div key={group.label} className="card" style={{ marginBottom: 12, padding: 0, overflow: 'hidden' }}>
            {/* Group header */}
            <div
              onClick={() => toggleGroup(group.label)}
              style={{
                display: 'flex', justifyContent: 'space-between', alignItems: 'center',
                padding: '12px 16px', cursor: 'pointer',
                borderLeft: `4px solid ${group.color}`,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                <span style={{ fontFamily: 'var(--font-heading)', fontWeight: 600, fontSize: 15 }}>
                  {group.label}
                </span>
                <span style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                  {groupAreas.length} area{groupAreas.length !== 1 ? 's' : ''} · {groupSignedOff}/{groupAreas.length} signed off
                </span>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                {/* Mini progress bar */}
                <div style={{ width: 80, height: 6, background: 'var(--border)', borderRadius: 3, overflow: 'hidden' }}>
                  <div style={{ width: `${groupProgress}%`, height: '100%', background: group.color, borderRadius: 3, transition: 'width 0.3s' }} />
                </div>
                <span style={{ fontSize: 12, color: 'var(--fg-muted)' }}>{groupProgress}%</span>
                <span style={{ fontSize: 12 }}>{expanded ? '▾' : '▸'}</span>
              </div>
            </div>

            {/* Expanded: area cards */}
            {expanded && (
              <div style={{ padding: '0 16px 16px', borderTop: '1px solid var(--border)' }}>
                <div style={{
                  display: 'grid',
                  gridTemplateColumns: 'repeat(auto-fill, minmax(280px, 1fr))',
                  gap: 12,
                  marginTop: 12,
                }}>
                  {groupAreas.map(area => (
                    <div
                      key={area.id}
                      style={{
                        padding: 14,
                        border: '1px solid var(--border)',
                        borderRadius: 'var(--radius)',
                        borderLeftWidth: 3,
                        borderLeftColor: statusColor(area.status),
                      }}
                    >
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 6 }}>
                        <span style={{ fontFamily: 'var(--font-heading)', fontWeight: 600, color: group.color, fontSize: 13 }}>
                          {area.area_code}
                        </span>
                        <select
                          value={area.risk_level ?? ''}
                          onChange={e => updateArea(area.id, 'risk_level', e.target.value as RiskLevel)}
                          style={{ fontSize: 11, padding: '2px 6px', width: 'auto', maxWidth: 100 }}
                        >
                          <option value="">Risk</option>
                          <option value="Higher">Higher</option>
                          <option value="Lower">Lower</option>
                          <option value="Not assessed">Not assessed</option>
                        </select>
                      </div>

                      <div style={{ fontWeight: 500, fontSize: 14, marginBottom: 4 }}>
                        {AREA_NAMES[area.area_code] ?? area.area_code}
                      </div>

                      <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 10 }}>
                        {area.preparer ? area.preparer.name : 'No preparer'}
                        {' · '}
                        {area.reviewer ? area.reviewer.name : 'No reviewer'}
                      </div>

                      {/* Status with mini progress */}
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                        <select
                          value={area.status}
                          onChange={e => updateArea(area.id, 'status', e.target.value as AreaStatus)}
                          style={{ fontSize: 12, flex: 1, padding: '4px 8px' }}
                        >
                          {STATUS_ORDER.map(s => <option key={s} value={s}>{s}</option>)}
                        </select>
                        <div style={{
                          width: 40, height: 4, background: 'var(--border)', borderRadius: 2, overflow: 'hidden',
                        }}>
                          <div style={{
                            width: `${statusProgress(area.status)}%`,
                            height: '100%',
                            background: statusColor(area.status),
                            borderRadius: 2,
                          }} />
                        </div>
                      </div>

                      {area.risk_level === 'Higher' && (
                        <span className="badge badge-danger" style={{ marginTop: 8, display: 'inline-flex' }}>
                          Higher risk
                        </span>
                      )}
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        )
      })}
      <RaiseReviewNote engagementId={engagementId} workpaperRef="audit-areas" />
    </div>
  )
}
