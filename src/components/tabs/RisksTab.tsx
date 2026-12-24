import { useEffect, useState, useCallback, Fragment } from 'react'
import { supabase } from '@/lib/supabase'
import { useRealtimeSubscription } from '@/hooks/useRealtimeSubscription'
import type {
  LibraryRisk,
  EngagementRiskOverride,
  EngagementExclusion,
  EngagementCustomRisk,
  MergedRisk,
  RiskClassification,
  RiskAssertion,
  EngagementRiskAssertion,
} from '@/types/database'

// Risk document types
interface RiskDocument {
  id: number
  engagement_id: number
  area_code: string
  risk_id: string | null
  document_type: string
  title: string
  description: string | null
  content: string | null
  file_name: string | null
  file_path: string | null
  file_size: number | null
  file_type: string | null
  isa_reference: string | null
  status: 'Draft' | 'Prepared' | 'Under review' | 'Signed off'
  created_at: string
  updated_at: string
}

interface RiskDocCount {
  engagement_id: number
  area_code: string
  total_documents: number
  draft_count: number
  prepared_count: number
  signed_off_count: number
}

const DOC_TYPES = [
  'Risk assessment memo',
  'Rebuttal memo',
  'Estimate & judgment rationale',
  'Fraud risk assessment',
  'Management representation extract',
  'External confirmation',
  'Other supporting document',
] as const

const DOC_STATUS_COLORS: Record<string, string> = {
  Draft: '#6b7280',
  Prepared: '#3b82f6',
  'Under review': '#e67e22',
  'Signed off': 'var(--accent)',
}

// ISA 315R assertion definitions
const ASSERTION_DEFS: { code: string; label: string; category: 'BS' | 'IS' | 'PD' }[] = [
  // Balance sheet
  { code: 'EX',   label: 'Existence',       category: 'BS' },
  { code: 'RO',   label: 'Rights & Oblig.', category: 'BS' },
  { code: 'CO_B', label: 'Completeness',    category: 'BS' },
  { code: 'VA',   label: 'Valuation',       category: 'BS' },
  // Income statement
  { code: 'OC',   label: 'Occurrence',      category: 'IS' },
  { code: 'CO_I', label: 'Completeness',    category: 'IS' },
  { code: 'AC',   label: 'Accuracy',        category: 'IS' },
  { code: 'CU',   label: 'Cut-off',         category: 'IS' },
  { code: 'CL_I', label: 'Classification',  category: 'IS' },
  // Presentation & disclosure
  { code: 'OR',   label: 'Occ. & Rights',   category: 'PD' },
  { code: 'CO_P', label: 'Completeness',    category: 'PD' },
  { code: 'CU_P', label: 'Class. & Underst.', category: 'PD' },
  { code: 'AV',   label: 'Acc. & Valuation', category: 'PD' },
]

const CATEGORY_LABELS: Record<string, string> = { BS: 'Balance sheet', IS: 'Transactions', PD: 'Disclosure' }
const CATEGORY_COLORS: Record<string, string> = { BS: '#8b5cf6', IS: '#3b82f6', PD: '#10b981' }

const AREA_NAMES: Record<string, string> = {
  // Account risk assessment
  CSH: 'Cash & bank', REC: 'Receivables', INV: 'Inventory', PPE: 'Property, plant & equipment',
  PAY: 'Payables', LON: 'Loans & borrowings', PRV: 'Provisions', LEA: 'Leases',
  EQY: 'Equity & reserves', REV: 'Revenue', PUR: 'Purchases', EXP: 'Expenses',
  PRL: 'Payroll', TAX: 'Tax', IVT: 'Investments & financial instruments',
  DRV: 'Deferred revenue & contract liabilities', ICA: 'Intercompany balances',
  BNF: 'Employee benefits & pensions', ITA: 'Intangible assets',
  // Entity risk assessment
  EST: 'Estimates', FX: 'Foreign currency', GCN: 'Going concern',
  GRP: 'Group & consolidation', FRP: 'Financial reporting',
  RPR: 'Related parties', LIT: 'Litigations & claims',
}

type RiskCategory = 'account' | 'entity'

const ENTITY_AREAS = new Set(['EST', 'FX', 'GCN', 'GRP', 'FRP', 'RPR', 'LIT'])

function getAreaCategory(areaCode: string): RiskCategory {
  return ENTITY_AREAS.has(areaCode) ? 'entity' : 'account'
}

interface Props { engagementId: number }

type ViewMode = 'register' | 'excluded'

export function RisksTab({ engagementId }: Props) {
  const [libraryRisks, setLibraryRisks] = useState<LibraryRisk[]>([])
  const [overrides, setOverrides] = useState<EngagementRiskOverride[]>([])
  const [exclusions, setExclusions] = useState<EngagementExclusion[]>([])
  const [customRisks, setCustomRisks] = useState<EngagementCustomRisk[]>([])
  const [loading, setLoading] = useState(true)
  const [viewMode, setViewMode] = useState<ViewMode>('register')

  // Assertion state
  const [riskAssertions, setRiskAssertions] = useState<RiskAssertion[]>([])
  const [engAssertionOverrides, setEngAssertionOverrides] = useState<EngagementRiskAssertion[]>([])
  const [assertionPanel, setAssertionPanel] = useState<string | null>(null) // risk_id of open panel

  // Inline override state: tracks pending rationale for a risk whose classification was just changed inline
  const [inlineOverride, setInlineOverride] = useState<{ riskId: string; classification: RiskClassification; significant: boolean; rationale: string } | null>(null)

  // Override modal state (kept for bulk/explicit overrides)
  const [overrideModal, setOverrideModal] = useState<{ risk: MergedRisk } | null>(null)
  const [overrideForm, setOverrideForm] = useState({ classification: 'Higher' as RiskClassification, significant: false, rationale: '' })

  // Exclude modal state
  const [excludeModal, setExcludeModal] = useState<{ risk: MergedRisk } | null>(null)
  const [excludeRationale, setExcludeRationale] = useState('')

  // Custom risk form
  const [showCustomForm, setShowCustomForm] = useState(false)
  const [customForm, setCustomForm] = useState({
    area_code: 'REV',
    title: '',
    assertions: '',
    body: '',
    fraud_flag: false,
    risk_classification: 'Higher' as RiskClassification,
    significant: false,
    rationale: '',
  })

  // Expanded risk detail
  const [expandedRisk, setExpandedRisk] = useState<string | null>(null)

  // Risk documents state
  const [riskDocuments, setRiskDocuments] = useState<RiskDocument[]>([])
  const [docCounts, setDocCounts] = useState<RiskDocCount[]>([])
  const [docsPanel, setDocsPanel] = useState<string | null>(null) // area_code of open panel
  const [showDocForm, setShowDocForm] = useState(false)
  const [editingDoc, setEditingDoc] = useState<RiskDocument | null>(null)
  const [docForm, setDocForm] = useState({
    document_type: 'Risk assessment memo' as string,
    title: '',
    description: '',
    content: '',
    isa_reference: '',
    risk_id: '' as string, // '' = area-level
  })

  const fetchLibrary = useCallback(async () => {
    const { data } = await supabase
      .from('library_risks')
      .select('*')
      .order('area_code')
      .order('sort')
    setLibraryRisks((data as LibraryRisk[]) ?? [])
  }, [])

  const fetchOverrides = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_risk_overrides')
      .select('*')
      .eq('engagement_id', engagementId)
    setOverrides((data as EngagementRiskOverride[]) ?? [])
  }, [engagementId])

  const fetchExclusions = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_exclusions')
      .select('*')
      .eq('engagement_id', engagementId)
      .eq('item_type', 'risk')
    setExclusions((data as EngagementExclusion[]) ?? [])
  }, [engagementId])

  const fetchCustomRisks = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_custom_risks')
      .select('*')
      .eq('engagement_id', engagementId)
    setCustomRisks((data as EngagementCustomRisk[]) ?? [])
  }, [engagementId])

  const fetchRiskDocuments = useCallback(async () => {
    const { data } = await (supabase.from as any)('risk_documents')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('created_at', { ascending: false })
    setRiskDocuments((data as RiskDocument[]) ?? [])
  }, [engagementId])

  const fetchDocCounts = useCallback(async () => {
    const { data } = await (supabase.from as any)('v_risk_document_counts')
      .select('*')
      .eq('engagement_id', engagementId)
    setDocCounts((data as RiskDocCount[]) ?? [])
  }, [engagementId])

  const fetchRiskAssertions = useCallback(async () => {
    const { data } = await (supabase.from as any)('risk_assertions')
      .select('*')
    setRiskAssertions((data as RiskAssertion[]) ?? [])
  }, [])

  const fetchEngAssertionOverrides = useCallback(async () => {
    const { data } = await (supabase.from as any)('engagement_risk_assertions')
      .select('*')
      .eq('engagement_id', engagementId)
    setEngAssertionOverrides((data as EngagementRiskAssertion[]) ?? [])
  }, [engagementId])

  const fetchAll = useCallback(async () => {
    await Promise.all([fetchLibrary(), fetchOverrides(), fetchExclusions(), fetchCustomRisks(), fetchDocCounts(), fetchRiskAssertions(), fetchEngAssertionOverrides()])
    setLoading(false)
  }, [fetchLibrary, fetchOverrides, fetchExclusions, fetchCustomRisks, fetchDocCounts, fetchRiskAssertions, fetchEngAssertionOverrides])

  useEffect(() => { fetchAll() }, [fetchAll])

  // Realtime on the engagement-level tables
  useRealtimeSubscription('engagement_risk_overrides', fetchOverrides, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('engagement_exclusions', fetchExclusions, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('engagement_custom_risks', fetchCustomRisks, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('risk_documents', () => { fetchRiskDocuments(); fetchDocCounts() }, `engagement_id=eq.${engagementId}`)
  useRealtimeSubscription('engagement_risk_assertions', fetchEngAssertionOverrides, `engagement_id=eq.${engagementId}`)

  // Doc count per area
  const docCountMap = new Map(docCounts.map(dc => [dc.area_code, dc]))

  // ---- Assertion helpers ----
  // Build a map: risk_id → Set of assertion codes (library defaults)
  const riskAssertionMap = new Map<string, Set<string>>()
  for (const ra of riskAssertions) {
    if (!riskAssertionMap.has(ra.risk_id)) riskAssertionMap.set(ra.risk_id, new Set())
    riskAssertionMap.get(ra.risk_id)!.add(ra.assertion_code)
  }

  // Compute effective assertions per risk: library defaults ± engagement overrides
  function getEffectiveAssertions(riskId: string): string[] {
    const base = new Set(riskAssertionMap.get(riskId) ?? [])
    for (const ov of engAssertionOverrides) {
      if (ov.risk_id !== riskId) continue
      if (ov.action === 'add') base.add(ov.assertion_code)
      if (ov.action === 'remove') base.delete(ov.assertion_code)
    }
    return Array.from(base)
  }

  // ---- Merge logic ----
  const overrideMap = new Map(overrides.map(o => [o.risk_id, o]))
  const exclusionSet = new Set(exclusions.map(e => e.item_id))
  const exclusionMap = new Map(exclusions.map(e => [e.item_id, e.rationale]))

  const mergedRisks: MergedRisk[] = [
    ...libraryRisks.map((r): MergedRisk => {
      const ov = overrideMap.get(r.id)
      return {
        risk_id: r.id,
        area_code: r.area_code,
        title: r.title,
        assertions: r.assertions,
        assertion_codes: getEffectiveAssertions(r.id),
        body: r.body,
        fraud_flag: r.fraud_flag,
        inherent_risk_factors: r.inherent_risk_factors,
        effective_classification: ov?.override_classification ?? r.risk_classification,
        effective_significant: ov?.override_significant ?? r.significant,
        source: 'library',
        override_rationale: ov?.rationale ?? null,
        excluded: exclusionSet.has(r.id),
        exclusion_rationale: exclusionMap.get(r.id) ?? null,
      }
    }),
    ...customRisks.map((cr): MergedRisk => ({
      risk_id: cr.custom_risk_id,
      area_code: cr.area_code ?? 'GCN',
      title: cr.title,
      assertions: cr.assertions ?? '',
      assertion_codes: getEffectiveAssertions(cr.custom_risk_id),
      body: cr.body,
      fraud_flag: cr.fraud_flag,
      inherent_risk_factors: cr.inherent_risk_factors,
      effective_classification: cr.risk_classification,
      effective_significant: cr.significant,
      source: 'custom',
      override_rationale: null,
      excluded: false,
      exclusion_rationale: null,
    })),
  ]

  const activeRisks = mergedRisks.filter(r => !r.excluded)
  const excludedRisks = mergedRisks.filter(r => r.excluded)
  const displayRisks = viewMode === 'register' ? activeRisks : excludedRisks

  // Group by area
  const grouped = displayRisks.reduce<Record<string, MergedRisk[]>>((acc, r) => {
    ;(acc[r.area_code] ??= []).push(r)
    return acc
  }, {})

  // Split into account vs entity risk assessments
  const accountAreas = Object.entries(grouped)
    .filter(([area]) => getAreaCategory(area) === 'account')
    .sort(([a], [b]) => a.localeCompare(b))
  const entityAreas = Object.entries(grouped)
    .filter(([area]) => getAreaCategory(area) === 'entity')
    .sort(([a], [b]) => a.localeCompare(b))

  const accountRiskCount = accountAreas.reduce((s, [, risks]) => s + risks.length, 0)
  const entityRiskCount = entityAreas.reduce((s, [, risks]) => s + risks.length, 0)

  // ---- Actions ----
  async function submitOverride() {
    if (!overrideModal || !overrideForm.rationale.trim()) return
    const risk = overrideModal.risk
    // Find the library default
    const lib = libraryRisks.find(r => r.id === risk.risk_id)
    if (!lib) return

    const { error } = await supabase.from('engagement_risk_overrides').upsert({
      engagement_id: engagementId,
      risk_id: risk.risk_id,
      original_classification: lib.risk_classification,
      original_significant: lib.significant,
      override_classification: overrideForm.classification,
      override_significant: overrideForm.significant,
      rationale: overrideForm.rationale,
      overridden_by: 'practitioner',
    }, { onConflict: 'engagement_id,risk_id' })

    if (error) alert(error.message)
    else setOverrideModal(null)
  }

  async function saveInlineOverride() {
    if (!inlineOverride || !inlineOverride.rationale.trim()) return
    const lib = libraryRisks.find(r => r.id === inlineOverride.riskId)
    if (!lib) return

    const { error } = await supabase.from('engagement_risk_overrides').upsert({
      engagement_id: engagementId,
      risk_id: inlineOverride.riskId,
      original_classification: lib.risk_classification,
      original_significant: lib.significant,
      override_classification: inlineOverride.classification,
      override_significant: inlineOverride.significant,
      rationale: inlineOverride.rationale,
      overridden_by: 'practitioner',
    }, { onConflict: 'engagement_id,risk_id' })

    if (error) alert(error.message)
    else setInlineOverride(null)
  }

  function handleInlineClassificationChange(risk: MergedRisk, newClassification: RiskClassification) {
    const lib = libraryRisks.find(r => r.id === risk.risk_id)
    if (!lib) return
    // If changing back to library default, remove the override
    if (newClassification === lib.risk_classification && !risk.override_rationale) {
      return // already at default, nothing to do
    }
    if (newClassification === lib.risk_classification && risk.override_rationale) {
      // Reverting to default — remove override
      removeOverride(risk.risk_id)
      return
    }
    // Otherwise, open inline rationale box
    setInlineOverride({
      riskId: risk.risk_id,
      classification: newClassification,
      significant: risk.effective_significant,
      rationale: risk.override_rationale ?? '',
    })
  }

  async function removeOverride(riskId: string) {
    await supabase
      .from('engagement_risk_overrides')
      .delete()
      .eq('engagement_id', engagementId)
      .eq('risk_id', riskId)
  }

  async function submitExclusion() {
    if (!excludeModal || !excludeRationale.trim()) return
    const { error } = await supabase.from('engagement_exclusions').insert({
      engagement_id: engagementId,
      item_type: 'risk',
      item_id: excludeModal.risk.risk_id,
      rationale: excludeRationale,
      excluded_by: 'practitioner',
    })
    if (error) alert(error.message)
    else { setExcludeModal(null); setExcludeRationale('') }
  }

  async function reinstateRisk(riskId: string) {
    await supabase
      .from('engagement_exclusions')
      .delete()
      .eq('engagement_id', engagementId)
      .eq('item_type', 'risk')
      .eq('item_id', riskId)
  }

  async function addCustomRisk() {
    if (!customForm.title.trim() || !customForm.body.trim() || !customForm.rationale.trim()) return
    // Auto-generate ID: ENG.R{next number}
    const existingIds = customRisks.map(cr => cr.custom_risk_id)
    let nextNum = 1
    while (existingIds.includes(`ENG.R${nextNum}`)) nextNum++

    const { error } = await supabase.from('engagement_custom_risks').insert({
      engagement_id: engagementId,
      custom_risk_id: `ENG.R${nextNum}`,
      area_code: customForm.area_code,
      title: customForm.title,
      assertions: customForm.assertions || null,
      inherent_risk_factors: null,
      risk_classification: customForm.risk_classification,
      significant: customForm.significant,
      fraud_flag: customForm.fraud_flag,
      body: customForm.body,
      rationale: customForm.rationale,
      created_by: 'practitioner',
    })
    if (error) alert(error.message)
    else {
      setCustomForm({ area_code: 'REV', title: '', assertions: '', body: '', fraud_flag: false, risk_classification: 'Higher', significant: false, rationale: '' })
      setShowCustomForm(false)
    }
  }

  async function deleteCustomRisk(customRiskId: string) {
    await supabase
      .from('engagement_custom_risks')
      .delete()
      .eq('engagement_id', engagementId)
      .eq('custom_risk_id', customRiskId)
  }

  // ---- Assertion toggle ----
  async function toggleAssertion(riskId: string, assertionCode: string, currentlyActive: boolean) {
    if (currentlyActive) {
      // Check if this is a library default or an engagement-added assertion
      const isLibraryDefault = riskAssertionMap.get(riskId)?.has(assertionCode)
      const existingOverride = engAssertionOverrides.find(
        o => o.risk_id === riskId && o.assertion_code === assertionCode
      )

      if (isLibraryDefault) {
        // Library default is active → insert a 'remove' override
        if (existingOverride?.action === 'add') {
          // Was added by engagement, just delete the override
          await (supabase.from as any)('engagement_risk_assertions')
            .delete()
            .eq('id', existingOverride.id)
        } else {
          await (supabase.from as any)('engagement_risk_assertions')
            .upsert({
              engagement_id: engagementId,
              risk_id: riskId,
              assertion_code: assertionCode,
              action: 'remove',
            }, { onConflict: 'engagement_id,risk_id,assertion_code' })
        }
      } else {
        // Engagement-added assertion → delete the 'add' override
        if (existingOverride) {
          await (supabase.from as any)('engagement_risk_assertions')
            .delete()
            .eq('id', existingOverride.id)
        }
      }
    } else {
      // Currently inactive → activate it
      const isLibraryDefault = riskAssertionMap.get(riskId)?.has(assertionCode)
      const existingOverride = engAssertionOverrides.find(
        o => o.risk_id === riskId && o.assertion_code === assertionCode
      )

      if (isLibraryDefault && existingOverride?.action === 'remove') {
        // Library default was removed → delete the 'remove' override to restore
        await (supabase.from as any)('engagement_risk_assertions')
          .delete()
          .eq('id', existingOverride.id)
      } else if (!isLibraryDefault) {
        // Not a library default → insert an 'add' override
        await (supabase.from as any)('engagement_risk_assertions')
          .upsert({
            engagement_id: engagementId,
            risk_id: riskId,
            assertion_code: assertionCode,
            action: 'add',
          }, { onConflict: 'engagement_id,risk_id,assertion_code' })
      }
    }
    fetchEngAssertionOverrides()
  }

  // ---- Risk document actions ----
  async function openDocsPanel(areaCode: string) {
    setDocsPanel(areaCode)
    setShowDocForm(false)
    setEditingDoc(null)
    // Fetch documents for this area
    const { data } = await (supabase.from as any)('risk_documents')
      .select('*')
      .eq('engagement_id', engagementId)
      .eq('area_code', areaCode)
      .order('created_at', { ascending: false })
    setRiskDocuments((data as RiskDocument[]) ?? [])
  }

  function resetDocForm() {
    setDocForm({ document_type: 'Risk assessment memo', title: '', description: '', content: '', isa_reference: '', risk_id: '' })
    setEditingDoc(null)
  }

  async function saveDocument() {
    if (!docsPanel || !docForm.title.trim()) return

    if (editingDoc) {
      // Update existing
      const { error } = await (supabase.from as any)('risk_documents').update({
        document_type: docForm.document_type,
        title: docForm.title,
        description: docForm.description || null,
        content: docForm.content || null,
        isa_reference: docForm.isa_reference || null,
        risk_id: docForm.risk_id || null,
        updated_at: new Date().toISOString(),
      }).eq('id', editingDoc.id)
      if (error) { alert(error.message); return }
    } else {
      // Insert new
      const { error } = await (supabase.from as any)('risk_documents').insert({
        engagement_id: engagementId,
        area_code: docsPanel,
        risk_id: docForm.risk_id || null,
        document_type: docForm.document_type,
        title: docForm.title,
        description: docForm.description || null,
        content: docForm.content || null,
        isa_reference: docForm.isa_reference || null,
        status: 'Draft',
      })
      if (error) { alert(error.message); return }
    }

    resetDocForm()
    setShowDocForm(false)
    openDocsPanel(docsPanel) // refresh
    fetchDocCounts()
  }

  async function updateDocStatus(docId: number, newStatus: string) {
    const updates: Record<string, unknown> = { status: newStatus, updated_at: new Date().toISOString() }
    if (newStatus === 'Prepared') updates.preparer_sign_off = new Date().toISOString()
    if (newStatus === 'Signed off') updates.reviewer_sign_off = new Date().toISOString()

    const { error } = await (supabase.from as any)('risk_documents').update(updates).eq('id', docId)
    if (error) alert(error.message)
    else if (docsPanel) { openDocsPanel(docsPanel); fetchDocCounts() }
  }

  async function deleteDocument(docId: number) {
    const { error } = await (supabase.from as any)('risk_documents').delete().eq('id', docId)
    if (error) alert(error.message)
    else if (docsPanel) { openDocsPanel(docsPanel); fetchDocCounts() }
  }

  function startEditDoc(doc: RiskDocument) {
    setEditingDoc(doc)
    setDocForm({
      document_type: doc.document_type,
      title: doc.title,
      description: doc.description ?? '',
      content: doc.content ?? '',
      isa_reference: doc.isa_reference ?? '',
      risk_id: doc.risk_id ?? '',
    })
    setShowDocForm(true)
  }

  // Get risks for the area currently open in the docs panel
  const panelAreaRisks = docsPanel ? mergedRisks.filter(r => r.area_code === docsPanel && !r.excluded) : []

  // ---- Render helpers ----
  const classColor = (c: RiskClassification, sig: boolean) =>
    sig ? 'var(--danger)' : c === 'Higher' ? '#e67e22' : c === 'NROMM' ? '#6b7280' : 'var(--accent)'

  const classLabel = (c: RiskClassification, sig: boolean) =>
    sig ? 'Significant' : c === 'NROMM' ? 'NROMM' : c

  // Assertion chip renderer — shows active assertions as colored chips
  function AssertionChips({ risk }: { risk: MergedRisk }) {
    const codes = risk.assertion_codes
    if (codes.length === 0 && !risk.assertions) return null
    // Fallback to free-text if no normalised assertions yet
    if (codes.length === 0) return <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginTop: 2 }}>{risk.assertions}</div>

    return (
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 3, marginTop: 3 }}>
        {ASSERTION_DEFS.filter(a => codes.includes(a.code)).map(a => (
          <span
            key={a.code}
            title={`${a.label} [${CATEGORY_LABELS[a.category]}]`}
            style={{
              fontSize: 10,
              fontWeight: 600,
              padding: '1px 5px',
              borderRadius: 3,
              background: `${CATEGORY_COLORS[a.category]}22`,
              color: CATEGORY_COLORS[a.category],
              border: `1px solid ${CATEGORY_COLORS[a.category]}44`,
              lineHeight: '16px',
            }}
          >
            {a.label}
          </span>
        ))}
      </div>
    )
  }

  // Assertion editor — full grid with toggle for each assertion, grouped by category
  function AssertionEditor({ risk }: { risk: MergedRisk }) {
    const codes = new Set(risk.assertion_codes)
    return (
      <div style={{ marginTop: 12 }}>
        <div style={{ fontSize: 12, fontWeight: 600, marginBottom: 6 }}>Assertions (ISA 315R)</div>
        {(['BS', 'IS', 'PD'] as const).map(cat => (
          <div key={cat} style={{ marginBottom: 8 }}>
            <div style={{ fontSize: 10, fontWeight: 700, color: CATEGORY_COLORS[cat], marginBottom: 3, textTransform: 'uppercase', letterSpacing: 1 }}>
              {CATEGORY_LABELS[cat]}
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4 }}>
              {ASSERTION_DEFS.filter(a => a.category === cat).map(a => {
                const active = codes.has(a.code)
                const isLibraryDefault = riskAssertionMap.get(risk.risk_id)?.has(a.code)
                const hasOverride = engAssertionOverrides.some(
                  o => o.risk_id === risk.risk_id && o.assertion_code === a.code
                )
                return (
                  <button
                    key={a.code}
                    onClick={(e) => { e.stopPropagation(); toggleAssertion(risk.risk_id, a.code, active) }}
                    title={`${a.label} [${CATEGORY_LABELS[cat]}]${hasOverride ? ' (overridden)' : ''}`}
                    style={{
                      fontSize: 11,
                      fontWeight: active ? 600 : 400,
                      padding: '2px 8px',
                      borderRadius: 4,
                      background: active ? `${CATEGORY_COLORS[cat]}22` : 'transparent',
                      color: active ? CATEGORY_COLORS[cat] : 'var(--fg-muted)',
                      border: `1px solid ${active ? CATEGORY_COLORS[cat] + '66' : 'var(--border)'}`,
                      cursor: 'pointer',
                      lineHeight: '18px',
                      opacity: active ? 1 : 0.6,
                      textDecoration: hasOverride ? 'underline' : 'none',
                    }}
                  >
                    {a.label}
                    {hasOverride && <span style={{ marginLeft: 3, fontSize: 9 }}>*</span>}
                  </button>
                )
              })}
            </div>
          </div>
        ))}
        <div style={{ fontSize: 10, color: 'var(--fg-muted)', marginTop: 4 }}>
          Click to toggle assertions. Underlined (*) = overridden from library default.
        </div>
      </div>
    )
  }

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading risk register...</p>

  return (
    <div>
      {/* Header */}
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8, flexWrap: 'wrap', gap: 8 }}>
        <h2>Risk Register</h2>
        <div style={{ display: 'flex', gap: 8 }}>
          <button
            className={`btn ${viewMode === 'register' ? 'btn-primary' : ''}`}
            onClick={() => setViewMode('register')}
            style={{ fontSize: 13 }}
          >
            Active ({activeRisks.length})
          </button>
          <button
            className={`btn ${viewMode === 'excluded' ? 'btn-primary' : ''}`}
            onClick={() => setViewMode('excluded')}
            style={{ fontSize: 13 }}
          >
            Excluded ({excludedRisks.length})
          </button>
          <button className="btn btn-primary" onClick={() => setShowCustomForm(true)}>+ Add custom risk</button>
        </div>
      </div>

      <p style={{ color: 'var(--fg-muted)', marginBottom: 24, fontSize: 14 }}>
        ISA 315R — Pre-populated from firm library. {activeRisks.length} active risk{activeRisks.length !== 1 ? 's' : ''} across {
          Object.keys(activeRisks.reduce<Record<string, boolean>>((a, r) => { a[r.area_code] = true; return a }, {})).length
        } area{Object.keys(grouped).length !== 1 ? 's' : ''}.
        {overrides.length > 0 && ` ${overrides.length} override${overrides.length !== 1 ? 's' : ''} applied.`}
        {customRisks.length > 0 && ` ${customRisks.length} custom risk${customRisks.length !== 1 ? 's' : ''} added.`}
      </p>

      {/* Summary cards */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(120px, 1fr))', gap: 12, marginBottom: 24 }}>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>{activeRisks.length}</div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Active risks</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--danger)' }}>
            {activeRisks.filter(r => r.effective_significant).length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Significant</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: '#e67e22' }}>
            {activeRisks.filter(r => r.fraud_flag).length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Fraud risks</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700 }}>
            {activeRisks.filter(r => r.effective_classification === 'Higher').length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Higher risk</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: 'var(--accent)' }}>
            {activeRisks.filter(r => r.effective_classification === 'Lower').length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>Lower risk</div>
        </div>
        <div className="card" style={{ padding: 16 }}>
          <div style={{ fontSize: 24, fontFamily: 'var(--font-heading)', fontWeight: 700, color: '#6b7280' }}>
            {activeRisks.filter(r => r.effective_classification === 'NROMM').length}
          </div>
          <div style={{ fontSize: 12, color: 'var(--fg-muted)' }}>NROMM</div>
        </div>
      </div>

      {/* Custom risk form */}
      {showCustomForm && (
        <div className="card" style={{ marginBottom: 24 }}>
          <h3 style={{ marginBottom: 12 }}>Add engagement-specific risk</h3>
          <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 12 }}>
            For risks specific to this entity that are not in the firm library — arising from industry, regulation, prior-year findings, or entity-specific circumstances.
          </p>
          <div style={{ display: 'grid', gap: 12 }}>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
              <div>
                <label>Area</label>
                <select value={customForm.area_code} onChange={e => setCustomForm(f => ({ ...f, area_code: e.target.value }))}>
                  {Object.entries(AREA_NAMES).map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label>Assertions</label>
                <input
                  type="text"
                  value={customForm.assertions}
                  onChange={e => setCustomForm(f => ({ ...f, assertions: e.target.value }))}
                  placeholder="e.g. Completeness [IS]; Accuracy [IS]"
                />
              </div>
            </div>
            <div>
              <label>Risk title</label>
              <input
                type="text"
                value={customForm.title}
                onChange={e => setCustomForm(f => ({ ...f, title: e.target.value }))}
                placeholder="Short title for the risk"
              />
            </div>
            <div>
              <label>Risk description</label>
              <textarea
                value={customForm.body}
                onChange={e => setCustomForm(f => ({ ...f, body: e.target.value }))}
                rows={3}
                placeholder="Describe the identified risk and its potential impact..."
              />
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12 }}>
              <div>
                <label>Classification</label>
                <select value={customForm.risk_classification} onChange={e => setCustomForm(f => ({ ...f, risk_classification: e.target.value as RiskClassification }))}>
                  <option value="Higher">Higher</option>
                  <option value="Lower">Lower</option>
                              <option value="NROMM">NROMM — No Risk of Material Misstatement</option>
                </select>
              </div>
              <div style={{ display: 'flex', alignItems: 'end', gap: 12 }}>
                <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                  <input type="checkbox" checked={customForm.significant} onChange={e => setCustomForm(f => ({ ...f, significant: e.target.checked }))} />
                  Significant risk
                </label>
              </div>
              <div style={{ display: 'flex', alignItems: 'end', gap: 12 }}>
                <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                  <input type="checkbox" checked={customForm.fraud_flag} onChange={e => setCustomForm(f => ({ ...f, fraud_flag: e.target.checked }))} />
                  Fraud risk (ISA 240)
                </label>
              </div>
            </div>
            <div>
              <label>Rationale (why this risk applies to this engagement)</label>
              <textarea
                value={customForm.rationale}
                onChange={e => setCustomForm(f => ({ ...f, rationale: e.target.value }))}
                rows={2}
                placeholder="Document why this risk is specific to this engagement..."
              />
            </div>
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn btn-primary" onClick={addCustomRisk}>Add risk</button>
              <button className="btn" onClick={() => setShowCustomForm(false)}>Cancel</button>
            </div>
          </div>
        </div>
      )}

      {/* Risk register by area */}
      {Object.keys(grouped).length === 0 ? (
        <div className="card" style={{ textAlign: 'center', padding: 48, color: 'var(--fg-muted)' }}>
          {viewMode === 'register'
            ? 'No active risks. The library may not be seeded yet — run migration 015 in Supabase.'
            : 'No excluded risks.'}
        </div>
      ) : (
        <>
        {/* ── Account Risk Assessment ── */}
        {accountAreas.length > 0 && (
          <div style={{ marginBottom: 24 }}>
            <h2 style={{ fontSize: 16, fontWeight: 700, marginBottom: 12, display: 'flex', alignItems: 'center', gap: 8 }}>
              Account Risk Assessment
              <span style={{ fontSize: 12, fontWeight: 400, color: 'var(--fg-muted)' }}>
                {accountRiskCount} risk{accountRiskCount !== 1 ? 's' : ''} across {accountAreas.length} area{accountAreas.length !== 1 ? 's' : ''}
              </span>
            </h2>
            {accountAreas.map(([area, areaRisks]) => {
              const dc = docCountMap.get(area)
              return (
            <div key={area} className="card" style={{ marginBottom: 16 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
                <h3 style={{ margin: 0 }}>{area} — {AREA_NAMES[area] ?? area}</h3>
                <button
                  className="btn"
                  style={{ fontSize: 11, padding: '3px 10px', display: 'flex', alignItems: 'center', gap: 4 }}
                  onClick={() => openDocsPanel(area)}
                  title="Risk documents"
                >
                  <span>Docs</span>
                  {dc && dc.total_documents > 0 && (
                    <span style={{
                      background: dc.signed_off_count === dc.total_documents ? 'var(--accent)' : dc.draft_count > 0 ? '#6b7280' : '#3b82f6',
                      color: '#fff', fontSize: 10, fontWeight: 700, borderRadius: 10, padding: '1px 6px', minWidth: 18, textAlign: 'center',
                    }}>
                      {dc.total_documents}
                    </span>
                  )}
                </button>
              </div>
            <div style={{ overflowX: 'auto' }}>
              <table style={{ fontSize: 13 }}>
                <thead>
                  <tr>
                    <th style={{ width: 72 }}>ID</th>
                    <th>Risk</th>
                    <th style={{ width: 90 }}>Classification</th>
                    <th style={{ width: 60 }}>Source</th>
                    <th style={{ width: 120 }}>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {areaRisks.map(r => (
                    <Fragment key={r.risk_id}>
                      <tr style={{ cursor: 'pointer' }} onClick={() => setExpandedRisk(expandedRisk === r.risk_id ? null : r.risk_id)}>
                        <td>
                          <span style={{ fontFamily: 'monospace', fontSize: 12 }}>{r.risk_id}</span>
                        </td>
                        <td>
                          <div style={{ fontWeight: 500 }}>
                            {r.title}
                            {r.fraud_flag && <span style={{ marginLeft: 6, fontSize: 10, color: 'var(--danger)', fontWeight: 700, background: 'rgba(239,68,68,.15)', padding: '1px 5px', borderRadius: 3 }}>FRAUD</span>}
                            {r.override_rationale && <span style={{ marginLeft: 6, fontSize: 10, color: '#3b82f6', fontWeight: 600 }}>OVERRIDDEN</span>}
                          </div>
                          <AssertionChips risk={r} />
                        </td>
                        <td onClick={e => e.stopPropagation()}>
                          {r.source === 'library' ? (
                            <select
                              value={inlineOverride?.riskId === r.risk_id ? inlineOverride.classification : r.effective_classification}
                              onChange={e => handleInlineClassificationChange(r, e.target.value as RiskClassification)}
                              style={{
                                fontSize: 12,
                                padding: '2px 4px',
                                color: classColor(
                                  inlineOverride?.riskId === r.risk_id ? inlineOverride.classification : r.effective_classification,
                                  r.effective_significant
                                ),
                                fontWeight: 600,
                                background: 'transparent',
                                border: '1px solid var(--border)',
                                borderRadius: 4,
                                cursor: 'pointer',
                              }}
                            >
                              <option value="Higher">Higher</option>
                              <option value="Lower">Lower</option>
                              <option value="NROMM">NROMM — No Risk of Material Misstatement</option>
                            </select>
                          ) : (
                            <span style={{ color: classColor(r.effective_classification, r.effective_significant), fontWeight: 600 }}>
                              {classLabel(r.effective_classification, r.effective_significant)}
                            </span>
                          )}
                        </td>
                        <td>
                          <span className="badge" style={{ fontSize: 10 }}>
                            {r.source === 'library' ? 'Library' : 'Custom'}
                          </span>
                        </td>
                        <td>
                          {viewMode === 'register' ? (
                            <div style={{ display: 'flex', gap: 4 }} onClick={e => e.stopPropagation()}>
                              {r.source === 'library' && (
                                <>
                                  <button
                                    className="btn"
                                    style={{ fontSize: 11, padding: '2px 8px' }}
                                    onClick={() => {
                                      setOverrideModal({ risk: r })
                                      setOverrideForm({ classification: r.effective_classification, significant: r.effective_significant, rationale: r.override_rationale ?? '' })
                                    }}
                                    title="Override classification"
                                  >
                                    Override
                                  </button>
                                  <button
                                    className="btn"
                                    style={{ fontSize: 11, padding: '2px 8px', color: 'var(--danger)' }}
                                    onClick={() => { setExcludeModal({ risk: r }); setExcludeRationale('') }}
                                    title="Exclude — not applicable to this engagement"
                                  >
                                    Exclude
                                  </button>
                                </>
                              )}
                              {r.source === 'custom' && (
                                <button
                                  className="btn"
                                  style={{ fontSize: 11, padding: '2px 8px', color: 'var(--danger)' }}
                                  onClick={() => deleteCustomRisk(r.risk_id)}
                                >
                                  Remove
                                </button>
                              )}
                            </div>
                          ) : (
                            <div onClick={e => e.stopPropagation()}>
                              <button
                                className="btn"
                                style={{ fontSize: 11, padding: '2px 8px', color: 'var(--accent)' }}
                                onClick={() => reinstateRisk(r.risk_id)}
                              >
                                Reinstate
                              </button>
                            </div>
                          )}
                        </td>
                      </tr>
                      {/* Inline override rationale box — appears when classification changed */}
                      {inlineOverride?.riskId === r.risk_id && (
                        <tr key={`${r.risk_id}-override`}>
                          <td colSpan={5} style={{ background: 'rgba(59,130,246,.08)', padding: 12, borderLeft: '3px solid #3b82f6' }}>
                            <div style={{ fontSize: 13 }}>
                              <div style={{ marginBottom: 8, fontWeight: 600, color: '#3b82f6' }}>
                                Classification changed to {inlineOverride.classification} — rationale required (ISA 315R.A150)
                              </div>
                              <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 8 }}>
                                <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', fontSize: 13 }}>
                                  <input
                                    type="checkbox"
                                    checked={inlineOverride.significant}
                                    onChange={e => setInlineOverride(prev => prev ? { ...prev, significant: e.target.checked } : null)}
                                  />
                                  Significant risk
                                </label>
                              </div>
                              <textarea
                                value={inlineOverride.rationale}
                                onChange={e => setInlineOverride(prev => prev ? { ...prev, rationale: e.target.value } : null)}
                                rows={2}
                                placeholder="Document the engagement-specific factors justifying this classification change..."
                                style={{ width: '100%', marginBottom: 8 }}
                              />
                              <div style={{ display: 'flex', gap: 8 }}>
                                <button className="btn btn-primary" style={{ fontSize: 12 }} onClick={saveInlineOverride} disabled={!inlineOverride.rationale.trim()}>
                                  Save override
                                </button>
                                <button className="btn" style={{ fontSize: 12 }} onClick={() => setInlineOverride(null)}>
                                  Cancel
                                </button>
                              </div>
                            </div>
                          </td>
                        </tr>
                      )}
                      {expandedRisk === r.risk_id && (
                        <tr key={`${r.risk_id}-detail`}>
                          <td colSpan={5} style={{ background: 'rgba(255,255,255,.03)', padding: 16 }}>
                            <div style={{ fontSize: 13, lineHeight: 1.6 }}>
                              {r.body && <p style={{ marginBottom: 8 }}>{r.body}</p>}
                              {r.inherent_risk_factors && (
                                <p style={{ marginBottom: 8 }}>
                                  <strong>Inherent risk factors:</strong> {r.inherent_risk_factors}
                                </p>
                              )}
                              {r.override_rationale && (
                                <p style={{ marginBottom: 8, color: '#3b82f6' }}>
                                  <strong>Override rationale:</strong> {r.override_rationale}
                                  <button
                                    className="btn"
                                    style={{ fontSize: 11, padding: '1px 6px', marginLeft: 8 }}
                                    onClick={() => removeOverride(r.risk_id)}
                                  >
                                    Revert to library default
                                  </button>
                                </p>
                              )}
                              {r.excluded && r.exclusion_rationale && (
                                <p style={{ color: 'var(--fg-muted)' }}>
                                  <strong>Exclusion rationale:</strong> {r.exclusion_rationale}
                                </p>
                              )}
                              {!r.excluded && <AssertionEditor risk={r} />}
                            </div>
                          </td>
                        </tr>
                      )}
                    </Fragment>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
            )})}
          </div>
        )}

        {/* ── Entity Risk Assessment ── */}
        {entityAreas.length > 0 && (
          <div style={{ marginBottom: 24 }}>
            <h2 style={{ fontSize: 16, fontWeight: 700, marginBottom: 12, display: 'flex', alignItems: 'center', gap: 8 }}>
              Entity Risk Assessment
              <span style={{ fontSize: 12, fontWeight: 400, color: 'var(--fg-muted)' }}>
                {entityRiskCount} risk{entityRiskCount !== 1 ? 's' : ''} across {entityAreas.length} area{entityAreas.length !== 1 ? 's' : ''}
              </span>
            </h2>
            {entityAreas.map(([area, areaRisks]) => {
              const dc = docCountMap.get(area)
              return (
            <div key={area} className="card" style={{ marginBottom: 16 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 12 }}>
                <h3 style={{ margin: 0 }}>{area} — {AREA_NAMES[area] ?? area}</h3>
                <button
                  className="btn"
                  style={{ fontSize: 11, padding: '3px 10px', display: 'flex', alignItems: 'center', gap: 4 }}
                  onClick={() => openDocsPanel(area)}
                  title="Risk documents"
                >
                  <span>Docs</span>
                  {dc && dc.total_documents > 0 && (
                    <span style={{
                      background: dc.signed_off_count === dc.total_documents ? 'var(--accent)' : dc.draft_count > 0 ? '#6b7280' : '#3b82f6',
                      color: '#fff', fontSize: 10, fontWeight: 700, borderRadius: 10, padding: '1px 6px', minWidth: 18, textAlign: 'center',
                    }}>
                      {dc.total_documents}
                    </span>
                  )}
                </button>
              </div>
              <div style={{ overflowX: 'auto' }}>
                <table style={{ fontSize: 13 }}>
                  <thead>
                    <tr>
                      <th style={{ width: 72 }}>ID</th>
                      <th>Risk</th>
                      <th style={{ width: 90 }}>Classification</th>
                      <th style={{ width: 60 }}>Source</th>
                      <th style={{ width: 120 }}>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {areaRisks.map(r => (
                      <Fragment key={r.risk_id}>
                        <tr style={{ cursor: 'pointer' }} onClick={() => setExpandedRisk(expandedRisk === r.risk_id ? null : r.risk_id)}>
                          <td>
                            <span style={{ fontFamily: 'monospace', fontSize: 12 }}>{r.risk_id}</span>
                          </td>
                          <td>
                            <div style={{ fontWeight: 500 }}>
                              {r.title}
                              {r.fraud_flag && <span style={{ marginLeft: 6, fontSize: 10, color: 'var(--danger)', fontWeight: 700, background: 'rgba(239,68,68,.15)', padding: '1px 5px', borderRadius: 3 }}>FRAUD</span>}
                              {r.override_rationale && <span style={{ marginLeft: 6, fontSize: 10, color: '#3b82f6', fontWeight: 600 }}>OVERRIDDEN</span>}
                            </div>
                            <AssertionChips risk={r} />
                          </td>
                          <td onClick={e => e.stopPropagation()}>
                            {r.source === 'library' ? (
                              <select
                                value={inlineOverride?.riskId === r.risk_id ? inlineOverride.classification : r.effective_classification}
                                onChange={e => handleInlineClassificationChange(r, e.target.value as RiskClassification)}
                                style={{
                                  fontSize: 12,
                                  padding: '2px 4px',
                                  color: classColor(
                                    inlineOverride?.riskId === r.risk_id ? inlineOverride.classification : r.effective_classification,
                                    r.effective_significant
                                  ),
                                  fontWeight: 600,
                                  background: 'transparent',
                                  border: '1px solid var(--border)',
                                  borderRadius: 4,
                                  cursor: 'pointer',
                                }}
                              >
                                <option value="Higher">Higher</option>
                                <option value="Lower">Lower</option>
                                <option value="NROMM">NROMM — No Risk of Material Misstatement</option>
                              </select>
                            ) : (
                              <span style={{ color: classColor(r.effective_classification, r.effective_significant), fontWeight: 600 }}>
                                {classLabel(r.effective_classification, r.effective_significant)}
                              </span>
                            )}
                          </td>
                          <td>
                            <span className="badge" style={{ fontSize: 10 }}>
                              {r.source === 'library' ? 'Library' : 'Custom'}
                            </span>
                          </td>
                          <td>
                            {viewMode === 'register' ? (
                              <div style={{ display: 'flex', gap: 4 }} onClick={e => e.stopPropagation()}>
                                {r.source === 'library' && (
                                  <>
                                    <button
                                      className="btn"
                                      style={{ fontSize: 11, padding: '2px 8px' }}
                                      onClick={() => {
                                        setOverrideModal({ risk: r })
                                        setOverrideForm({ classification: r.effective_classification, significant: r.effective_significant, rationale: r.override_rationale ?? '' })
                                      }}
                                      title="Override classification"
                                    >
                                      Override
                                    </button>
                                    <button
                                      className="btn"
                                      style={{ fontSize: 11, padding: '2px 8px', color: 'var(--danger)' }}
                                      onClick={() => { setExcludeModal({ risk: r }); setExcludeRationale('') }}
                                      title="Exclude — not applicable to this engagement"
                                    >
                                      Exclude
                                    </button>
                                  </>
                                )}
                                {r.source === 'custom' && (
                                  <button
                                    className="btn"
                                    style={{ fontSize: 11, padding: '2px 8px', color: 'var(--danger)' }}
                                    onClick={() => deleteCustomRisk(r.risk_id)}
                                  >
                                    Remove
                                  </button>
                                )}
                              </div>
                            ) : (
                              <div onClick={e => e.stopPropagation()}>
                                <button
                                  className="btn"
                                  style={{ fontSize: 11, padding: '2px 8px', color: 'var(--accent)' }}
                                  onClick={() => reinstateRisk(r.risk_id)}
                                >
                                  Reinstate
                                </button>
                              </div>
                            )}
                          </td>
                        </tr>
                        {/* Inline override rationale box */}
                        {inlineOverride?.riskId === r.risk_id && (
                          <tr key={`${r.risk_id}-override`}>
                            <td colSpan={5} style={{ background: 'rgba(59,130,246,.08)', padding: 12, borderLeft: '3px solid #3b82f6' }}>
                              <div style={{ fontSize: 13 }}>
                                <div style={{ marginBottom: 8, fontWeight: 600, color: '#3b82f6' }}>
                                  Classification changed to {inlineOverride.classification} — rationale required (ISA 315R.A150)
                                </div>
                                <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 8 }}>
                                  <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', fontSize: 13 }}>
                                    <input
                                      type="checkbox"
                                      checked={inlineOverride.significant}
                                      onChange={e => setInlineOverride(prev => prev ? { ...prev, significant: e.target.checked } : null)}
                                    />
                                    Significant risk
                                  </label>
                                </div>
                                <textarea
                                  value={inlineOverride.rationale}
                                  onChange={e => setInlineOverride(prev => prev ? { ...prev, rationale: e.target.value } : null)}
                                  rows={2}
                                  placeholder="Document the engagement-specific factors justifying this classification change..."
                                  style={{ width: '100%', marginBottom: 8 }}
                                />
                                <div style={{ display: 'flex', gap: 8 }}>
                                  <button className="btn btn-primary" style={{ fontSize: 12 }} onClick={saveInlineOverride} disabled={!inlineOverride.rationale.trim()}>
                                    Save override
                                  </button>
                                  <button className="btn" style={{ fontSize: 12 }} onClick={() => setInlineOverride(null)}>
                                    Cancel
                                  </button>
                                </div>
                              </div>
                            </td>
                          </tr>
                        )}
                        {expandedRisk === r.risk_id && (
                          <tr key={`${r.risk_id}-detail`}>
                            <td colSpan={5} style={{ background: 'rgba(255,255,255,.03)', padding: 16 }}>
                              <div style={{ fontSize: 13, lineHeight: 1.6 }}>
                                {r.body && <p style={{ marginBottom: 8 }}>{r.body}</p>}
                                {r.inherent_risk_factors && (
                                  <p style={{ marginBottom: 8 }}>
                                    <strong>Inherent risk factors:</strong> {r.inherent_risk_factors}
                                  </p>
                                )}
                                {r.override_rationale && (
                                  <p style={{ marginBottom: 8, color: '#3b82f6' }}>
                                    <strong>Override rationale:</strong> {r.override_rationale}
                                    <button
                                      className="btn"
                                      style={{ fontSize: 11, padding: '1px 6px', marginLeft: 8 }}
                                      onClick={() => removeOverride(r.risk_id)}
                                    >
                                      Revert to library default
                                    </button>
                                  </p>
                                )}
                                {r.excluded && r.exclusion_rationale && (
                                  <p style={{ color: 'var(--fg-muted)' }}>
                                    <strong>Exclusion rationale:</strong> {r.exclusion_rationale}
                                  </p>
                                )}
                                {!r.excluded && <AssertionEditor risk={r} />}
                              </div>
                            </td>
                          </tr>
                        )}
                      </Fragment>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
            )})}
          </div>
        )}
        </>
      )}

      {/* ── Risk Documents Panel (slide-over) ── */}
      {docsPanel && (
        <div style={{ position: 'fixed', inset: 0, background: 'rgba(0,0,0,.5)', zIndex: 1000, display: 'flex', justifyContent: 'flex-end' }}
          onClick={() => { setDocsPanel(null); setShowDocForm(false); resetDocForm() }}
        >
          <div
            style={{
              width: '100%', maxWidth: 560, background: 'var(--bg-card, #1e293b)', height: '100%',
              overflowY: 'auto', padding: 24, boxShadow: '-4px 0 24px rgba(0,0,0,.3)',
            }}
            onClick={e => e.stopPropagation()}
          >
            {/* Panel header */}
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16 }}>
              <div>
                <h3 style={{ margin: 0 }}>{docsPanel} — {AREA_NAMES[docsPanel] ?? docsPanel}</h3>
                <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginTop: 2 }}>Risk documents &amp; memos</div>
              </div>
              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn btn-primary" style={{ fontSize: 12 }} onClick={() => { resetDocForm(); setShowDocForm(true) }}>
                  + New document
                </button>
                <button className="btn" style={{ fontSize: 12, padding: '4px 10px' }} onClick={() => { setDocsPanel(null); setShowDocForm(false); resetDocForm() }}>
                  ✕
                </button>
              </div>
            </div>

            {/* New / edit document form */}
            {showDocForm && (
              <div style={{ background: 'rgba(0,168,98,.06)', border: '1px solid rgba(0,168,98,.2)', borderRadius: 8, padding: 16, marginBottom: 16 }}>
                <h4 style={{ margin: '0 0 12px', fontSize: 14 }}>{editingDoc ? 'Edit document' : 'New risk document'}</h4>
                <div style={{ display: 'grid', gap: 10 }}>
                  <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
                    <div>
                      <label style={{ fontSize: 12 }}>Document type</label>
                      <select value={docForm.document_type} onChange={e => setDocForm(f => ({ ...f, document_type: e.target.value }))} style={{ fontSize: 13 }}>
                        {DOC_TYPES.map(t => <option key={t} value={t}>{t}</option>)}
                      </select>
                    </div>
                    <div>
                      <label style={{ fontSize: 12 }}>Linked risk (optional)</label>
                      <select value={docForm.risk_id} onChange={e => setDocForm(f => ({ ...f, risk_id: e.target.value }))} style={{ fontSize: 13 }}>
                        <option value="">Area-level document</option>
                        {panelAreaRisks.map(r => <option key={r.risk_id} value={r.risk_id}>{r.risk_id} — {r.title}</option>)}
                      </select>
                    </div>
                  </div>
                  <div>
                    <label style={{ fontSize: 12 }}>Title</label>
                    <input
                      type="text"
                      value={docForm.title}
                      onChange={e => setDocForm(f => ({ ...f, title: e.target.value }))}
                      placeholder="e.g. Revenue fraud risk rebuttal memo"
                      style={{ fontSize: 13 }}
                    />
                  </div>
                  <div>
                    <label style={{ fontSize: 12 }}>Description (optional)</label>
                    <input
                      type="text"
                      value={docForm.description}
                      onChange={e => setDocForm(f => ({ ...f, description: e.target.value }))}
                      placeholder="Brief description of the document"
                      style={{ fontSize: 13 }}
                    />
                  </div>
                  <div>
                    <label style={{ fontSize: 12 }}>Content / memo text</label>
                    <textarea
                      value={docForm.content}
                      onChange={e => setDocForm(f => ({ ...f, content: e.target.value }))}
                      rows={5}
                      placeholder="Write the memo content here..."
                      style={{ fontSize: 13 }}
                    />
                  </div>
                  <div>
                    <label style={{ fontSize: 12 }}>ISA reference (optional)</label>
                    <input
                      type="text"
                      value={docForm.isa_reference}
                      onChange={e => setDocForm(f => ({ ...f, isa_reference: e.target.value }))}
                      placeholder="e.g. ISA 240.26, ISA 540.13"
                      style={{ fontSize: 13 }}
                    />
                  </div>
                  <div style={{ display: 'flex', gap: 8 }}>
                    <button className="btn btn-primary" style={{ fontSize: 12 }} onClick={saveDocument} disabled={!docForm.title.trim()}>
                      {editingDoc ? 'Update' : 'Save document'}
                    </button>
                    <button className="btn" style={{ fontSize: 12 }} onClick={() => { setShowDocForm(false); resetDocForm() }}>Cancel</button>
                  </div>
                </div>
              </div>
            )}

            {/* Document list */}
            {riskDocuments.length === 0 ? (
              <div style={{ textAlign: 'center', padding: 32, color: 'var(--fg-muted)', fontSize: 13 }}>
                No documents yet for this area.
                <br />Click "+ New document" to add a risk memo, rebuttal, or supporting document.
              </div>
            ) : (
              <div style={{ display: 'grid', gap: 12 }}>
                {riskDocuments.map(doc => (
                  <div key={doc.id} style={{ background: 'rgba(255,255,255,.04)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
                    {/* Doc header */}
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', marginBottom: 6 }}>
                      <div style={{ flex: 1 }}>
                        <div style={{ fontWeight: 600, fontSize: 14 }}>{doc.title}</div>
                        <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginTop: 2, display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                          <span>{doc.document_type}</span>
                          {doc.risk_id && <span>· {doc.risk_id}</span>}
                          {doc.isa_reference && <span>· {doc.isa_reference}</span>}
                        </div>
                      </div>
                      <span style={{
                        fontSize: 10, fontWeight: 700, padding: '2px 8px', borderRadius: 4,
                        background: `${DOC_STATUS_COLORS[doc.status]}22`,
                        color: DOC_STATUS_COLORS[doc.status],
                        whiteSpace: 'nowrap',
                      }}>
                        {doc.status}
                      </span>
                    </div>
                    {/* Description */}
                    {doc.description && (
                      <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 6 }}>{doc.description}</div>
                    )}
                    {/* Content preview */}
                    {doc.content && (
                      <div style={{ fontSize: 12, lineHeight: 1.5, marginBottom: 8, padding: 10, background: 'rgba(255,255,255,.03)', borderRadius: 6, maxHeight: 120, overflow: 'hidden' }}>
                        {doc.content.length > 300 ? doc.content.slice(0, 300) + '…' : doc.content}
                      </div>
                    )}
                    {/* File attachment indicator */}
                    {doc.file_name && (
                      <div style={{ fontSize: 12, color: '#3b82f6', marginBottom: 6 }}>
                        📎 {doc.file_name} ({doc.file_size ? `${(doc.file_size / 1024).toFixed(0)} KB` : ''})
                      </div>
                    )}
                    {/* Footer: date + actions */}
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginTop: 8 }}>
                      <div style={{ fontSize: 11, color: 'var(--fg-muted)' }}>
                        {new Date(doc.created_at).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })}
                        {doc.updated_at !== doc.created_at && ' (edited)'}
                      </div>
                      <div style={{ display: 'flex', gap: 4 }}>
                        {/* Status workflow buttons */}
                        {doc.status === 'Draft' && (
                          <button className="btn" style={{ fontSize: 10, padding: '2px 8px' }} onClick={() => updateDocStatus(doc.id, 'Prepared')}>
                            Mark prepared
                          </button>
                        )}
                        {doc.status === 'Prepared' && (
                          <button className="btn" style={{ fontSize: 10, padding: '2px 8px' }} onClick={() => updateDocStatus(doc.id, 'Under review')}>
                            Submit for review
                          </button>
                        )}
                        {doc.status === 'Under review' && (
                          <button className="btn" style={{ fontSize: 10, padding: '2px 8px', color: 'var(--accent)' }} onClick={() => updateDocStatus(doc.id, 'Signed off')}>
                            Sign off
                          </button>
                        )}
                        <button className="btn" style={{ fontSize: 10, padding: '2px 8px' }} onClick={() => startEditDoc(doc)}>
                          Edit
                        </button>
                        {doc.status === 'Draft' && (
                          <button className="btn" style={{ fontSize: 10, padding: '2px 8px', color: 'var(--danger)' }} onClick={() => deleteDocument(doc.id)}>
                            Delete
                          </button>
                        )}
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Override modal */}
      {overrideModal && (
        <div style={{ position: 'fixed', inset: 0, background: 'rgba(0,0,0,.6)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 1000 }}
          onClick={() => setOverrideModal(null)}
        >
          <div className="card" style={{ maxWidth: 500, width: '90%' }} onClick={e => e.stopPropagation()}>
            <h3 style={{ marginBottom: 4 }}>Override risk classification</h3>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>{overrideModal.risk.risk_id} — {overrideModal.risk.title}</p>
            <div style={{ display: 'grid', gap: 12 }}>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                <div>
                  <label>Classification</label>
                  <select value={overrideForm.classification} onChange={e => setOverrideForm(f => ({ ...f, classification: e.target.value as RiskClassification }))}>
                    <option value="Higher">Higher</option>
                    <option value="Lower">Lower</option>
                              <option value="NROMM">NROMM — No Risk of Material Misstatement</option>
                  </select>
                </div>
                <div style={{ display: 'flex', alignItems: 'end' }}>
                  <label style={{ display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                    <input type="checkbox" checked={overrideForm.significant} onChange={e => setOverrideForm(f => ({ ...f, significant: e.target.checked }))} />
                    Significant risk
                  </label>
                </div>
              </div>
              <div>
                <label>Rationale (ISA 315R.A150 — required)</label>
                <textarea
                  value={overrideForm.rationale}
                  onChange={e => setOverrideForm(f => ({ ...f, rationale: e.target.value }))}
                  rows={3}
                  placeholder="Document the engagement-specific factors that justify this classification..."
                />
              </div>
              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn btn-primary" onClick={submitOverride} disabled={!overrideForm.rationale.trim()}>Save override</button>
                <button className="btn" onClick={() => setOverrideModal(null)}>Cancel</button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Exclude modal */}
      {excludeModal && (
        <div style={{ position: 'fixed', inset: 0, background: 'rgba(0,0,0,.6)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 1000 }}
          onClick={() => setExcludeModal(null)}
        >
          <div className="card" style={{ maxWidth: 500, width: '90%' }} onClick={e => e.stopPropagation()}>
            <h3 style={{ marginBottom: 4 }}>Exclude risk from engagement</h3>
            <p style={{ fontSize: 13, color: 'var(--fg-muted)', marginBottom: 16 }}>{excludeModal.risk.risk_id} — {excludeModal.risk.title}</p>
            <div style={{ display: 'grid', gap: 12 }}>
              <div>
                <label>Rationale (ISA 315R.26 — required)</label>
                <textarea
                  value={excludeRationale}
                  onChange={e => setExcludeRationale(e.target.value)}
                  rows={3}
                  placeholder="Why this risk does not apply to this engagement..."
                />
              </div>
              <div style={{ display: 'flex', gap: 8 }}>
                <button className="btn" style={{ background: 'var(--danger)', color: '#fff' }} onClick={submitExclusion} disabled={!excludeRationale.trim()}>Exclude risk</button>
                <button className="btn" onClick={() => setExcludeModal(null)}>Cancel</button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
