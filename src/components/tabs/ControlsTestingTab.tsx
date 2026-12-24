import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  EngagementControl,
  ControlTest,
  ControlType,
  ControlNature,
  ControlFrequency,
  DesignEffectiveness,
  TestProcedure,
  ControlTestConclusion,
  ControlTestStatus,
} from '@/types/database'

const AREA_NAMES: Record<string, string> = {
  CSH: 'Cash', REC: 'Receivables', INV: 'Inventory', PPE: 'PPE',
  PAY: 'Payables', LON: 'Loans', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', GCN: 'Going concern', MOJ: 'Judgments',
  RPT: 'Reporting', EST: 'Estimates',
}

interface Props { engagementId: number }
type SubTab = 'controls' | 'tests'

interface ControlWithTests extends EngagementControl {
  tests: ControlTest[]
}

const EMPTY_CONTROL = {
  area_code: 'REV',
  control_ref: '',
  control_description: '',
  control_objective: '',
  control_type: 'Preventive' as ControlType,
  nature: 'Manual' as ControlNature,
  frequency: 'Monthly' as ControlFrequency,
}

export function ControlsTestingTab({ engagementId }: Props) {
  const [controls, setControls] = useState<ControlWithTests[]>([])
  const [loading, setLoading] = useState(true)
  const [subTab, setSubTab] = useState<SubTab>('controls')
  const [showForm, setShowForm] = useState(false)
  const [showTestForm, setShowTestForm] = useState<number | null>(null)
  const [form, setForm] = useState({ ...EMPTY_CONTROL })
  const [testForm, setTestForm] = useState({
    test_procedure: 'Inspection' as TestProcedure,
    test_description: '',
    planned_sample_size: '',
  })

  const fetchAll = useCallback(async () => {
    const [ctrlRes, testRes] = await Promise.all([
      supabase.from('engagement_controls').select('*').eq('engagement_id', engagementId).order('area_code').order('id'),
      supabase.from('control_tests').select('*').eq('engagement_id', engagementId).order('id'),
    ])
    const ctrls = (ctrlRes.data as EngagementControl[]) ?? []
    const tests = (testRes.data as ControlTest[]) ?? []
    setControls(ctrls.map(c => ({
      ...c,
      tests: tests.filter(t => t.control_id === c.id),
    })))
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('engagement_controls', fetchAll, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('control_tests', fetchAll, `engagement_id=eq.${engagementId}`)

  async function addControl() {
    if (!form.control_description.trim()) return
    const { error } = await supabase.from('engagement_controls').insert({
      engagement_id: engagementId,
      area_code: form.area_code,
      control_ref: form.control_ref || null,
      control_description: form.control_description,
      control_objective: form.control_objective || null,
      control_type: form.control_type,
      nature: form.nature,
      frequency: form.frequency,
      design_effective: 'Not assessed',
      implementation_effective: 'Not assessed',
    })
    if (error) alert(error.message)
    else { setForm({ ...EMPTY_CONTROL }); setShowForm(false) }
  }

  async function updateControl(id: number, field: string, value: unknown) {
    await supabase.from('engagement_controls').update({ [field]: value } as any).eq('id', id)
  }

  async function addTest(controlId: number) {
    if (!testForm.test_description.trim()) return
    const { error } = await supabase.from('control_tests').insert({
      control_id: controlId,
      engagement_id: engagementId,
      test_procedure: testForm.test_procedure,
      test_description: testForm.test_description,
      planned_sample_size: testForm.planned_sample_size ? parseInt(testForm.planned_sample_size) : null,
      status: 'Planned',
    })
    if (error) alert(error.message)
    else {
      setTestForm({ test_procedure: 'Inspection', test_description: '', planned_sample_size: '' })
      setShowTestForm(null)
    }
  }

  async function updateTest(testId: number, field: string, value: unknown) {
    await supabase.from('control_tests').update({ [field]: value } as any).eq('id', testId)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading controls...</p>

  const grouped = controls.reduce<Record<string, ControlWithTests[]>>((acc, c) => {
    ;(acc[c.area_code] ??= []).push(c)
    return acc
  }, {})

  const allTests = controls.flatMap(c => c.tests)
  const effectiveCount = allTests.filter(t => t.conclusion === 'Effective').length
  const deviationCount = allTests.filter(t => t.conclusion === 'Ineffective - deviation').length

  const effColor = (v: string) => v === 'Effective' ? 'var(--accent)' : v === 'Ineffective' ? 'var(--danger)' : 'var(--fg-muted)'

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Controls Testing</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ Add control</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 315R / ISA 330 — Controls identification, design & implementation, and operating effectiveness.
      </p>

      {/* Summary */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{controls.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Controls</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{allTests.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Tests planned</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>{effectiveCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Effective</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--danger)' }}>{deviationCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Deviations</div>
        </div>
      </div>

      {/* Sub-tabs */}
      <div style={{ display: 'flex', gap: 0, borderBottom: '2px solid var(--border)', marginBottom: 24 }}>
        {([
          { key: 'controls' as SubTab, label: `Controls register (${controls.length})` },
          { key: 'tests' as SubTab, label: `Test results (${allTests.length})` },
        ]).map(t => (
          <button
            key={t.key}
            onClick={() => setSubTab(t.key)}
            style={{
              padding: '8px 16px', fontSize: 13, fontWeight: 500,
              background: 'none', border: 'none',
              borderBottom: subTab === t.key ? '2px solid var(--accent)' : '2px solid transparent',
              color: subTab === t.key ? 'var(--accent)' : 'var(--fg-muted)',
              cursor: 'pointer', marginBottom: -2,
            }}
          >
            {t.label}
          </button>
        ))}
      </div>

      {/* Add control form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Identify a control</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={form.area_code} onChange={e => setForm(f => ({ ...f, area_code: e.target.value }))}>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Ref</label>
                <input value={form.control_ref} onChange={e => setForm(f => ({ ...f, control_ref: e.target.value }))} placeholder="e.g. REV-C1" />
              </div>
              <div>
                <label>Type</label>
                <select value={form.control_type} onChange={e => setForm(f => ({ ...f, control_type: e.target.value as ControlType }))}>
                  <option value="Preventive">Preventive</option>
                  <option value="Detective">Detective</option>
                </select>
              </div>
              <div>
                <label>Nature</label>
                <select value={form.nature} onChange={e => setForm(f => ({ ...f, nature: e.target.value as ControlNature }))}>
                  {(['Manual', 'Automated', 'IT-dependent manual'] as ControlNature[]).map(n => <option key={n} value={n}>{n}</option>)}
                </select>
              </div>
            </div>
            <div>
              <label>Control description</label>
              <textarea
                value={form.control_description}
                onChange={e => setForm(f => ({ ...f, control_description: e.target.value }))}
                rows={2}
                placeholder="Describe the control activity..."
              />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div>
                <label>Control objective</label>
                <input value={form.control_objective} onChange={e => setForm(f => ({ ...f, control_objective: e.target.value }))} placeholder="What it prevents or detects..." />
              </div>
              <div>
                <label>Frequency</label>
                <select value={form.frequency} onChange={e => setForm(f => ({ ...f, frequency: e.target.value as ControlFrequency }))}>
                  {(['Continuous', 'Daily', 'Weekly', 'Monthly', 'Quarterly', 'Semi-annually', 'Annually', 'Ad hoc'] as ControlFrequency[]).map(fr => (
                    <option key={fr} value={fr}>{fr}</option>
                  ))}
                </select>
              </div>
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addControl}>Add control</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* CONTROLS REGISTER */}
      {subTab === 'controls' && (
        controls.length === 0 ? (
          <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
            No controls identified yet.
          </div>
        ) : (
          Object.entries(grouped).map(([area, areaControls]) => (
            <div key={area} className="card" style={{ marginBottom: 16 }}>
              <h3 style={{ marginBottom: 12 }}>{area} — {AREA_NAMES[area] ?? area}</h3>
              {areaControls.map(c => (
                <div key={c.id} style={{ padding: '12px 0', borderBottom: '1px solid var(--border)' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 8 }}>
                    <div>
                      {c.control_ref && <span style={{ fontWeight: 700, marginRight: 8 }}>{c.control_ref}</span>}
                      <span className="badge" style={{ marginRight: 4 }}>{c.control_type}</span>
                      <span className="badge" style={{ marginRight: 4 }}>{c.nature}</span>
                      <span className="badge">{c.frequency}</span>
                    </div>
                    <div style={{ display: 'flex', gap: 4 }}>
                      <button
                        className="btn"
                        style={{ fontSize: 11, padding: '3px 8px' }}
                        onClick={() => setShowTestForm(showTestForm === c.id ? null : c.id)}
                      >
                        + Test
                      </button>
                    </div>
                  </div>
                  <p style={{ fontSize: 14, marginBottom: 8 }}>{c.control_description}</p>
                  {c.control_objective && <p style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 8 }}>Objective: {c.control_objective}</p>}

                  {/* D&I assessment */}
                  <div style={{ display: 'flex', gap: 16, fontSize: 13 }}>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Design: </span>
                      <select
                        value={c.design_effective}
                        onChange={e => updateControl(c.id, 'design_effective', e.target.value)}
                        style={{ fontSize: 12, padding: '2px 6px' }}
                      >
                        {(['Effective', 'Ineffective', 'Not assessed'] as DesignEffectiveness[]).map(d => <option key={d} value={d}>{d}</option>)}
                      </select>
                    </div>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Implementation: </span>
                      <select
                        value={c.implementation_effective}
                        onChange={e => updateControl(c.id, 'implementation_effective', e.target.value)}
                        style={{ fontSize: 12, padding: '2px 6px' }}
                      >
                        {(['Effective', 'Ineffective', 'Not assessed'] as DesignEffectiveness[]).map(d => <option key={d} value={d}>{d}</option>)}
                      </select>
                    </div>
                  </div>

                  {/* Add test form */}
                  {showTestForm === c.id && (
                    <div style={{ padding: 12, background: 'var(--bg-subtle)', borderRadius: 'var(--radius)', marginTop: 8 }}>
                      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12, marginBottom: 12 }}>
                        <div>
                          <label>Procedure</label>
                          <select value={testForm.test_procedure} onChange={e => setTestForm(f => ({ ...f, test_procedure: e.target.value as TestProcedure }))}>
                            {(['Inquiry', 'Observation', 'Inspection', 'Reperformance', 'Recalculation', 'Walkthrough', 'Other'] as TestProcedure[]).map(p => (
                              <option key={p} value={p}>{p}</option>
                            ))}
                          </select>
                        </div>
                        <div>
                          <label>Planned sample size</label>
                          <input type="number" value={testForm.planned_sample_size} onChange={e => setTestForm(f => ({ ...f, planned_sample_size: e.target.value }))} />
                        </div>
                      </div>
                      <div style={{ marginBottom: 12 }}>
                        <label>Test description</label>
                        <textarea value={testForm.test_description} onChange={e => setTestForm(f => ({ ...f, test_description: e.target.value }))} rows={2} placeholder="Describe what is being tested..." />
                      </div>
                      <div style={{ display: 'flex', gap: 8 }}>
                        <button className="btn btn-primary" onClick={() => addTest(c.id)} style={{ fontSize: 12 }}>Add test</button>
                        <button className="btn" onClick={() => setShowTestForm(null)} style={{ fontSize: 12 }}>Cancel</button>
                      </div>
                    </div>
                  )}

                  {/* Existing tests */}
                  {c.tests.length > 0 && (
                    <div style={{ marginTop: 8, paddingLeft: 16, borderLeft: '2px solid var(--border)' }}>
                      {c.tests.map(t => (
                        <div key={t.id} style={{ padding: '6px 0', fontSize: 13 }}>
                          <span className="badge" style={{ marginRight: 4 }}>{t.test_procedure}</span>
                          <span>{t.test_description}</span>
                          <div style={{ display: 'flex', gap: 12, marginTop: 4 }}>
                            <select
                              value={t.status}
                              onChange={e => updateTest(t.id, 'status', e.target.value)}
                              style={{ fontSize: 11, padding: '2px 6px' }}
                            >
                              {(['Planned', 'In progress', 'Completed', 'N/A'] as ControlTestStatus[]).map(s => <option key={s} value={s}>{s}</option>)}
                            </select>
                            <select
                              value={t.conclusion ?? ''}
                              onChange={e => updateTest(t.id, 'conclusion', e.target.value || null)}
                              style={{ fontSize: 11, padding: '2px 6px', color: effColor(t.conclusion ?? '') }}
                            >
                              <option value="">No conclusion</option>
                              {(['Effective', 'Ineffective - deviation', 'Not tested'] as ControlTestConclusion[]).map(c => (
                                <option key={c} value={c}>{c}</option>
                              ))}
                            </select>
                            {t.planned_sample_size && (
                              <span style={{ color: 'var(--fg-muted)' }}>Sample: {t.items_tested ?? 0}/{t.planned_sample_size}</span>
                            )}
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              ))}
            </div>
          ))
        )
      )}

      {/* TEST RESULTS */}
      {subTab === 'tests' && (
        allTests.length === 0 ? (
          <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
            No tests planned yet. Add tests from the Controls register.
          </div>
        ) : (
          <div style={{ overflowX: 'auto' }}>
            <table style={{ fontSize: 13 }}>
              <thead>
                <tr>
                  <th>Control</th>
                  <th>Procedure</th>
                  <th>Description</th>
                  <th>Deviations</th>
                  <th>Status</th>
                  <th>Conclusion</th>
                </tr>
              </thead>
              <tbody>
                {controls.flatMap(c => c.tests.map(t => (
                  <tr key={t.id}>
                    <td style={{ fontWeight: 500 }}>{c.control_ref || c.area_code}</td>
                    <td><span className="badge">{t.test_procedure}</span></td>
                    <td style={{ maxWidth: 250 }}>{t.test_description}</td>
                    <td>
                      <input
                        type="number"
                        value={t.deviations_found ?? ''}
                        onChange={e => updateTest(t.id, 'deviations_found', e.target.value ? parseInt(e.target.value) : null)}
                        style={{ width: 50, fontSize: 12, textAlign: 'right' }}
                        min={0}
                      />
                      {t.items_tested && <span style={{ color: 'var(--fg-muted)', marginLeft: 4 }}>/ {t.items_tested}</span>}
                    </td>
                    <td>
                      <select
                        value={t.status}
                        onChange={e => updateTest(t.id, 'status', e.target.value)}
                        style={{ fontSize: 11, padding: '3px 6px' }}
                      >
                        {(['Planned', 'In progress', 'Completed', 'N/A'] as ControlTestStatus[]).map(s => <option key={s} value={s}>{s}</option>)}
                      </select>
                    </td>
                    <td>
                      <select
                        value={t.conclusion ?? ''}
                        onChange={e => updateTest(t.id, 'conclusion', e.target.value || null)}
                        style={{ fontSize: 11, padding: '3px 6px' }}
                      >
                        <option value="">—</option>
                        {(['Effective', 'Ineffective - deviation', 'Not tested'] as ControlTestConclusion[]).map(c => (
                          <option key={c} value={c}>{c}</option>
                        ))}
                      </select>
                    </td>
                  </tr>
                )))}
              </tbody>
            </table>
          </div>
        )
      )}
    </div>
  )
}
