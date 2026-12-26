/**
 * IndependenceTab.tsx — Acceptance, Independence, Conflicts & Compliance Module
 *
 * Sub-tabs:
 *   1. Acceptance — client acceptance checklist (was standalone AcceptanceTab)
 *   2. Team — manage engagement team members
 *   3. Independence — per-member independence declarations
 *   4. Threats — threat & safeguard register
 *   5. Conflicts — conflict check against firm client register
 *   6. Risk Score — weighted acceptance/continuance risk scoring
 *   7. Continuance — annual re-evaluation assessment
 *
 * ISA References: ISA 220.21-25, ISQM 1.30-32, IESBA Code 540-600,
 *                 FRC Ethical Standard, MLR 2017
 */

import { useState, useEffect, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'
import { AcceptanceTab } from '@/components/tabs/AcceptanceTab'

/* ------------------------------------------------------------------ */
/*  Types                                                              */
/* ------------------------------------------------------------------ */

interface TeamMember {
  id: number
  engagement_id: number
  user_id: string | null
  member_name: string
  role: string
  start_date: string | null
  end_date: string | null
  is_active: boolean
}

interface IndependenceDeclaration {
  id: number
  engagement_id: number
  team_member_id: number
  declaration_type: string
  period_covered: string | null
  no_financial_interest: boolean | null
  no_business_relationship: boolean | null
  no_family_connection: boolean | null
  no_employment_relationship: boolean | null
  no_fee_dependency: boolean | null
  no_non_audit_conflict: boolean | null
  no_gifts_hospitality: boolean | null
  no_other_threats: boolean | null
  status: string
  declaration_date: string | null
  comments: string | null
  member?: TeamMember
}

interface Threat {
  id: number
  engagement_id: number
  declaration_id: number | null
  threat_type: string
  threat_description: string
  severity: string
  safeguard_applied: string | null
  safeguard_effective: boolean | null
  resolution: string | null
  resolution_detail: string | null
  resolved_by: string | null
  resolved_date: string | null
  status: string
}

interface ConflictCheck {
  id: number
  engagement_id: number
  search_entity: string
  search_date: string
  searched_by: string | null
  conflicts_found: boolean
  conflict_type: string | null
  conflict_detail: string | null
  resolution: string | null
  resolution_detail: string | null
  approved_by: string | null
  approved_date: string | null
  status: string
}

interface RiskScore {
  id: number
  engagement_id: number
  assessment_type: string
  client_integrity: number | null
  management_competence: number | null
  financial_stability: number | null
  complexity: number | null
  regulatory_environment: number | null
  fee_adequacy: number | null
  aml_risk: number | null
  fraud_risk: number | null
  going_concern_risk: number | null
  reputational_risk: number | null
  total_score: number | null
  risk_rating: string | null
  recommendation: string | null
  override_decision: string | null
  override_rationale: string | null
  comments: string | null
}

interface Continuance {
  id: number
  engagement_id: number
  period: string
  management_changes: boolean
  going_concern_issues: boolean
  scope_limitations: boolean
  fee_disputes: boolean
  regulatory_actions: boolean
  fraud_indicators: boolean
  disagreements_with_mgmt: boolean
  staff_availability: boolean
  other_trigger: boolean
  other_trigger_detail: string | null
  changes_summary: string | null
  independence_confirmed: boolean
  resources_confirmed: boolean
  competence_confirmed: boolean
  decision: string
  decision_rationale: string | null
  decided_by: string | null
  decided_date: string | null
}

type SubTab = 'acceptance' | 'team' | 'independence' | 'threats' | 'conflicts' | 'risk-score' | 'continuance'

const ROLES = [
  'Engagement Partner', 'Engagement Quality Reviewer',
  'Audit Manager', 'Audit Senior', 'Audit Assistant',
  'Tax Specialist', 'IT Specialist', 'Valuation Specialist',
  'Other Specialist', 'Other'
]

const THREAT_TYPES = ['Self-interest', 'Self-review', 'Advocacy', 'Familiarity', 'Intimidation']
const SEVERITIES = ['Low', 'Moderate', 'High', 'Critical']

const RISK_FACTORS: { key: string; label: string; tooltip: string }[] = [
  { key: 'client_integrity', label: 'Client integrity', tooltip: 'Management honesty, transparency, history of disputes' },
  { key: 'management_competence', label: 'Management competence', tooltip: 'Quality of financial reporting, internal controls, governance' },
  { key: 'financial_stability', label: 'Financial stability', tooltip: 'Going concern indicators, cash flow, debt levels' },
  { key: 'complexity', label: 'Complexity', tooltip: 'Group structures, estimates, unusual transactions, multi-jurisdiction' },
  { key: 'regulatory_environment', label: 'Regulatory environment', tooltip: 'Regulated industry, FCA/JFSC oversight, public interest' },
  { key: 'fee_adequacy', label: 'Fee adequacy', tooltip: 'Whether proposed fees allow adequate staff and coverage' },
  { key: 'aml_risk', label: 'AML risk', tooltip: 'PEP status, high-risk jurisdiction, complex ownership, cash-intensive' },
  { key: 'fraud_risk', label: 'Fraud risk', tooltip: 'Indicators of fraud, management override, related party concerns' },
  { key: 'going_concern_risk', label: 'Going concern risk', tooltip: 'Losses, negative cash flow, covenant breaches, market decline' },
  { key: 'reputational_risk', label: 'Reputational risk', tooltip: 'Media exposure, litigation, association with controversial entities' },
]

function riskRating(score: number): string {
  if (score <= 20) return 'Low'
  if (score <= 30) return 'Medium'
  if (score <= 40) return 'High'
  return 'Very High'
}

function riskRecommendation(score: number): string {
  if (score <= 20) return 'Accept'
  if (score <= 30) return 'Accept with conditions'
  if (score <= 40) return 'Refer to partner'
  return 'Decline'
}

function riskColor(rating: string): string {
  switch (rating) {
    case 'Low': return 'var(--accent)'
    case 'Medium': return 'var(--warning, #f59e0b)'
    case 'High': return 'var(--danger, #ef4444)'
    case 'Very High': return '#dc2626'
    default: return 'var(--fg-muted)'
  }
}

interface Props {
  engagementId: number
}

/* ================================================================== */
/*  COMPONENT                                                          */
/* ================================================================== */

export function IndependenceTab({ engagementId }: Props) {
  const [subTab, setSubTab] = useState<SubTab>('acceptance')
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState('')

  // Data
  const [teamMembers, setTeamMembers] = useState<TeamMember[]>([])
  const [declarations, setDeclarations] = useState<IndependenceDeclaration[]>([])
  const [threats, setThreats] = useState<Threat[]>([])
  const [conflicts, setConflicts] = useState<ConflictCheck[]>([])
  const [riskScore, setRiskScore] = useState<RiskScore | null>(null)
  const [continuance, setContinuance] = useState<Continuance | null>(null)

  // Forms
  const [newMemberName, setNewMemberName] = useState('')
  const [newMemberRole, setNewMemberRole] = useState(ROLES[3]) // default Audit Senior

  const q = (table: string) => (supabase.from as any)(table)

  const fetchAll = useCallback(async () => {
    setLoading(true)
    const [tmRes, decRes, thrRes, conRes, rsRes, contRes] = await Promise.all([
      q('engagement_team_members').select('*').eq('engagement_id', engagementId).order('role'),
      q('independence_declarations').select('*').eq('engagement_id', engagementId).order('team_member_id'),
      q('independence_threats').select('*').eq('engagement_id', engagementId).order('created_at', { ascending: false }),
      q('engagement_conflict_checks').select('*').eq('engagement_id', engagementId).order('search_date', { ascending: false }),
      q('engagement_risk_scores').select('*').eq('engagement_id', engagementId).eq('assessment_type', 'Acceptance').maybeSingle(),
      q('engagement_continuance').select('*').eq('engagement_id', engagementId).order('created_at', { ascending: false }).limit(1).maybeSingle(),
    ])
    if (tmRes.data) setTeamMembers(tmRes.data)
    if (decRes.data) setDeclarations(decRes.data)
    if (thrRes.data) setThreats(thrRes.data)
    if (conRes.data) setConflicts(conRes.data)
    if (rsRes.data) setRiskScore(rsRes.data)
    if (contRes.data) setContinuance(contRes.data)
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])

  const flash = (msg: string) => { setMessage(msg); setTimeout(() => setMessage(''), 3000) }

  /* ---- Team Members ---- */
  const addTeamMember = async () => {
    if (!newMemberName.trim()) return
    setSaving(true)
    const { error } = await q('engagement_team_members').insert({
      engagement_id: engagementId,
      member_name: newMemberName.trim(),
      role: newMemberRole,
    })
    if (error) flash('Error: ' + error.message)
    else { setNewMemberName(''); await fetchAll(); flash('Team member added') }
    setSaving(false)
  }

  const removeTeamMember = async (id: number) => {
    await q('engagement_team_members').delete().eq('id', id)
    await fetchAll()
  }

  /* ---- Independence Declarations ---- */
  const initDeclarations = async () => {
    setSaving(true)
    const membersWithout = teamMembers.filter(tm =>
      !declarations.some(d => d.team_member_id === tm.id && d.declaration_type === 'Initial')
    )
    if (membersWithout.length === 0) { flash('All members already have declarations'); setSaving(false); return }

    const inserts = membersWithout.map(tm => ({
      engagement_id: engagementId,
      team_member_id: tm.id,
      declaration_type: 'Initial',
      status: 'Pending',
    }))
    const { error } = await q('independence_declarations').insert(inserts)
    if (error) flash('Error: ' + error.message)
    else { await fetchAll(); flash(`${inserts.length} declaration(s) created`) }
    setSaving(false)
  }

  const updateDeclaration = async (id: number, updates: Partial<IndependenceDeclaration>) => {
    // Auto-compute status
    const dec = declarations.find(d => d.id === id)
    if (!dec) return
    const merged = { ...dec, ...updates }
    const fields = [
      merged.no_financial_interest, merged.no_business_relationship,
      merged.no_family_connection, merged.no_employment_relationship,
      merged.no_fee_dependency, merged.no_non_audit_conflict,
      merged.no_gifts_hospitality, merged.no_other_threats,
    ]
    const allAnswered = fields.every(f => f !== null)
    const allClear = fields.every(f => f === true)
    if (allAnswered) {
      updates.status = allClear ? 'Confirmed' : 'Threats Identified'
      if (allClear) updates.declaration_date = new Date().toISOString().split('T')[0]
    }

    await q('independence_declarations').update(updates).eq('id', id)
    setDeclarations(prev => prev.map(d => d.id === id ? { ...d, ...updates } : d))
  }

  /* ---- Threats ---- */
  const addThreat = async (declarationId: number | null) => {
    setSaving(true)
    const { error } = await q('independence_threats').insert({
      engagement_id: engagementId,
      declaration_id: declarationId,
      threat_type: 'Self-interest',
      threat_description: '',
      severity: 'Moderate',
      status: 'Open',
    })
    if (error) flash('Error: ' + error.message)
    else { await fetchAll(); flash('Threat added') }
    setSaving(false)
  }

  const updateThreat = async (id: number, updates: Partial<Threat>) => {
    await q('independence_threats').update(updates).eq('id', id)
    setThreats(prev => prev.map(t => t.id === id ? { ...t, ...updates } : t))
  }

  /* ---- Conflict Checks ---- */
  const addConflictCheck = async () => {
    setSaving(true)
    const { error } = await q('engagement_conflict_checks').insert({
      engagement_id: engagementId,
      search_entity: '',
      status: 'Pending',
    })
    if (error) flash('Error: ' + error.message)
    else { await fetchAll(); flash('Conflict check added') }
    setSaving(false)
  }

  const updateConflict = async (id: number, updates: Partial<ConflictCheck>) => {
    await q('engagement_conflict_checks').update(updates).eq('id', id)
    setConflicts(prev => prev.map(c => c.id === id ? { ...c, ...updates } : c))
  }

  /* ---- Risk Score ---- */
  const initRiskScore = async () => {
    setSaving(true)
    const { error } = await q('engagement_risk_scores').insert({
      engagement_id: engagementId,
      assessment_type: 'Acceptance',
    })
    if (error) flash('Error: ' + error.message)
    else { await fetchAll(); flash('Risk score initialised') }
    setSaving(false)
  }

  const updateRiskScore = async (updates: Partial<RiskScore>) => {
    if (!riskScore) return
    // Recompute total
    const merged = { ...riskScore, ...updates }
    const factors = RISK_FACTORS.map(f => (merged as any)[f.key] as number | null).filter(v => v !== null) as number[]
    const total = factors.reduce((s, v) => s + v, 0)
    const rating = factors.length === 10 ? riskRating(total) : null
    const rec = factors.length === 10 ? riskRecommendation(total) : null

    const finalUpdates = { ...updates, total_score: total, risk_rating: rating, recommendation: rec }
    await q('engagement_risk_scores').update(finalUpdates).eq('id', riskScore.id)
    setRiskScore(prev => prev ? { ...prev, ...finalUpdates } : prev)
  }

  /* ---- Continuance ---- */
  const initContinuance = async () => {
    setSaving(true)
    const year = new Date().getFullYear()
    const { error } = await q('engagement_continuance').insert({
      engagement_id: engagementId,
      period: `YE 31 Dec ${year}`,
      decision: 'Pending',
    })
    if (error) flash('Error: ' + error.message)
    else { await fetchAll(); flash('Continuance assessment started') }
    setSaving(false)
  }

  const updateContinuance = async (updates: Partial<Continuance>) => {
    if (!continuance) return
    await q('engagement_continuance').update(updates).eq('id', continuance.id)
    setContinuance(prev => prev ? { ...prev, ...updates } : prev)
  }

  /* ================================================================== */
  /*  RENDER                                                             */
  /* ================================================================== */

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading independence & compliance...</p>

  const SUB_TABS: { key: SubTab; label: string; count?: number }[] = [
    { key: 'acceptance', label: 'Acceptance' },
    { key: 'team', label: 'Team', count: teamMembers.length },
    { key: 'independence', label: 'Independence', count: declarations.filter(d => d.status === 'Pending').length },
    { key: 'threats', label: 'Threats', count: threats.filter(t => t.status === 'Open' || t.status === 'Escalated').length },
    { key: 'conflicts', label: 'Conflicts', count: conflicts.filter(c => c.status === 'Pending').length },
    { key: 'risk-score', label: 'Risk Score' },
    { key: 'continuance', label: 'Continuance' },
  ]

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Acceptance & ethics</h2>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 220 / ISQM 1 / IESBA Code / FRC Ethical Standard
      </p>

      {message && (
        <div style={{ marginBottom: 16, padding: '8px 12px', borderRadius: 'var(--radius)', background: message.startsWith('Error') ? 'var(--danger-bg)' : 'var(--accent-bg)', fontSize: 13 }}>
          {message}
        </div>
      )}

      {/* Sub-tab nav */}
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
            {t.count !== undefined && t.count > 0 && (
              <span style={{
                marginLeft: 6, padding: '1px 6px', borderRadius: 10, fontSize: 11,
                background: subTab === t.key ? 'rgba(255,255,255,0.2)' : 'var(--accent-bg)',
                color: subTab === t.key ? '#fff' : 'var(--accent)',
              }}>
                {t.count}
              </span>
            )}
          </button>
        ))}
      </div>

      {/* ---- ACCEPTANCE ---- */}
      {subTab === 'acceptance' && <AcceptanceTab engagementId={engagementId} />}

      {/* ---- TEAM ---- */}
      {subTab === 'team' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <h3 style={{ marginBottom: 12 }}>Engagement team</h3>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              ISA 220.25 — The engagement partner shall determine that the engagement team has the appropriate competence and capabilities.
            </p>

            {/* Add member form */}
            <div style={{ display: 'flex', gap: 8, marginBottom: 16, flexWrap: 'wrap' }}>
              <input
                value={newMemberName}
                onChange={e => setNewMemberName(e.target.value)}
                placeholder="Name..."
                style={{ flex: 1, minWidth: 160, fontSize: 13 }}
                onKeyDown={e => e.key === 'Enter' && addTeamMember()}
              />
              <select value={newMemberRole} onChange={e => setNewMemberRole(e.target.value)} style={{ fontSize: 13 }}>
                {ROLES.map(r => <option key={r} value={r}>{r}</option>)}
              </select>
              <button className="btn btn-primary" onClick={addTeamMember} disabled={saving || !newMemberName.trim()}>
                + Add
              </button>
            </div>

            {/* Member list */}
            {teamMembers.length === 0 ? (
              <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>No team members added yet.</p>
            ) : (
              <div style={{ display: 'grid', gap: 8 }}>
                {teamMembers.map(tm => {
                  const dec = declarations.find(d => d.team_member_id === tm.id && d.declaration_type === 'Initial')
                  return (
                    <div key={tm.id} style={{
                      display: 'flex', justifyContent: 'space-between', alignItems: 'center',
                      padding: '8px 12px', borderRadius: 'var(--radius)', background: 'var(--bg)',
                      border: '1px solid var(--border)',
                    }}>
                      <div>
                        <span style={{ fontWeight: 600, fontSize: 14 }}>{tm.member_name}</span>
                        <span style={{ marginLeft: 8, fontSize: 12, color: 'var(--fg-muted)' }}>{tm.role}</span>
                      </div>
                      <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
                        {dec && (
                          <span className={`badge ${dec.status === 'Confirmed' ? '' : dec.status === 'Threats Identified' ? 'badge-warning' : 'badge-danger'}`}
                            style={{ fontSize: 11 }}>
                            {dec.status}
                          </span>
                        )}
                        <button onClick={() => removeTeamMember(tm.id)}
                          style={{ background: 'none', border: 'none', color: 'var(--danger)', cursor: 'pointer', fontSize: 16 }}>
                          ×
                        </button>
                      </div>
                    </div>
                  )
                })}
              </div>
            )}
          </div>
        </div>
      )}

      {/* ---- INDEPENDENCE ---- */}
      {subTab === 'independence' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
              <h3>Independence declarations</h3>
              <button className="btn btn-primary" onClick={initDeclarations} disabled={saving || teamMembers.length === 0}>
                {saving ? 'Creating...' : 'Generate declarations'}
              </button>
            </div>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              FRC Ethical Standard / IESBA Code Section 540-600 — Each team member must confirm independence before fieldwork.
            </p>

            {declarations.length === 0 ? (
              <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>
                {teamMembers.length === 0
                  ? 'Add team members first, then generate declarations.'
                  : 'Click "Generate declarations" to create forms for each team member.'}
              </p>
            ) : (
              <div style={{ display: 'grid', gap: 16 }}>
                {declarations.map(dec => {
                  const member = teamMembers.find(tm => tm.id === dec.team_member_id)
                  const checkItems: { key: keyof IndependenceDeclaration; label: string }[] = [
                    { key: 'no_financial_interest', label: 'No financial interest in the entity or its related parties' },
                    { key: 'no_business_relationship', label: 'No business relationship with the entity' },
                    { key: 'no_family_connection', label: 'No close family in key management roles at the entity' },
                    { key: 'no_employment_relationship', label: 'Not recently employed by the entity' },
                    { key: 'no_fee_dependency', label: 'Fees not an excessive proportion of firm revenue' },
                    { key: 'no_non_audit_conflict', label: 'No conflicting non-audit services provided' },
                    { key: 'no_gifts_hospitality', label: 'No undue gifts or hospitality from the entity' },
                    { key: 'no_other_threats', label: 'No other threats to independence identified' },
                  ]
                  return (
                    <div key={dec.id} style={{ padding: 16, borderRadius: 'var(--radius)', background: 'var(--bg)', border: '1px solid var(--border)' }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
                        <div>
                          <span style={{ fontWeight: 600, fontSize: 14 }}>{member?.member_name ?? 'Unknown'}</span>
                          <span style={{ marginLeft: 8, fontSize: 12, color: 'var(--fg-muted)' }}>{member?.role}</span>
                        </div>
                        <span className={`badge ${dec.status === 'Confirmed' ? '' : dec.status === 'Threats Identified' ? 'badge-warning' : dec.status === 'Breach' ? 'badge-danger' : 'badge-warning'}`}>
                          {dec.status}
                        </span>
                      </div>
                      <div style={{ display: 'grid', gap: 6 }}>
                        {checkItems.map(item => (
                          <label key={item.key} style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13, cursor: 'pointer' }}>
                            <input
                              type="checkbox"
                              checked={(dec as any)[item.key] === true}
                              onChange={e => updateDeclaration(dec.id, { [item.key]: e.target.checked } as any)}
                              style={{ width: 'auto' }}
                            />
                            <span>{item.label}</span>
                          </label>
                        ))}
                      </div>
                      <div style={{ marginTop: 12 }}>
                        <input
                          value={dec.comments ?? ''}
                          placeholder="Additional comments..."
                          onChange={e => updateDeclaration(dec.id, { comments: e.target.value })}
                          style={{ width: '100%', fontSize: 13 }}
                        />
                      </div>
                      {dec.status === 'Threats Identified' && (
                        <button className="btn" onClick={() => addThreat(dec.id)}
                          style={{ marginTop: 8, fontSize: 12 }}>
                          + Log threat
                        </button>
                      )}
                    </div>
                  )
                })}
              </div>
            )}
          </div>
        </div>
      )}

      {/* ---- THREATS ---- */}
      {subTab === 'threats' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
              <h3>Threat & safeguard register</h3>
              <button className="btn btn-primary" onClick={() => addThreat(null)} disabled={saving}>
                + Add threat
              </button>
            </div>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              IESBA Code 120.6 A3 — Document threats, evaluate severity, and apply safeguards.
            </p>

            {threats.length === 0 ? (
              <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>No threats identified. This is good — it means independence is confirmed.</p>
            ) : (
              <div style={{ display: 'grid', gap: 12 }}>
                {threats.map(t => (
                  <div key={t.id} style={{ padding: 12, borderRadius: 'var(--radius)', background: 'var(--bg)', border: '1px solid var(--border)' }}>
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr auto', gap: 8, marginBottom: 8 }}>
                      <select value={t.threat_type} onChange={e => updateThreat(t.id, { threat_type: e.target.value })} style={{ fontSize: 13 }}>
                        {THREAT_TYPES.map(tt => <option key={tt} value={tt}>{tt}</option>)}
                      </select>
                      <select value={t.severity} onChange={e => updateThreat(t.id, { severity: e.target.value })} style={{ fontSize: 13 }}>
                        {SEVERITIES.map(s => <option key={s} value={s}>{s}</option>)}
                      </select>
                      <select value={t.status} onChange={e => updateThreat(t.id, { status: e.target.value })} style={{ fontSize: 13 }}>
                        <option value="Open">Open</option>
                        <option value="Mitigated">Mitigated</option>
                        <option value="Escalated">Escalated</option>
                        <option value="Breach reported">Breach reported</option>
                      </select>
                      <span style={{
                        padding: '2px 8px', borderRadius: 4, fontSize: 11, fontWeight: 600,
                        background: t.severity === 'Critical' ? '#dc2626' : t.severity === 'High' ? 'var(--danger)' : t.severity === 'Moderate' ? 'var(--warning, #f59e0b)' : 'var(--accent)',
                        color: '#fff',
                      }}>
                        {t.severity}
                      </span>
                    </div>
                    <input value={t.threat_description} placeholder="Describe the threat..."
                      onChange={e => updateThreat(t.id, { threat_description: e.target.value })}
                      style={{ width: '100%', fontSize: 13, marginBottom: 6 }} />
                    <input value={t.safeguard_applied ?? ''} placeholder="Safeguard applied..."
                      onChange={e => updateThreat(t.id, { safeguard_applied: e.target.value })}
                      style={{ width: '100%', fontSize: 13, marginBottom: 6 }} />
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                      <select value={t.resolution ?? ''} onChange={e => updateThreat(t.id, { resolution: e.target.value || null })} style={{ fontSize: 13 }}>
                        <option value="">Resolution...</option>
                        <option value="Safeguard adequate">Safeguard adequate</option>
                        <option value="Resigned from engagement">Resigned from engagement</option>
                        <option value="Removed team member">Removed team member</option>
                        <option value="Ceased non-audit service">Ceased non-audit service</option>
                        <option value="Disposed financial interest">Disposed financial interest</option>
                        <option value="Referred to ethics partner">Referred to ethics partner</option>
                        <option value="Other">Other</option>
                      </select>
                      <input value={t.resolved_by ?? ''} placeholder="Resolved by..."
                        onChange={e => updateThreat(t.id, { resolved_by: e.target.value })}
                        style={{ fontSize: 13 }} />
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* ---- CONFLICTS ---- */}
      {subTab === 'conflicts' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
              <h3>Conflict checks</h3>
              <button className="btn btn-primary" onClick={addConflictCheck} disabled={saving}>
                + New check
              </button>
            </div>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              Search the firm&apos;s client base for potential conflicts of interest before accepting a new engagement.
            </p>

            {conflicts.length === 0 ? (
              <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>No conflict checks performed yet.</p>
            ) : (
              <div style={{ display: 'grid', gap: 12 }}>
                {conflicts.map(c => (
                  <div key={c.id} style={{ padding: 12, borderRadius: 'var(--radius)', background: 'var(--bg)', border: '1px solid var(--border)' }}>
                    <div style={{ display: 'grid', gridTemplateColumns: '2fr 1fr 1fr', gap: 8, marginBottom: 8 }}>
                      <input value={c.search_entity} placeholder="Entity searched..."
                        onChange={e => updateConflict(c.id, { search_entity: e.target.value })}
                        style={{ fontSize: 13 }} />
                      <input value={c.searched_by ?? ''} placeholder="Searched by..."
                        onChange={e => updateConflict(c.id, { searched_by: e.target.value })}
                        style={{ fontSize: 13 }} />
                      <select value={c.status} onChange={e => updateConflict(c.id, { status: e.target.value })} style={{ fontSize: 13 }}>
                        <option value="Pending">Pending</option>
                        <option value="Cleared">Cleared — no conflict</option>
                        <option value="Conflict identified">Conflict identified</option>
                        <option value="Resolved">Resolved</option>
                        <option value="Declined">Declined — engagement refused</option>
                      </select>
                    </div>
                    <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13, marginBottom: 6 }}>
                      <input type="checkbox" checked={c.conflicts_found}
                        onChange={e => updateConflict(c.id, { conflicts_found: e.target.checked })}
                        style={{ width: 'auto' }} />
                      Conflict found
                    </label>
                    {c.conflicts_found && (
                      <div style={{ display: 'grid', gap: 6, marginLeft: 24 }}>
                        <select value={c.conflict_type ?? ''} onChange={e => updateConflict(c.id, { conflict_type: e.target.value || null })} style={{ fontSize: 13 }}>
                          <option value="">Conflict type...</option>
                          <option value="Related party of existing audit client">Related party of existing audit client</option>
                          <option value="Non-audit service to audit client/related party">Non-audit service to audit client/related party</option>
                          <option value="Competing interest">Competing interest</option>
                          <option value="Previous employment">Previous employment</option>
                          <option value="Financial interest">Financial interest</option>
                          <option value="Litigation">Litigation</option>
                          <option value="Other">Other</option>
                        </select>
                        <input value={c.conflict_detail ?? ''} placeholder="Conflict detail..."
                          onChange={e => updateConflict(c.id, { conflict_detail: e.target.value })}
                          style={{ fontSize: 13 }} />
                        <select value={c.resolution ?? ''} onChange={e => updateConflict(c.id, { resolution: e.target.value || null })} style={{ fontSize: 13 }}>
                          <option value="">Resolution...</option>
                          <option value="No conflict">No conflict</option>
                          <option value="Conflict cleared">Conflict cleared</option>
                          <option value="Safeguard applied">Safeguard applied</option>
                          <option value="Engagement declined">Engagement declined</option>
                          <option value="Referred to ethics partner">Referred to ethics partner</option>
                        </select>
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* ---- RISK SCORE ---- */}
      {subTab === 'risk-score' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <h3 style={{ marginBottom: 12 }}>Acceptance risk scoring</h3>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              Score each factor 1 (low risk) to 5 (high risk). The total drives the acceptance recommendation.
            </p>

            {!riskScore ? (
              <div style={{ textAlign: 'center', padding: 24 }}>
                <button className="btn btn-primary" onClick={initRiskScore} disabled={saving}>
                  Start risk assessment
                </button>
              </div>
            ) : (
              <>
                <div style={{ display: 'grid', gap: 10 }}>
                  {RISK_FACTORS.map(f => {
                    const val = (riskScore as any)[f.key] as number | null
                    return (
                      <div key={f.key} style={{
                        display: 'grid', gridTemplateColumns: '200px 1fr 40px', gap: 12, alignItems: 'center',
                        padding: '6px 0', borderBottom: '1px solid var(--border)',
                      }}>
                        <div>
                          <span style={{ fontSize: 13, fontWeight: 500 }}>{f.label}</span>
                          <span style={{ display: 'block', fontSize: 11, color: 'var(--fg-muted)' }}>{f.tooltip}</span>
                        </div>
                        <input type="range" min={1} max={5} step={1}
                          value={val ?? 1}
                          onChange={e => updateRiskScore({ [f.key]: Number(e.target.value) } as any)}
                          style={{ width: '100%' }} />
                        <span style={{
                          textAlign: 'center', fontWeight: 700, fontSize: 16,
                          color: !val ? 'var(--fg-muted)' : val <= 2 ? 'var(--accent)' : val <= 3 ? 'var(--warning, #f59e0b)' : 'var(--danger)',
                        }}>
                          {val ?? '—'}
                        </span>
                      </div>
                    )
                  })}
                </div>

                {/* Score summary */}
                <div style={{
                  marginTop: 20, padding: 16, borderRadius: 'var(--radius)',
                  background: 'var(--bg)', border: '2px solid var(--border)',
                  display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 16, textAlign: 'center',
                }}>
                  <div>
                    <div style={{ fontSize: 28, fontWeight: 700, color: riskScore.risk_rating ? riskColor(riskScore.risk_rating) : 'var(--fg-muted)' }}>
                      {riskScore.total_score ?? '—'}<span style={{ fontSize: 14, fontWeight: 400 }}>/50</span>
                    </div>
                    <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Total score</div>
                  </div>
                  <div>
                    <div style={{ fontSize: 20, fontWeight: 600, color: riskScore.risk_rating ? riskColor(riskScore.risk_rating) : 'var(--fg-muted)' }}>
                      {riskScore.risk_rating ?? '—'}
                    </div>
                    <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Risk rating</div>
                  </div>
                  <div>
                    <div style={{ fontSize: 16, fontWeight: 600 }}>
                      {riskScore.recommendation ?? '—'}
                    </div>
                    <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Recommendation</div>
                  </div>
                </div>

                {/* Override */}
                <div style={{ marginTop: 16 }}>
                  <label style={{ fontSize: 13, fontWeight: 600, display: 'block', marginBottom: 4 }}>Partner override</label>
                  <div style={{ display: 'grid', gridTemplateColumns: '200px 1fr', gap: 8 }}>
                    <select value={riskScore.override_decision ?? ''}
                      onChange={e => updateRiskScore({ override_decision: e.target.value || null })}
                      style={{ fontSize: 13 }}>
                      <option value="">No override</option>
                      <option value="Accept">Accept</option>
                      <option value="Accept with conditions">Accept with conditions</option>
                      <option value="Refer to partner">Refer to partner</option>
                      <option value="Decline">Decline</option>
                    </select>
                    <input value={riskScore.override_rationale ?? ''} placeholder="Override rationale..."
                      onChange={e => updateRiskScore({ override_rationale: e.target.value })}
                      style={{ fontSize: 13 }} />
                  </div>
                </div>
              </>
            )}
          </div>
        </div>
      )}

      {/* ---- CONTINUANCE ---- */}
      {subTab === 'continuance' && (
        <div>
          <div className="card" style={{ marginBottom: 16 }}>
            <h3 style={{ marginBottom: 12 }}>Continuance assessment</h3>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>
              ISA 220.22-23 / ISQM 1.30-31 — Annual re-evaluation of whether to continue the engagement.
            </p>

            {!continuance ? (
              <div style={{ textAlign: 'center', padding: 24 }}>
                <button className="btn btn-primary" onClick={initContinuance} disabled={saving}>
                  Start continuance assessment
                </button>
              </div>
            ) : (
              <>
                <div style={{ marginBottom: 16 }}>
                  <label style={{ fontSize: 13, fontWeight: 600, display: 'block', marginBottom: 4 }}>Period</label>
                  <input value={continuance.period}
                    onChange={e => updateContinuance({ period: e.target.value })}
                    style={{ fontSize: 13, maxWidth: 200 }} />
                </div>

                {/* Change triggers */}
                <div style={{ marginBottom: 16 }}>
                  <h4 style={{ fontSize: 14, marginBottom: 8 }}>Change-in-circumstances triggers</h4>
                  <div style={{ display: 'grid', gap: 6 }}>
                    {[
                      { key: 'management_changes', label: 'Significant changes in management or governance' },
                      { key: 'going_concern_issues', label: 'Going concern indicators identified' },
                      { key: 'scope_limitations', label: 'Scope limitations in prior year audit' },
                      { key: 'fee_disputes', label: 'Fee disputes or collection issues' },
                      { key: 'regulatory_actions', label: 'Regulatory actions or investigations' },
                      { key: 'fraud_indicators', label: 'Fraud indicators or integrity concerns' },
                      { key: 'disagreements_with_mgmt', label: 'Disagreements with management' },
                      { key: 'staff_availability', label: 'Staff availability or competence concerns' },
                      { key: 'other_trigger', label: 'Other trigger' },
                    ].map(item => (
                      <label key={item.key} style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13, cursor: 'pointer' }}>
                        <input type="checkbox"
                          checked={(continuance as any)[item.key] === true}
                          onChange={e => updateContinuance({ [item.key]: e.target.checked } as any)}
                          style={{ width: 'auto' }} />
                        {item.label}
                      </label>
                    ))}
                  </div>
                  {continuance.other_trigger && (
                    <input value={continuance.other_trigger_detail ?? ''} placeholder="Detail other trigger..."
                      onChange={e => updateContinuance({ other_trigger_detail: e.target.value })}
                      style={{ fontSize: 13, marginTop: 8, width: '100%' }} />
                  )}
                </div>

                {/* Confirmations */}
                <div style={{ marginBottom: 16 }}>
                  <h4 style={{ fontSize: 14, marginBottom: 8 }}>Confirmations</h4>
                  <div style={{ display: 'grid', gap: 6 }}>
                    {[
                      { key: 'independence_confirmed', label: 'Independence confirmed for the new period' },
                      { key: 'resources_confirmed', label: 'Sufficient resources available' },
                      { key: 'competence_confirmed', label: 'Team competence and capabilities confirmed' },
                    ].map(item => (
                      <label key={item.key} style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 13, cursor: 'pointer' }}>
                        <input type="checkbox"
                          checked={(continuance as any)[item.key] === true}
                          onChange={e => updateContinuance({ [item.key]: e.target.checked } as any)}
                          style={{ width: 'auto' }} />
                        {item.label}
                      </label>
                    ))}
                  </div>
                </div>

                {/* Changes narrative */}
                <div style={{ marginBottom: 16 }}>
                  <label style={{ fontSize: 13, fontWeight: 600, display: 'block', marginBottom: 4 }}>Summary of changes since prior year</label>
                  <textarea value={continuance.changes_summary ?? ''}
                    onChange={e => updateContinuance({ changes_summary: e.target.value })}
                    rows={4} placeholder="Describe any significant changes..." style={{ fontSize: 13 }} />
                </div>

                {/* Decision */}
                <div style={{ display: 'grid', gridTemplateColumns: '200px 1fr', gap: 8 }}>
                  <div>
                    <label style={{ fontSize: 13, fontWeight: 600, display: 'block', marginBottom: 4 }}>Decision</label>
                    <select value={continuance.decision}
                      onChange={e => updateContinuance({ decision: e.target.value })}
                      style={{ fontSize: 13 }}>
                      <option value="Pending">Pending</option>
                      <option value="Continue">Continue</option>
                      <option value="Continue with conditions">Continue with conditions</option>
                      <option value="Resign">Resign</option>
                      <option value="Referred">Referred</option>
                    </select>
                  </div>
                  <div>
                    <label style={{ fontSize: 13, fontWeight: 600, display: 'block', marginBottom: 4 }}>Rationale</label>
                    <input value={continuance.decision_rationale ?? ''} placeholder="Decision rationale..."
                      onChange={e => updateContinuance({ decision_rationale: e.target.value })}
                      style={{ fontSize: 13 }} />
                  </div>
                </div>
              </>
            )}
          </div>
        </div>
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="independence" />
    </div>
  )
}
