import { useEffect, useState, useCallback } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  SubstantiveTest,
  SubstantiveTestType,
  SubstantiveConclusion,
  SubstantiveTestStatus,
} from '@/types/database'
import { AREA_NAMES, ASSERTION_DEFS, CATEGORY_COLORS } from '@/lib/audit-constants'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'


interface Props { engagementId: number }

const EMPTY = {
  area_code: 'REV',
  test_type: 'Test of details' as SubstantiveTestType,
  objective: '',
  procedure_description: '',
  assertions_covered: [] as string[],
}

export function SubstantiveTestingTab({ engagementId }: Props) {
  const [tests, setTests] = useState<SubstantiveTest[]>([])
  const [loading, setLoading] = useState(true)
  const [showForm, setShowForm] = useState(false)
  const [form, setForm] = useState({ ...EMPTY })

  const fetchAll = useCallback(async () => {
    const { data } = await supabase
      .from('substantive_tests')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('area_code')
      .order('id')
    setTests((data as SubstantiveTest[]) ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])
  useRealtimeSubscription('substantive_tests', fetchAll, `engagement_id=eq.${engagementId}`)

  async function addTest() {
    if (!form.objective.trim() || !form.procedure_description.trim()) return
    const { error } = await supabase.from('substantive_tests').insert({
      engagement_id: engagementId,
      area_code: form.area_code,
      test_type: form.test_type,
      objective: form.objective,
      procedure_description: form.procedure_description,
      assertions_covered: form.assertions_covered.length > 0 ? form.assertions_covered : null,
      status: 'Planned',
    })
    if (error) alert(error.message)
    else { setForm({ ...EMPTY }); setShowForm(false) }
  }

  async function updateTest(id: number, field: string, value: unknown) {
    await supabase.from('substantive_tests').update({ [field]: value } as any).eq('id', id)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading substantive tests...</p>

  const grouped = tests.reduce<Record<string, SubstantiveTest[]>>((acc, t) => {
    ;(acc[t.area_code] ??= []).push(t)
    return acc
  }, {})

  const completed = tests.filter(t => t.status === 'Completed').length
  const exceptions = tests.reduce((n, t) => n + (t.exceptions_found ?? 0), 0)
  const totalMisstatement = tests.reduce((n, t) => n + (t.misstatement_amount ?? 0), 0)

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Substantive Testing</h2>
        <button className="btn btn-primary" onClick={() => setShowForm(true)}>+ Add test</button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 330 / ISA 500 — Substantive procedures: tests of details and analytical procedures. {tests.length} test{tests.length !== 1 ? 's' : ''}.
      </p>

      {/* Summary */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{tests.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Tests planned</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>{completed}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Completed</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: exceptions > 0 ? '#e67e22' : 'var(--fg)' }}>{exceptions}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Exceptions</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: totalMisstatement > 0 ? 'var(--danger)' : 'var(--fg)' }}>
            £{Math.abs(totalMisstatement).toLocaleString()}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Misstatements</div>
        </div>
      </div>

      {/* Add form */}
      {showForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Plan a substantive test</h3>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={form.area_code} onChange={e => setForm(f => ({ ...f, area_code: e.target.value }))}>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Type</label>
                <select value={form.test_type} onChange={e => setForm(f => ({ ...f, test_type: e.target.value as SubstantiveTestType }))}>
                  <option value="Test of details">Test of details</option>
                  <option value="Substantive analytical procedure">Substantive analytical procedure</option>
                </select>
              </div>
            </div>
            <div>
              <label>Objective</label>
              <input
                value={form.objective}
                onChange={e => setForm(f => ({ ...f, objective: e.target.value }))}
                placeholder="e.g. Verify completeness of revenue..."
              />
            </div>
            <div>
              <label>Procedure</label>
              <textarea
                value={form.procedure_description}
                onChange={e => setForm(f => ({ ...f, procedure_description: e.target.value }))}
                rows={3}
                placeholder="Describe the detailed procedure..."
              />
            </div>
            <div>
              <label>Assertions covered</label>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                {ASSERTION_DEFS.map(a => (
                  <label key={a.code} style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 13, cursor: 'pointer' }}>
                    <input
                      type="checkbox"
                      checked={form.assertions_covered.includes(a.code)}
                      onChange={e => {
                        setForm(f => ({
                          ...f,
                          assertions_covered: e.target.checked
                            ? [...f.assertions_covered, a.code]
                            : f.assertions_covered.filter(x => x !== a.code),
                        }))
                      }}
                    />
                    <span style={{ color: CATEGORY_COLORS[a.category] }}>{a.code}</span>
                    <span style={{ color: 'var(--fg-muted)' }}>{a.label}</span>
                  </label>
                ))}
              </div>
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addTest}>Add test</button>
              <button className="btn" onClick={() => setShowForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {tests.length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No substantive tests planned yet.
        </div>
      ) : (
        Object.entries(grouped).map(([area, areaTests]) => (
          <div key={area} className="card" style={{ marginBottom: 16 }}>
            <h3 style={{ marginBottom: 12 }}>{area} — {AREA_NAMES[area] ?? area}</h3>
            <div style={{ display: 'grid', gap: 12 }}>
              {areaTests.map(t => (
                <div key={t.id} style={{ padding: '12px 0', borderBottom: '1px solid var(--border)' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 6 }}>
                    <div>
                      <span className="badge" style={{ marginRight: 4 }}>{t.test_type}</span>
                      {t.assertions_covered?.map(code => {
                        const def = ASSERTION_DEFS.find(d => d.code === code)
                        return (
                          <span key={code} className="badge" style={{ marginRight: 2, fontSize: 10, borderColor: def ? CATEGORY_COLORS[def.category] : undefined, color: def ? CATEGORY_COLORS[def.category] : undefined }}>{code}</span>
                        )
                      })}
                    </div>
                    <select
                      value={t.status}
                      onChange={e => updateTest(t.id, 'status', e.target.value)}
                      style={{ fontSize: 12, padding: '4px 8px' }}
                    >
                      {(['Planned', 'In progress', 'Completed', 'N/A'] as SubstantiveTestStatus[]).map(s => (
                        <option key={s} value={s}>{s}</option>
                      ))}
                    </select>
                  </div>
                  <div style={{ fontWeight: 500, fontSize: 14, marginBottom: 4 }}>{t.objective}</div>
                  <div style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 8 }}>{t.procedure_description}</div>

                  {/* Results */}
                  <div style={{ display: 'flex', gap: 16, fontSize: 13 }}>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Items: </span>
                      <input
                        type="number"
                        value={t.items_tested ?? ''}
                        onChange={e => updateTest(t.id, 'items_tested', e.target.value ? parseInt(e.target.value) : null)}
                        style={{ width: 50, fontSize: 12 }}
                        min={0}
                      />
                    </div>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Exceptions: </span>
                      <input
                        type="number"
                        value={t.exceptions_found ?? ''}
                        onChange={e => updateTest(t.id, 'exceptions_found', e.target.value ? parseInt(e.target.value) : null)}
                        style={{ width: 50, fontSize: 12 }}
                        min={0}
                      />
                    </div>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Misstatement (£): </span>
                      <input
                        type="number"
                        value={t.misstatement_amount ?? ''}
                        onChange={e => updateTest(t.id, 'misstatement_amount', e.target.value ? parseFloat(e.target.value) : null)}
                        style={{ width: 80, fontSize: 12 }}
                      />
                    </div>
                    <div>
                      <span style={{ color: 'var(--fg-muted)' }}>Conclusion: </span>
                      <select
                        value={t.conclusion ?? ''}
                        onChange={e => updateTest(t.id, 'conclusion', e.target.value || null)}
                        style={{ fontSize: 12, padding: '2px 6px' }}
                      >
                        <option value="">—</option>
                        {(['Satisfactory', 'Unsatisfactory', 'Further work required'] as SubstantiveConclusion[]).map(c => (
                          <option key={c} value={c}>{c}</option>
                        ))}
                      </select>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        ))
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="substantive" />
    </div>
  )
}
