/**
 * StatusLifecycleBar.tsx — Engagement Phase Lifecycle
 *
 * Visual status bar: Setup → Planning → Fieldwork → Review → Completion
 * with automated gate checks at each transition.
 *
 * Gate checks query existing engagement data to determine whether
 * the engagement is ready to advance to the next phase.
 */

import { useState, useEffect, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import type { EngagementStatus } from '@/types/database'

/* ------------------------------------------------------------------ */
/*  Types                                                              */
/* ------------------------------------------------------------------ */

interface GateCheck {
  label: string
  passed: boolean
  description: string
}

interface PhaseGate {
  phase: EngagementStatus
  gates: GateCheck[]
}

interface Props {
  engagementId: number
  currentStatus: EngagementStatus
  onStatusChange?: (newStatus: EngagementStatus) => void
}

const PHASES: EngagementStatus[] = ['Setup', 'Planning', 'Fieldwork', 'Review', 'Completion', 'Signed off']

const PHASE_ICONS: Record<string, string> = {
  Setup: '⚙️',
  Planning: '📋',
  Fieldwork: '🔍',
  Review: '✅',
  Completion: '📦',
  'Signed off': '✔️',
}

const q = (table: string) => (supabase.from as any)(table)

/* ================================================================== */
/*  COMPONENT                                                          */
/* ================================================================== */

export function StatusLifecycleBar({ engagementId, currentStatus, onStatusChange }: Props) {
  const [gates, setGates] = useState<PhaseGate[]>([])
  const [loading, setLoading] = useState(true)
  const [advancing, setAdvancing] = useState(false)
  const [showGates, setShowGates] = useState<string | null>(null)

  const currentIndex = PHASES.indexOf(currentStatus)

  /* ---- Fetch gate check data ---- */
  const fetchGates = useCallback(async () => {
    // Parallel-fetch all the data we need for gate checks
    const [
      acceptanceRes,
      materialityRes,
      planningMemoRes,
      risksRes,
      areasRes,
      tbRes,
      proceduresRes,
      controlsRes,
      substantiveRes,
      conclusionsRes,
      reviewNotesRes,
      misstatementSummaryRes,
      completionRes,
      tcwgRes,
    ] = await Promise.all([
      // Setup → Planning gates
      supabase.from('engagement_acceptance').select('decision').eq('engagement_id', engagementId).maybeSingle(),
      supabase.from('engagement_materiality').select('overall_materiality, performance_materiality').eq('engagement_id', engagementId).maybeSingle(),
      q('engagement_planning_memo').select('key_audit_matters').eq('engagement_id', engagementId).maybeSingle(),
      q('engagement_risks').select('id').eq('engagement_id', engagementId),
      supabase.from('engagement_areas').select('area_code').eq('engagement_id', engagementId),

      // Planning → Fieldwork gates
      q('tb_imports').select('id, status').eq('engagement_id', engagementId),

      // Fieldwork → Review gates
      q('substantive_tests').select('id, status').eq('engagement_id', engagementId),
      q('control_tests').select('id, status').eq('engagement_id', engagementId),
      q('substantive_tests').select('id').eq('engagement_id', engagementId).eq('status', 'Complete'),

      // Review → Completion gates
      q('area_conclusions').select('id').eq('engagement_id', engagementId),
      q('engagement_review_notes').select('id, status').eq('engagement_id', engagementId),
      q('v_misstatement_summary').select('*').eq('engagement_id', engagementId).maybeSingle(),

      // Completion gates
      q('engagement_completion').select('id, completed').eq('engagement_id', engagementId),
      q('engagement_tcwg').select('id').eq('engagement_id', engagementId),
    ])

    const acceptance = acceptanceRes.data
    const mat = materialityRes.data
    const memo = planningMemoRes.data
    const risks = risksRes.data || []
    const areas = areasRes.data || []
    const tbImports = tbRes.data || []
    const substantiveTests = proceduresRes.data || []
    const controlTests = controlsRes.data || []
    const completedSubstantive = substantiveRes.data || []
    const conclusions = conclusionsRes.data || []
    const reviewNotes = reviewNotesRes.data || []
    const misstatementSummary = misstatementSummaryRes.data
    const completionItems = completionRes.data || []
    const tcwgItems = tcwgRes.data || []

    const openReviewNotes = reviewNotes.filter((n: any) => n.status === 'Open' || n.status === 'Further Action')
    const completedItems = completionItems.filter((c: any) => c.completed)

    const phaseGates: PhaseGate[] = [
      {
        phase: 'Setup',
        gates: [
          {
            label: 'Acceptance concluded',
            passed: acceptance?.decision === 'Accepted',
            description: 'Engagement acceptance assessment must be completed with an "Accept" conclusion',
          },
        ],
      },
      {
        phase: 'Planning',
        gates: [
          {
            label: 'Materiality set',
            passed: !!(mat?.overall_materiality && mat?.performance_materiality),
            description: 'Overall and performance materiality must be determined (ISA 320)',
          },
          {
            label: 'Planning memo drafted',
            passed: !!memo,
            description: 'Planning memorandum must be prepared documenting audit strategy',
          },
          {
            label: 'Risks identified',
            passed: risks.length > 0,
            description: 'At least one risk must be identified in the risk register (ISA 315)',
          },
          {
            label: 'Areas scoped',
            passed: areas.length > 0,
            description: 'At least one audit area must be scoped in for testing',
          },
          {
            label: 'Trial balance imported',
            passed: tbImports.length > 0,
            description: 'Current year trial balance must be uploaded and mapped',
          },
        ],
      },
      {
        phase: 'Fieldwork',
        gates: [
          {
            label: 'Substantive testing started',
            passed: substantiveTests.length > 0,
            description: 'At least one substantive test must be documented',
          },
          {
            label: 'Controls testing started',
            passed: controlTests.length > 0,
            description: 'Controls testing must be documented where relevant',
          },
          {
            label: 'Substantive tests completed',
            passed: substantiveTests.length > 0 && completedSubstantive.length === substantiveTests.length,
            description: 'All substantive tests must have a "Complete" status',
          },
        ],
      },
      {
        phase: 'Review',
        gates: [
          {
            label: 'Area conclusions documented',
            passed: conclusions.length > 0,
            description: 'Conclusions must be documented for audited areas',
          },
          {
            label: 'Review notes cleared',
            passed: openReviewNotes.length === 0,
            description: 'All review notes must be responded to and resolved',
          },
          {
            label: 'Misstatements below materiality',
            passed: !misstatementSummary || !misstatementSummary.exceeds_materiality,
            description: 'Uncorrected misstatements must not exceed overall materiality (ISA 450)',
          },
        ],
      },
      {
        phase: 'Completion',
        gates: [
          {
            label: 'Completion checklist done',
            passed: completionItems.length > 0 && completedItems.length === completionItems.length,
            description: 'All completion checklist items must be ticked off',
          },
          {
            label: 'TCWG communication',
            passed: tcwgItems.length > 0,
            description: 'Matters for Those Charged With Governance must be documented (ISA 260)',
          },
        ],
      },
    ]

    setGates(phaseGates)
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchGates() }, [fetchGates])

  /* ---- Advance / retreat phase ---- */
  const nextPhase = currentIndex < PHASES.length - 1 ? PHASES[currentIndex + 1] : null
  const prevPhase = currentIndex > 0 ? PHASES[currentIndex - 1] : null

  // Gate checks for the CURRENT phase (must pass to advance)
  const currentGate = gates.find(g => g.phase === currentStatus)
  const allGatesPassed = currentGate ? currentGate.gates.every(g => g.passed) : true
  const passedCount = currentGate ? currentGate.gates.filter(g => g.passed).length : 0
  const totalGates = currentGate ? currentGate.gates.length : 0

  async function advancePhase() {
    if (!nextPhase || !allGatesPassed) return
    setAdvancing(true)
    const { error } = await supabase
      .from('engagements')
      .update({ status: nextPhase })
      .eq('id', engagementId)
    if (error) {
      alert(error.message)
    } else {
      onStatusChange?.(nextPhase)
    }
    setAdvancing(false)
  }

  async function revertPhase() {
    if (!prevPhase) return
    if (!confirm(`Move engagement back to "${prevPhase}" phase?`)) return
    setAdvancing(true)
    const { error } = await supabase
      .from('engagements')
      .update({ status: prevPhase })
      .eq('id', engagementId)
    if (error) {
      alert(error.message)
    } else {
      onStatusChange?.(prevPhase)
    }
    setAdvancing(false)
  }

  if (loading) return null

  /* ================================================================ */
  /*  RENDER                                                           */
  /* ================================================================ */

  return (
    <div style={{ marginBottom: 20 }}>
      {/* Phase progress bar */}
      <div style={{
        display: 'flex', alignItems: 'center', gap: 0,
        background: 'var(--bg-card)', border: '1px solid var(--border)',
        borderRadius: 10, padding: '6px 8px', overflow: 'hidden',
      }}>
        {PHASES.map((phase, idx) => {
          const isActive = idx === currentIndex
          const isCompleted = idx < currentIndex
          const phaseGate = gates.find(g => g.phase === phase)
          const hasGates = phaseGate && phaseGate.gates.length > 0

          return (
            <div key={phase} style={{ display: 'flex', alignItems: 'center', flex: 1 }}>
              {/* Phase node */}
              <button
                onClick={() => hasGates ? setShowGates(showGates === phase ? null : phase) : null}
                style={{
                  display: 'flex', alignItems: 'center', gap: 6,
                  padding: '8px 12px', borderRadius: 8, border: 'none',
                  cursor: hasGates ? 'pointer' : 'default',
                  flex: 1, justifyContent: 'center',
                  background: isActive
                    ? 'var(--accent)'
                    : isCompleted
                      ? '#00a86220'
                      : 'transparent',
                  color: isActive
                    ? '#fff'
                    : isCompleted
                      ? '#00c974'
                      : 'var(--fg-muted)',
                  fontWeight: isActive ? 700 : isCompleted ? 600 : 400,
                  fontSize: 12,
                  transition: 'all 0.2s ease',
                }}
              >
                <span style={{ fontSize: 14 }}>
                  {isCompleted ? '✓' : PHASE_ICONS[phase] || '○'}
                </span>
                <span>{phase}</span>
              </button>

              {/* Connector line */}
              {idx < PHASES.length - 1 && (
                <div style={{
                  width: 20, height: 2, flexShrink: 0,
                  background: isCompleted ? '#00c974' : 'var(--border)',
                  transition: 'background 0.3s ease',
                }} />
              )}
            </div>
          )
        })}
      </div>

      {/* Gate checks detail + advance controls */}
      <div style={{
        display: 'flex', justifyContent: 'space-between', alignItems: 'center',
        marginTop: 8, padding: '0 4px',
      }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          {prevPhase && currentStatus !== 'Setup' && (
            <button onClick={revertPhase} disabled={advancing}
              style={{
                padding: '4px 10px', fontSize: 11, background: 'transparent',
                color: 'var(--fg-muted)', border: '1px solid var(--border)',
                borderRadius: 4, cursor: 'pointer',
              }}>
              ← Back to {prevPhase}
            </button>
          )}
          {totalGates > 0 && (
            <button onClick={() => setShowGates(showGates === currentStatus ? null : currentStatus)}
              style={{
                padding: '4px 10px', fontSize: 11, background: 'transparent',
                color: allGatesPassed ? '#00c974' : '#f59e0b',
                border: `1px solid ${allGatesPassed ? '#00a86240' : '#f59e0b40'}`,
                borderRadius: 4, cursor: 'pointer',
              }}>
              {allGatesPassed ? '✓' : '⚠'} {passedCount}/{totalGates} gates passed
            </button>
          )}
        </div>
        {nextPhase && (
          <button onClick={advancePhase} disabled={advancing || !allGatesPassed}
            title={!allGatesPassed ? 'Complete all gate checks before advancing' : `Advance to ${nextPhase}`}
            style={{
              padding: '6px 14px', fontSize: 12, fontWeight: 600,
              background: allGatesPassed ? 'var(--accent)' : 'var(--bg)',
              color: allGatesPassed ? '#fff' : 'var(--fg-muted)',
              border: allGatesPassed ? 'none' : '1px solid var(--border)',
              borderRadius: 6, cursor: allGatesPassed ? 'pointer' : 'not-allowed',
              opacity: advancing ? 0.6 : 1,
            }}>
            {advancing ? 'Advancing…' : `Advance to ${nextPhase} →`}
          </button>
        )}
        {currentStatus === 'Signed off' && (
          <span style={{
            padding: '6px 14px', fontSize: 12, fontWeight: 600,
            background: '#00a86220', color: '#00c974', borderRadius: 6,
          }}>
            ✓ Engagement signed off
          </span>
        )}
      </div>

      {/* Expanded gate checks panel */}
      {showGates && (
        <div style={{
          marginTop: 8, background: 'var(--bg-card)', border: '1px solid var(--border)',
          borderRadius: 8, padding: 14,
        }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 }}>
            <h4 style={{ margin: 0, fontSize: 13, fontWeight: 600 }}>
              {showGates} phase — gate checks
            </h4>
            <button onClick={() => { fetchGates(); }}
              style={{ padding: '3px 8px', fontSize: 11, background: 'transparent', color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 4, cursor: 'pointer' }}>
              ↻ Refresh
            </button>
          </div>
          <div style={{ display: 'grid', gap: 6 }}>
            {(gates.find(g => g.phase === showGates)?.gates || []).map((gate, i) => (
              <div key={i} style={{
                display: 'flex', alignItems: 'flex-start', gap: 10, padding: '8px 10px',
                background: gate.passed ? '#00a86208' : '#ef444408',
                border: `1px solid ${gate.passed ? '#00a86220' : '#ef444420'}`,
                borderRadius: 6,
              }}>
                <span style={{
                  fontSize: 14, flexShrink: 0, marginTop: 1,
                  color: gate.passed ? '#00c974' : '#ef4444',
                }}>
                  {gate.passed ? '✓' : '✗'}
                </span>
                <div>
                  <div style={{ fontSize: 13, fontWeight: 600, color: gate.passed ? '#00c974' : 'var(--fg)' }}>
                    {gate.label}
                  </div>
                  <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginTop: 2 }}>
                    {gate.description}
                  </div>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  )
}
