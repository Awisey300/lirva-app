import { useEffect, useState, useCallback, Fragment } from 'react'
import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'

// Types for library data (not in generated types — using (supabase.from as any) pattern)
interface LibraryProcedure {
  id: string
  area_code: string
  ptype: 'A' | 'D' | 'O'
  body: string
  sort: number
  responds_to: string | null
}

interface LibraryRisk {
  id: string
  area_code: string
  title: string
  sort: number
  risk_classification: string | null
  significant: boolean
  fraud_flag: boolean
  inherent_risk_factors: string | null
}

interface EngagementExclusion {
  id: number
  engagement_id: number
  item_type: 'risk' | 'procedure'
  item_id: string
  rationale: string
}

interface CustomProcedure {
  id: number
  engagement_id: number
  custom_procedure_id: string
  area_code: string | null
  ptype: 'A' | 'D' | 'O'
  responds_to: string | null
  body: string
  rationale: string
  created_by: string
  created_at: string
}

interface CustomRisk {
  id: number
  engagement_id: number
  custom_risk_id: string
  area_code: string | null
  title: string
  assertions: string | null
  inherent_risk_factors: string | null
  risk_classification: string
  significant: boolean
  fraud_flag: boolean
  body: string
  rationale: string
  created_by: string
  created_at: string
}

// Unified risk type used for display and linking
interface UnifiedRisk {
  id: string
  area_code: string
  title: string
  risk_classification: string | null
  significant: boolean
  fraud_flag: boolean
  source: 'library' | 'custom'
}

interface Props { engagementId: number }

const PTYPE_LABELS: Record<string, string> = {
  D: 'Test of details',
  A: 'Substantive analytical procedures',
  O: 'Other substantive procedures',
}

const PTYPE_COLORS: Record<string, string> = {
  D: '#3b82f6',
  A: '#8b5cf6',
  O: '#10b981',
}

type ExpandedState = Record<string, boolean>

const EMPTY_FORM = {
  area_code: '',
  ptype: 'D' as 'A' | 'D' | 'O',
  body: '',
  responds_to: [] as string[],
  rationale: '',
}

export function ProceduresTab({ engagementId }: Props) {
  const [procedures, setProcedures] = useState<LibraryProcedure[]>([])
  const [risks, setRisks] = useState<LibraryRisk[]>([])
  const [exclusions, setExclusions] = useState<EngagementExclusion[]>([])
  const [customProcedures, setCustomProcedures] = useState<CustomProcedure[]>([])
  const [customRisks, setCustomRisks] = useState<CustomRisk[]>([])
  const [loading, setLoading] = useState(true)
  const [areaFilter, setAreaFilter] = useState<string>('all')
  const [ptypeFilter, setPtypeFilter] = useState<string>('all')
  const [expanded, setExpanded] = useState<ExpandedState>({})
  const [convertingId, setConvertingId] = useState<string | null>(null)
  const [convertTarget, setConvertTarget] = useState<'substantive' | 'control'>('substantive')

  // Custom procedure form state
  const [showCustomForm, setShowCustomForm] = useState(false)
  const [customForm, setCustomForm] = useState(EMPTY_FORM)
  const [saving, setSaving] = useState(false)
  const [editingCustomId, setEditingCustomId] = useState<number | null>(null)
  const [deletingCustomId, setDeletingCustomId] = useState<number | null>(null)

  const fetchAll = useCallback(async () => {
    const [procRes, riskRes, exclRes, customProcRes, customRiskRes] = await Promise.all([
      (supabase.from as any)('library_procedures').select('*').order('area_code').order('sort'),
      (supabase.from as any)('library_risks').select('*').order('area_code').order('sort'),
      (supabase.from as any)('engagement_exclusions')
        .select('*')
        .eq('engagement_id', engagementId)
        .eq('item_type', 'procedure'),
      (supabase.from as any)('engagement_custom_procedures')
        .select('*')
        .eq('engagement_id', engagementId)
        .order('created_at'),
      (supabase.from as any)('engagement_custom_risks')
        .select('*')
        .eq('engagement_id', engagementId)
        .order('created_at'),
    ])
    setProcedures(procRes.data ?? [])
    setRisks(riskRes.data ?? [])
    setExclusions(exclRes.data ?? [])
    setCustomProcedures(customProcRes.data ?? [])
    setCustomRisks(customRiskRes.data ?? [])
    setLoading(false)
  }, [engagementId])

  useEffect(() => { fetchAll() }, [fetchAll])

  // Build unified risk list (library + custom)
  const allRisks: UnifiedRisk[] = [
    ...risks.map(r => ({
      id: r.id,
      area_code: r.area_code,
      title: r.title,
      risk_classification: r.risk_classification,
      significant: r.significant,
      fraud_flag: r.fraud_flag,
      source: 'library' as const,
    })),
    ...customRisks.map(cr => ({
      id: cr.custom_risk_id,
      area_code: cr.area_code ?? '',
      title: cr.title,
      risk_classification: cr.risk_classification,
      significant: cr.significant,
      fraud_flag: cr.fraud_flag,
      source: 'custom' as const,
    })),
  ]

  const riskMap = new Map(allRisks.map(r => [r.id, r]))

  // Parse responds_to into array
  function getRespondingRisks(respondsTo: string | null): UnifiedRisk[] {
    if (!respondsTo) return []
    return respondsTo
      .split(',')
      .map(id => id.trim())
      .map(id => riskMap.get(id))
      .filter((r): r is UnifiedRisk => r != null)
  }

  // Check if a procedure is excluded for this engagement
  const excludedIds = new Set(exclusions.map(e => e.item_id))

  // Generate next custom procedure ID
  function nextCustomId(ptype: string): string {
    const prefix = `ENG.${ptype}`
    const existingNums = customProcedures
      .filter(cp => cp.custom_procedure_id.startsWith(prefix))
      .map(cp => {
        const num = parseInt(cp.custom_procedure_id.replace(prefix, ''), 10)
        return isNaN(num) ? 0 : num
      })
    const max = existingNums.length > 0 ? Math.max(...existingNums) : 0
    return `${prefix}${max + 1}`
  }

  // Get risks for a given area (for the responds_to multi-select)
  function risksForArea(areaCode: string): UnifiedRisk[] {
    if (!areaCode) return allRisks
    return allRisks.filter(r => r.area_code === areaCode)
  }

  async function excludeProcedure(procId: string) {
    const rationale = prompt('Rationale for exclusion (ISA 315R documented judgement):')
    if (!rationale) return
    const { error } = await (supabase.from as any)('engagement_exclusions').insert({
      engagement_id: engagementId,
      item_type: 'procedure',
      item_id: procId,
      rationale,
    })
    if (error) alert(error.message)
    else fetchAll()
  }

  async function reinstateExclusion(procId: string) {
    const excl = exclusions.find(e => e.item_id === procId)
    if (!excl) return
    await (supabase.from as any)('engagement_exclusions').delete().eq('id', excl.id)
    fetchAll()
  }

  async function convertToTest(proc: LibraryProcedure) {
    if (convertTarget === 'substantive') {
      const respondingRisks = getRespondingRisks(proc.responds_to)
      const { error } = await supabase.from('substantive_tests').insert({
        engagement_id: engagementId,
        area_code: proc.area_code,
        test_type: proc.ptype === 'A' ? 'Substantive analytical procedure' : proc.ptype === 'O' ? 'Other substantive procedure' : 'Test of details',
        objective: `Respond to: ${respondingRisks.map(r => r.id).join(', ')}`,
        procedure_description: proc.body,
        assertions_covered: null,
        status: 'Planned',
      } as any)
      if (error) alert(error.message)
      else {
        setConvertingId(null)
        alert('Substantive test created — see the Substantive tab.')
      }
    } else {
      const { error } = await supabase.from('engagement_controls').insert({
        engagement_id: engagementId,
        area_code: proc.area_code,
        control_ref: `${proc.area_code}-C${Date.now() % 1000}`,
        control_description: proc.body,
        control_objective: `From library procedure ${proc.id}`,
        control_type: 'Detective',
        nature: 'Manual',
        frequency: 'Annually',
        design_effective: 'Not assessed',
        implementation_effective: 'Not assessed',
      } as any)
      if (error) alert(error.message)
      else {
        setConvertingId(null)
        alert('Control created — see the Controls tab.')
      }
    }
  }

  // Save custom procedure (create or update)
  async function saveCustomProcedure() {
    if (!customForm.body.trim()) { alert('Procedure body is required.'); return }
    if (!customForm.rationale.trim()) { alert('Rationale is required (ISA 315R documented judgement).'); return }
    setSaving(true)

    const payload = {
      engagement_id: engagementId,
      custom_procedure_id: editingCustomId
        ? customProcedures.find(cp => cp.id === editingCustomId)!.custom_procedure_id
        : nextCustomId(customForm.ptype),
      area_code: customForm.area_code || null,
      ptype: customForm.ptype,
      responds_to: customForm.responds_to.length > 0 ? customForm.responds_to.join(', ') : null,
      body: customForm.body.trim(),
      rationale: customForm.rationale.trim(),
      created_by: 'practitioner',
    }

    if (editingCustomId) {
      const { error } = await (supabase.from as any)('engagement_custom_procedures')
        .update(payload)
        .eq('id', editingCustomId)
      if (error) { alert(error.message); setSaving(false); return }
    } else {
      const { error } = await (supabase.from as any)('engagement_custom_procedures')
        .insert(payload)
      if (error) { alert(error.message); setSaving(false); return }
    }

    setSaving(false)
    setShowCustomForm(false)
    setEditingCustomId(null)
    setCustomForm(EMPTY_FORM)
    fetchAll()
  }

  async function deleteCustomProcedure(id: number) {
    const { error } = await (supabase.from as any)('engagement_custom_procedures')
      .delete()
      .eq('id', id)
    if (error) alert(error.message)
    else {
      setDeletingCustomId(null)
      fetchAll()
    }
  }

  function startEditCustom(cp: CustomProcedure) {
    setEditingCustomId(cp.id)
    setCustomForm({
      area_code: cp.area_code ?? '',
      ptype: cp.ptype,
      body: cp.body,
      responds_to: cp.responds_to ? cp.responds_to.split(',').map(s => s.trim()) : [],
      rationale: cp.rationale,
    })
    setShowCustomForm(true)
  }

  function cancelForm() {
    setShowCustomForm(false)
    setEditingCustomId(null)
    setCustomForm(EMPTY_FORM)
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading procedures library...</p>

  // Filter library procedures
  let filtered = procedures
  if (areaFilter !== 'all') filtered = filtered.filter(p => p.area_code === areaFilter)
  if (ptypeFilter !== 'all') filtered = filtered.filter(p => p.ptype === ptypeFilter)

  // Filter custom procedures
  let filteredCustom = customProcedures
  if (areaFilter !== 'all') filteredCustom = filteredCustom.filter(p => p.area_code === areaFilter)
  if (ptypeFilter !== 'all') filteredCustom = filteredCustom.filter(p => p.ptype === ptypeFilter)

  // Group library by area
  const grouped = filtered.reduce<Record<string, LibraryProcedure[]>>((acc, p) => {
    ;(acc[p.area_code] ??= []).push(p)
    return acc
  }, {})

  // Group custom by area
  const customGrouped = filteredCustom.reduce<Record<string, CustomProcedure[]>>((acc, p) => {
    const key = p.area_code ?? '_cross'
    ;(acc[key] ??= []).push(p)
    return acc
  }, {})

  // All areas with procedures (library + custom)
  const allAreaCodes = new Set([
    ...procedures.map(p => p.area_code),
    ...customProcedures.filter(cp => cp.area_code).map(cp => cp.area_code!),
  ])
  const activeAreas = [...allAreaCodes].sort()

  // Stats
  const totalProcs = procedures.length
  const excludedCount = excludedIds.size
  const activeProcs = totalProcs - excludedCount
  const customCount = customProcedures.length

  // Available risks for the form's responds_to selector
  const formAreaRisks = risksForArea(customForm.area_code)

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
        <h2>Procedures Library</h2>
        <button
          className="btn btn-primary"
          style={{ fontSize: 13, padding: '6px 14px' }}
          onClick={() => { setShowCustomForm(true); setEditingCustomId(null); setCustomForm(EMPTY_FORM) }}
        >
          + Add custom procedure
        </button>
      </div>
      <p style={{ color: 'var(--fg-muted)', marginBottom: 16, fontSize: 14 }}>
        ISA 330 — Library audit procedures linked to identified risks. Convert procedures to engagement-level tests or add custom procedures.
      </p>

      {/* Custom procedure form */}
      {showCustomForm && (
        <div className="card" style={{ marginBottom: 24, padding: 20, border: '1px solid var(--accent)', borderRadius: 'var(--radius)' }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
            <h3 style={{ margin: 0, fontSize: 16 }}>
              {editingCustomId ? 'Edit custom procedure' : 'New custom procedure'}
            </h3>
            <button className="btn" style={{ fontSize: 12, padding: '3px 8px' }} onClick={cancelForm}>✕ Cancel</button>
          </div>

          <div style={{ display: 'grid', gap: 16 }}>
            {/* Area + Type row */}
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div>
                <label style={{ fontSize: 12, display: 'block', marginBottom: 4 }}>Area (or leave blank for cross-cutting)</label>
                <select
                  value={customForm.area_code}
                  onChange={e => setCustomForm(prev => ({ ...prev, area_code: e.target.value, responds_to: [] }))}
                  style={{ width: '100%', fontSize: 13 }}
                >
                  <option value="">— Cross-cutting —</option>
                  {activeAreas.map(a => (
                    <option key={a} value={a}>{a} — {AREA_NAMES[a] ?? a}</option>
                  ))}
                </select>
              </div>
              <div>
                <label style={{ fontSize: 12, display: 'block', marginBottom: 4 }}>Procedure type</label>
                <select
                  value={customForm.ptype}
                  onChange={e => setCustomForm(prev => ({ ...prev, ptype: e.target.value as 'A' | 'D' | 'O' }))}
                  style={{ width: '100%', fontSize: 13 }}
                >
                  <option value="D">D — Test of details</option>
                  <option value="A">A — Substantive analytical procedures</option>
                  <option value="O">O — Other substantive procedures</option>
                </select>
              </div>
            </div>

            {/* Procedure body */}
            <div>
              <label style={{ fontSize: 12, display: 'block', marginBottom: 4 }}>Procedure description *</label>
              <textarea
                value={customForm.body}
                onChange={e => setCustomForm(prev => ({ ...prev, body: e.target.value }))}
                rows={4}
                style={{ width: '100%', fontSize: 13, resize: 'vertical' }}
                placeholder="Describe the audit procedure to be performed..."
              />
            </div>

            {/* Responds to — risk multi-select */}
            <div>
              <label style={{ fontSize: 12, display: 'block', marginBottom: 4 }}>
                Responds to risks (select which risks this procedure addresses)
              </label>
              {formAreaRisks.length === 0 ? (
                <p style={{ fontSize: 12, color: 'var(--fg-muted)', margin: 0 }}>
                  {customForm.area_code ? 'No library risks for this area.' : 'Select an area to see risks, or leave blank for cross-cutting.'}
                </p>
              ) : (
                <div style={{ maxHeight: 180, overflowY: 'auto', border: '1px solid var(--border)', borderRadius: 'var(--radius)', padding: 8 }}>
                  {formAreaRisks.map(r => (
                    <label key={r.id} style={{ display: 'flex', alignItems: 'start', gap: 6, fontSize: 12, cursor: 'pointer', marginBottom: 4 }}>
                      <input
                        type="checkbox"
                        checked={customForm.responds_to.includes(r.id)}
                        onChange={e => {
                          setCustomForm(prev => ({
                            ...prev,
                            responds_to: e.target.checked
                              ? [...prev.responds_to, r.id]
                              : prev.responds_to.filter(id => id !== r.id),
                          }))
                        }}
                        style={{ marginTop: 2 }}
                      />
                      <span>
                        <span style={{
                          fontWeight: 700,
                          color: r.significant ? '#e67e22' : r.risk_classification === 'Higher' ? '#3b82f6' : 'var(--fg)',
                        }}>
                          {r.id}
                          {r.significant && ' ⚠'}
                          {r.fraud_flag && ' 🔴'}
                        </span>
                        {' '}{r.title}
                        {r.source === 'custom' && (
                          <span style={{ color: '#8b5cf6', fontWeight: 700, marginLeft: 4, fontSize: 10 }}>[Custom]</span>
                        )}
                      </span>
                    </label>
                  ))}
                </div>
              )}
            </div>

            {/* Rationale */}
            <div>
              <label style={{ fontSize: 12, display: 'block', marginBottom: 4 }}>Rationale * (ISA 315R documented judgement)</label>
              <textarea
                value={customForm.rationale}
                onChange={e => setCustomForm(prev => ({ ...prev, rationale: e.target.value }))}
                rows={2}
                style={{ width: '100%', fontSize: 13, resize: 'vertical' }}
                placeholder="Why is this procedure needed for this engagement? e.g. prior-year finding, industry-specific regulation..."
              />
            </div>

            {/* ID preview + save */}
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <span style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                ID: {editingCustomId
                  ? customProcedures.find(cp => cp.id === editingCustomId)?.custom_procedure_id
                  : nextCustomId(customForm.ptype)}
              </span>
              <button
                className="btn btn-primary"
                style={{ fontSize: 13, padding: '6px 16px' }}
                onClick={saveCustomProcedure}
                disabled={saving}
              >
                {saving ? 'Saving...' : editingCustomId ? 'Update procedure' : 'Add procedure'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Summary */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{totalProcs}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Library procedures</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>{activeProcs}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Active for engagement</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: excludedCount > 0 ? '#e67e22' : 'var(--fg)' }}>{excludedCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Excluded</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: customCount > 0 ? '#8b5cf6' : 'var(--fg)' }}>{customCount}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Custom procedures</div>
        </div>
      </div>

      {/* Filters */}
      <div style={{ display: 'flex', gap: 12, marginBottom: 24, flexWrap: 'wrap' }}>
        <div>
          <label style={{ fontSize: 12 }}>Area</label>
          <select value={areaFilter} onChange={e => setAreaFilter(e.target.value)} style={{ fontSize: 13 }}>
            <option value="all">All areas ({totalProcs + customCount})</option>
            {activeAreas.map(a => {
              const count = procedures.filter(p => p.area_code === a).length
                + customProcedures.filter(cp => cp.area_code === a).length
              return <option key={a} value={a}>{a} — {AREA_NAMES[a] ?? a} ({count})</option>
            })}
          </select>
        </div>
        <div>
          <label style={{ fontSize: 12 }}>Type</label>
          <select value={ptypeFilter} onChange={e => setPtypeFilter(e.target.value)} style={{ fontSize: 13 }}>
            <option value="all">All types</option>
            <option value="D">D — Test of details ({procedures.filter(p => p.ptype === 'D').length + customProcedures.filter(p => p.ptype === 'D').length})</option>
            <option value="A">A — Analytical ({procedures.filter(p => p.ptype === 'A').length + customProcedures.filter(p => p.ptype === 'A').length})</option>
            <option value="O">O — Other substantive ({procedures.filter(p => p.ptype === 'O').length + customProcedures.filter(p => p.ptype === 'O').length})</option>
          </select>
        </div>
      </div>

      {/* Custom procedures section (cross-cutting — no area) */}
      {customGrouped['_cross'] && customGrouped['_cross'].length > 0 && (
        <div className="card" style={{ marginBottom: 16, border: '1px solid #8b5cf6' }}>
          <div
            style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', cursor: 'pointer', marginBottom: expanded['_cross'] ? 12 : 0 }}
            onClick={() => setExpanded(prev => ({ ...prev, '_cross': !prev['_cross'] }))}
          >
            <div>
              <span style={{ fontWeight: 700, marginRight: 8, color: '#8b5cf6' }}>ENG</span>
              <span style={{ fontWeight: 500 }}>Cross-cutting custom procedures</span>
              <span style={{ marginLeft: 12, fontSize: 12, color: 'var(--fg-muted)' }}>
                {customGrouped['_cross'].length} procedure{customGrouped['_cross'].length !== 1 ? 's' : ''}
              </span>
            </div>
            <span style={{ fontSize: 12 }}>{expanded['_cross'] ? '▾' : '▸'}</span>
          </div>
          {expanded['_cross'] && (
            <div style={{ display: 'grid', gap: 8 }}>
              {renderCustomProcedures(customGrouped['_cross'])}
            </div>
          )}
        </div>
      )}

      {/* Procedure cards by area (library + custom merged) */}
      {Object.keys(grouped).length === 0 && Object.keys(customGrouped).filter(k => k !== '_cross').length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          No procedures match the current filter.
        </div>
      ) : (
        [...new Set([...Object.keys(grouped), ...Object.keys(customGrouped).filter(k => k !== '_cross')])].sort().map(area => {
          const areaProcs = grouped[area] ?? []
          const areaCustom = customGrouped[area] ?? []
          const totalInArea = areaProcs.length + areaCustom.length

          return (
            <div key={area} className="card" style={{ marginBottom: 16 }}>
              <div
                style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', cursor: 'pointer', marginBottom: expanded[area] ? 12 : 0 }}
                onClick={() => setExpanded(prev => ({ ...prev, [area]: !prev[area] }))}
              >
                <div>
                  <span style={{ fontWeight: 700, marginRight: 8 }}>{area}</span>
                  <span style={{ fontWeight: 500 }}>{AREA_NAMES[area] ?? area}</span>
                  <span style={{ marginLeft: 12, fontSize: 12, color: 'var(--fg-muted)' }}>
                    {totalInArea} procedure{totalInArea !== 1 ? 's' : ''}
                    {areaCustom.length > 0 && (
                      <span style={{ color: '#8b5cf6', marginLeft: 4 }}>· {areaCustom.length} custom</span>
                    )}
                    {areaProcs.some(p => excludedIds.has(p.id)) && (
                      <span style={{ color: '#e67e22', marginLeft: 4 }}>
                        · {areaProcs.filter(p => excludedIds.has(p.id)).length} excluded
                      </span>
                    )}
                  </span>
                  {ENTITY_AREAS.has(area) && (
                    <span className="badge" style={{ marginLeft: 8, fontSize: 10, color: '#e67e22' }}>Entity-level</span>
                  )}
                </div>
                <span style={{ fontSize: 12 }}>{expanded[area] ? '▾' : '▸'}</span>
              </div>

              {expanded[area] && (
                <div style={{ display: 'grid', gap: 8 }}>
                  {/* Library procedures */}
                  {areaProcs.map(proc => {
                    const isExcluded = excludedIds.has(proc.id)
                    const respondingRisks = getRespondingRisks(proc.responds_to)
                    const isConverting = convertingId === proc.id

                    return (
                      <div
                        key={proc.id}
                        style={{
                          padding: 12,
                          borderRadius: 'var(--radius)',
                          background: isExcluded ? 'var(--bg)' : 'var(--bg-subtle)',
                          opacity: isExcluded ? 0.5 : 1,
                          borderLeft: `3px solid ${PTYPE_COLORS[proc.ptype] ?? 'var(--border)'}`,
                        }}
                      >
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 6 }}>
                          <div>
                            <span style={{ fontWeight: 700, fontSize: 13, marginRight: 6 }}>{proc.id}</span>
                            <span className="badge" style={{ fontSize: 10, color: PTYPE_COLORS[proc.ptype] }}>
                              {proc.ptype} — {PTYPE_LABELS[proc.ptype]}
                            </span>
                            {isExcluded && (
                              <span className="badge" style={{ fontSize: 10, color: '#e67e22', marginLeft: 4 }}>Excluded</span>
                            )}
                          </div>
                          <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                            {!isExcluded ? (
                              <>
                                <button
                                  className="btn"
                                  style={{ fontSize: 11, padding: '3px 8px' }}
                                  onClick={(e) => { e.stopPropagation(); setConvertingId(isConverting ? null : proc.id) }}
                                >
                                  {isConverting ? '✕ Cancel' : '→ Convert'}
                                </button>
                                <button
                                  className="btn"
                                  style={{ fontSize: 11, padding: '3px 8px', color: '#e67e22' }}
                                  onClick={(e) => { e.stopPropagation(); excludeProcedure(proc.id) }}
                                >
                                  Exclude
                                </button>
                              </>
                            ) : (
                              <button
                                className="btn"
                                style={{ fontSize: 11, padding: '3px 8px', color: 'var(--accent)' }}
                                onClick={(e) => { e.stopPropagation(); reinstateExclusion(proc.id) }}
                              >
                                Reinstate
                              </button>
                            )}
                          </div>
                        </div>

                        <p style={{ fontSize: 13, lineHeight: 1.5, marginBottom: 8 }}>{proc.body}</p>

                        {/* Responds to */}
                        {respondingRisks.length > 0 && (
                          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
                            <span style={{ fontWeight: 600 }}>Responds to: </span>
                            {respondingRisks.map((r, i) => (
                              <Fragment key={r.id}>
                                {i > 0 && <span> · </span>}
                                <span
                                  style={{
                                    color: r.significant ? '#e67e22' : r.risk_classification === 'Higher' ? '#3b82f6' : 'var(--fg-muted)',
                                    fontWeight: r.significant ? 700 : 400,
                                  }}
                                  title={r.title}
                                >
                                  {r.id}
                                  {r.significant && ' ⚠'}
                                  {r.fraud_flag && ' 🔴'}
                                  {r.source === 'custom' && ' ✦'}
                                </span>
                              </Fragment>
                            ))}
                          </div>
                        )}

                        {/* Convert panel */}
                        {isConverting && (
                          <div style={{ marginTop: 8, padding: 12, background: 'var(--bg)', borderRadius: 'var(--radius)', border: '1px solid var(--border)' }}>
                            <div style={{ fontSize: 13, fontWeight: 600, marginBottom: 8 }}>Convert to engagement-level test</div>
                            <div style={{ display: 'flex', gap: 12, alignItems: 'center' }}>
                              <label style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 13, cursor: 'pointer' }}>
                                <input
                                  type="radio"
                                  name={`convert-${proc.id}`}
                                  checked={convertTarget === 'substantive'}
                                  onChange={() => setConvertTarget('substantive')}
                                />
                                Substantive test
                              </label>
                              <label style={{ display: 'flex', alignItems: 'center', gap: 4, fontSize: 13, cursor: 'pointer' }}>
                                <input
                                  type="radio"
                                  name={`convert-${proc.id}`}
                                  checked={convertTarget === 'control'}
                                  onChange={() => setConvertTarget('control')}
                                />
                                Control
                              </label>
                              <button
                                className="btn btn-primary"
                                style={{ fontSize: 12, padding: '4px 12px', marginLeft: 'auto' }}
                                onClick={() => convertToTest(proc)}
                              >
                                Create {convertTarget === 'substantive' ? 'substantive test' : 'control'}
                              </button>
                            </div>
                          </div>
                        )}
                      </div>
                    )
                  })}

                  {/* Custom procedures for this area */}
                  {areaCustom.length > 0 && renderCustomProcedures(areaCustom)}
                </div>
              )}
            </div>
          )
        })
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="procedures" />
    </div>
  )

  function renderCustomProcedures(customs: CustomProcedure[]) {
    return customs.map(cp => {
      const respondingRisks = getRespondingRisks(cp.responds_to)
      const isDeleting = deletingCustomId === cp.id

      return (
        <div
          key={`custom-${cp.id}`}
          style={{
            padding: 12,
            borderRadius: 'var(--radius)',
            background: 'var(--bg-subtle)',
            borderLeft: `3px solid ${PTYPE_COLORS[cp.ptype] ?? 'var(--border)'}`,
            border: '1px dashed #8b5cf6',
          }}
        >
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'start', gap: 12, marginBottom: 6 }}>
            <div>
              <span style={{ fontWeight: 700, fontSize: 13, marginRight: 6 }}>{cp.custom_procedure_id}</span>
              <span className="badge" style={{ fontSize: 10, color: PTYPE_COLORS[cp.ptype] }}>
                {cp.ptype} — {PTYPE_LABELS[cp.ptype]}
              </span>
              <span className="badge" style={{ fontSize: 10, color: '#8b5cf6', marginLeft: 4, fontWeight: 700 }}>Custom</span>
            </div>
            <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
              <button
                className="btn"
                style={{ fontSize: 11, padding: '3px 8px' }}
                onClick={(e) => { e.stopPropagation(); startEditCustom(cp) }}
              >
                Edit
              </button>
              <button
                className="btn"
                style={{ fontSize: 11, padding: '3px 8px', color: '#ef4444' }}
                onClick={(e) => { e.stopPropagation(); setDeletingCustomId(isDeleting ? null : cp.id) }}
              >
                {isDeleting ? '✕' : 'Delete'}
              </button>
            </div>
          </div>

          <p style={{ fontSize: 13, lineHeight: 1.5, marginBottom: 8 }}>{cp.body}</p>

          {/* Rationale */}
          <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: respondingRisks.length > 0 ? 4 : 0 }}>
            <span style={{ fontWeight: 600 }}>Rationale: </span>{cp.rationale}
          </div>

          {/* Responds to */}
          {respondingRisks.length > 0 && (
            <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>
              <span style={{ fontWeight: 600 }}>Responds to: </span>
              {respondingRisks.map((r, i) => (
                <Fragment key={r.id}>
                  {i > 0 && <span> · </span>}
                  <span
                    style={{
                      color: r.significant ? '#e67e22' : r.risk_classification === 'Higher' ? '#3b82f6' : 'var(--fg-muted)',
                      fontWeight: r.significant ? 700 : 400,
                    }}
                    title={r.title}
                  >
                    {r.id}
                    {r.significant && ' ⚠'}
                    {r.fraud_flag && ' 🔴'}
                    {r.source === 'custom' && ' ✦'}
                  </span>
                </Fragment>
              ))}
            </div>
          )}

          {/* Created by / timestamp */}
          <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginTop: 6, opacity: 0.7 }}>
            Added by {cp.created_by} · {new Date(cp.created_at).toLocaleDateString()}
          </div>

          {/* Delete confirmation */}
          {isDeleting && (
            <div style={{ marginTop: 8, padding: 10, background: 'var(--bg)', borderRadius: 'var(--radius)', border: '1px solid #ef4444' }}>
              <div style={{ fontSize: 13, marginBottom: 8 }}>Delete this custom procedure? This cannot be undone.</div>
              <div style={{ display: 'flex', gap: 8 }}>
                <button
                  className="btn"
                  style={{ fontSize: 12, padding: '4px 12px', color: '#ef4444' }}
                  onClick={() => deleteCustomProcedure(cp.id)}
                >
                  Confirm delete
                </button>
                <button
                  className="btn"
                  style={{ fontSize: 12, padding: '4px 12px' }}
                  onClick={() => setDeletingCustomId(null)}
                >
                  Cancel
                </button>
              </div>
            </div>
          )}

        </div>
      )
    })
  }
}
