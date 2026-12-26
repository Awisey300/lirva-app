/**
 * TBTab.tsx — Trial Balance & Leadsheet Engine
 *
 * Workflow:
 *   1. Upload CSV / Excel / Google Sheet export → parse columns
 *   2. Map columns to account_code / account_name / balance
 *   3. Map each account line to an ISA area (CSH, REC, etc.)
 *   4. View leadsheet per area (grouped totals)
 *   5. Risk gap analysis — areas with balances but no active risks
 *
 * Linkages:
 *   - Materiality cross-reference (ISA 320) — flags areas above PM
 *   - Scoping integration — only flags gaps for scoped-in areas
 *   - Analytical review (ISA 520) — CY vs PY movement per area
 *   - Risk register — surfaces gaps for action
 *   - Misstatement adjustments (ISA 450) — adjusted balances reflect posted misstatements
 */

import { useState, useEffect, useMemo, useCallback, useRef } from 'react'
import * as XLSX from 'xlsx'
import { supabase } from '@/lib/supabase'
import { AREA_NAMES, ENTITY_AREAS } from '@/lib/audit-constants'
import { RaiseReviewNote } from '@/components/RaiseReviewNote'

/* ------------------------------------------------------------------ */
/*  Types                                                              */
/* ------------------------------------------------------------------ */

interface TBImport {
  id: number
  engagement_id: number
  period_label: string
  year_end_date: string | null
  currency: string
  file_name: string
  row_count: number
  mapped_count: number
  status: string
  imported_by: string
  imported_at: string
}

interface TBLine {
  id: number
  import_id: number
  engagement_id: number
  account_code: string
  account_name: string
  balance: number
  area_code: string | null
  mapped_by: string | null
  mapped_at: string | null
}

interface ParsedRow {
  account_code: string
  account_name: string
  balance: number
}

interface LeadsheetRow {
  area_code: string
  area_name: string
  balance: number
  adjusted_balance: number
  net_adjustment: number
  line_count: number
  has_risks: boolean
  is_scoped: boolean
  is_material: boolean
}

interface MisstatementAdjustment {
  area_code: string
  net_impact: number
  corrected: boolean
}

interface AnalyticalRow {
  area_code: string
  area_name: string
  cy_balance: number
  py_balance: number
  movement: number
  pct_change: number | null
  is_significant: boolean
  significance_reason: string
}

interface MaterialityData {
  overall_materiality: number
  performance_materiality: number
  trivial_threshold: number
}

type View = 'upload' | 'column-map' | 'area-map' | 'leadsheet'
type LeadsheetSubView = 'leadsheet' | 'analytical'

/* ------------------------------------------------------------------ */
/*  Constants                                                          */
/* ------------------------------------------------------------------ */

// Default account-level areas for TB mapping (entity areas don't map to TB)
const DEFAULT_MAPPABLE_AREAS = Object.entries(AREA_NAMES)
  .filter(([code]) => !ENTITY_AREAS.has(code))
  .sort(([, a], [, b]) => a.localeCompare(b))

// Auto-suggest keywords for area mapping
const AREA_KEYWORDS: Record<string, string[]> = {
  CSH: ['cash', 'bank', 'petty cash', 'current account', 'deposit account', 'savings account'],
  REC: ['receivable', 'debtor', 'trade debtor', 'accrued income', 'prepayment', 'prepaid'],
  INV: ['inventory', 'stock', 'work in progress', 'wip', 'raw material', 'finished good'],
  PPE: ['property, plant', 'equipment', 'fixture', 'fitting', 'motor vehicle', 'land', 'building', 'depreciation', 'accumulated dep'],
  PAY: ['payable', 'creditor', 'trade creditor', 'accrual', 'accrued expense', 'accrued liab'],
  LON: ['loan', 'borrowing', 'overdraft', 'mortgage', 'finance lease obligation', 'debt', 'revolving credit', 'term facility'],
  PRV: ['provision', 'warranty', 'restructuring', 'contingent'],
  LEA: ['right-of-use', 'rou', 'ifrs 16', 'operating lease', 'lease liability'],
  EQY: ['share capital', 'retained earning', 'reserve', 'dividend', 'share premium', 'capital redemption', 'translation reserve'],
  REV: ['revenue', 'sales', 'turnover', 'fee income', 'commission income', 'carried interest', 'realised gain', 'unrealised gain', 'fair value gain', 'dividend income', 'interest income'],
  PUR: ['purchase', 'cost of sale', 'cost of good', 'cogs', 'direct cost', 'deal cost', 'due diligence cost', 'monitoring cost', 'fund formation'],
  EXP: ['expense', 'overhead', 'admin', 'general expense', 'office cost', 'professional fee', 'insurance', 'rent expense', 'utility', 'telephone', 'travel', 'entertainment', 'marketing', 'regulatory fee', 'bank charge', 'subscription', 'bad debt', 'foreign exchange loss', 'sundry', 'interest expense', 'interest on lease'],
  PRL: ['payroll', 'salary', 'salaries', 'wages', 'employer nic', 'national insurance', 'staff cost', 'recruitment', 'training', 'staff bonus'],
  TAX: ['corporation tax', 'vat', 'income tax', 'deferred tax', 'current tax', 'tax payable', 'tax charge', 'paye'],
  IVT: ['investment', 'financial instrument', 'bond', 'security', 'securities', 'derivative', 'equity securities', 'listed equity', 'fund investment', 'portfolio', 'interest rate swap'],
  DRV: ['deferred revenue', 'contract liability', 'unearned', 'advance received', 'deferred fee', 'deferred income', 'deferred management', 'deferred advisory'],
  ICA: ['intercompany', 'inter-company', 'related company', 'group receivable', 'group payable'],
  BNF: ['employee benefit', 'pension fund', 'pension contribution', 'retirement', 'gratuity', 'defined benefit', 'defined contribution', 'holiday pay', 'accrued bonus'],
  ITA: ['intangible', 'goodwill', 'patent', 'trademark', 'software', 'licence', 'license', 'amortisation', 'amortization'],
}

// Multi-word phrases checked BEFORE single-keyword fallbacks to prevent conflicts.
// E.g. "equity securities" → IVT (not EQY), "deferred tax" → TAX (not DRV)
const AREA_PHRASE_OVERRIDES: { phrase: string; area: string }[] = [
  // IVT overrides (prevent "equity"→EQY, "tax"→TAX, "income"→REV conflicts)
  { phrase: 'equity securities', area: 'IVT' },
  { phrase: 'listed equity', area: 'IVT' },
  { phrase: 'equity portfolio', area: 'IVT' },
  { phrase: 'financial instrument', area: 'IVT' },
  { phrase: 'derivative financial', area: 'IVT' },
  { phrase: 'interest rate swap', area: 'IVT' },
  { phrase: 'fund investment', area: 'IVT' },
  // LEA overrides (prevent "lease"→LON conflicts)
  { phrase: 'right-of-use', area: 'LEA' },
  { phrase: 'lease liability', area: 'LEA' },
  // LON overrides
  { phrase: 'finance lease obligation', area: 'LON' },
  // DRV overrides (prevent "income"→REV, "fee"→REV conflicts)
  { phrase: 'deferred revenue', area: 'DRV' },
  { phrase: 'deferred fee', area: 'DRV' },
  { phrase: 'deferred income', area: 'DRV' },
  { phrase: 'deferred management', area: 'DRV' },
  { phrase: 'deferred advisory', area: 'DRV' },
  // TAX overrides (prevent "deferred"→DRV conflicts)
  { phrase: 'deferred tax', area: 'TAX' },
  { phrase: 'corporation tax', area: 'TAX' },
  { phrase: 'income tax', area: 'TAX' },
  // BNF overrides (prevent "pension"→PRL, "bonus"→PRL conflicts)
  { phrase: 'pension contribution', area: 'BNF' },
  { phrase: 'pension fund', area: 'BNF' },
  { phrase: 'pension obligation', area: 'BNF' },
  { phrase: 'accrued bonus', area: 'BNF' },
  { phrase: 'holiday pay', area: 'BNF' },
  // REV overrides (prevent "income"→REV when it's interest)
  { phrase: 'dividend income', area: 'REV' },
  { phrase: 'interest income', area: 'REV' },
  { phrase: 'fee income', area: 'REV' },
  { phrase: 'commission income', area: 'REV' },
  // EXP overrides
  { phrase: 'interest expense', area: 'EXP' },
  { phrase: 'interest on lease', area: 'EXP' },
  { phrase: 'foreign exchange loss', area: 'EXP' },
  { phrase: 'bad debt', area: 'EXP' },
  { phrase: 'professional fee', area: 'EXP' },
  { phrase: 'regulatory fee', area: 'EXP' },
  // CSH overrides
  { phrase: 'deposit account', area: 'CSH' },
  { phrase: 'current account', area: 'CSH' },
  { phrase: 'petty cash', area: 'CSH' },
]

interface CustomArea {
  id: number
  engagement_id: number
  area_code: string
  area_name: string
  category: string
  sort_order: number
}

const CURRENCY_SYMBOLS: Record<string, string> = {
  GBP: '£', USD: '$', EUR: '€', NGN: '₦', JPY: '¥', CAD: 'C$', AUD: 'A$',
}

/* ------------------------------------------------------------------ */
/*  Helpers                                                            */
/* ------------------------------------------------------------------ */

function fmt(value: number, currency: string = 'GBP'): string {
  const sym = CURRENCY_SYMBOLS[currency] || currency + ' '
  const abs = Math.abs(value)
  const formatted = abs.toLocaleString('en-GB', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
  return value < 0 ? `(${sym}${formatted})` : `${sym}${formatted}`
}

function suggestArea(accountName: string): string | null {
  const lower = accountName.toLowerCase()
  // 1. Check multi-word phrase overrides first (most specific wins)
  for (const { phrase, area } of AREA_PHRASE_OVERRIDES) {
    if (lower.includes(phrase)) return area
  }
  // 2. Fall back to single-keyword matching
  for (const [area, keywords] of Object.entries(AREA_KEYWORDS)) {
    if (keywords.some(kw => lower.includes(kw))) return area
  }
  return null
}

function parseCSV(text: string): { headers: string[]; rows: string[][] } {
  const lines = text.split(/\r?\n/).filter(l => l.trim())
  if (lines.length === 0) return { headers: [], rows: [] }

  const parseLine = (line: string): string[] => {
    const result: string[] = []
    let current = ''
    let inQuotes = false
    for (let i = 0; i < line.length; i++) {
      const ch = line[i]
      if (ch === '"') {
        if (inQuotes && line[i + 1] === '"') { current += '"'; i++ }
        else inQuotes = !inQuotes
      } else if (ch === ',' && !inQuotes) {
        result.push(current.trim())
        current = ''
      } else {
        current += ch
      }
    }
    result.push(current.trim())
    return result
  }

  const headers = parseLine(lines[0])
  const rows = lines.slice(1).map(parseLine).filter(r => r.some(c => c !== ''))
  return { headers, rows }
}

function parseNumber(val: string): number {
  if (!val || val.trim() === '' || val === '-') return 0
  let clean = val.replace(/[£$€₦¥,\s]/g, '')
  if (clean.startsWith('(') && clean.endsWith(')')) {
    clean = '-' + clean.slice(1, -1)
  }
  const num = parseFloat(clean)
  return isNaN(num) ? 0 : num
}


/* ================================================================== */
/*  COMPONENT                                                          */
/* ================================================================== */

export function TBTab({ engagementId }: { engagementId: number }) {
  /* ---- state ---- */
  const [view, setView] = useState<View>('upload')
  const [subView, setSubView] = useState<LeadsheetSubView>('leadsheet')
  const [imports, setImports] = useState<TBImport[]>([])
  const [activeImportId, setActiveImportId] = useState<number | null>(null)
  const [lines, setLines] = useState<TBLine[]>([])
  const [loading, setLoading] = useState(true)
  const [saving, setSaving] = useState(false)

  // Upload / column-mapping state
  const [csvHeaders, setCsvHeaders] = useState<string[]>([])
  const [csvRows, setCsvRows] = useState<string[][]>([])
  const [colCode, setColCode] = useState<number>(0)
  const [colName, setColName] = useState<number>(1)
  const [colBalance, setColBalance] = useState<number>(2)
  const [colDebit, setColDebit] = useState<number | null>(null)
  const [colCredit, setColCredit] = useState<number | null>(null)
  const [useDebitCredit, setUseDebitCredit] = useState(false)
  const [periodLabel, setPeriodLabel] = useState('Current Year')
  const [currency, setCurrency] = useState('GBP')
  const [fileName, setFileName] = useState('')

  // Area-mapping state
  const [areaFilter, setAreaFilter] = useState<string>('all')
  const [searchTerm, setSearchTerm] = useState('')
  const [selectedLines, setSelectedLines] = useState<Set<number>>(new Set())
  const [bulkArea, setBulkArea] = useState('')

  // Risk data for gap analysis
  const [activeRiskAreas, setActiveRiskAreas] = useState<Set<string>>(new Set())

  // Materiality linkage (ISA 320)
  const [materiality, setMateriality] = useState<MaterialityData | null>(null)

  // Scoping linkage — which areas are scoped in via engagement_areas
  const [scopedAreas, setScopedAreas] = useState<Set<string>>(new Set())

  // Prior year lines for analytical review
  const [pyLines, setPyLines] = useState<TBLine[]>([])
  const [pyImportId, setPyImportId] = useState<number | null>(null)

  // Misstatement adjustments for adjusted balances (ISA 450)
  const [misstatements, setMisstatements] = useState<MisstatementAdjustment[]>([])

  // Custom areas per engagement
  const [customAreas, setCustomAreas] = useState<CustomArea[]>([])
  const [showAddArea, setShowAddArea] = useState(false)
  const [newAreaCode, setNewAreaCode] = useState('')
  const [newAreaName, setNewAreaName] = useState('')

  const fileInputRef = useRef<HTMLInputElement>(null)

  // Merged mappable areas: defaults + custom areas for this engagement
  const MAPPABLE_AREAS = useMemo(() => {
    const custom: [string, string][] = customAreas.map(ca => [ca.area_code, ca.area_name])
    const all = [...DEFAULT_MAPPABLE_AREAS, ...custom]
    return all.sort(([, a], [, b]) => a.localeCompare(b))
  }, [customAreas])

  /* ---- data fetching ---- */
  const fetchImports = useCallback(async () => {
    const { data } = await (supabase.from as any)('tb_imports')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('imported_at', { ascending: false })
    if (data) setImports(data)
  }, [engagementId])

  const fetchLines = useCallback(async (importId: number) => {
    const { data } = await (supabase.from as any)('tb_lines')
      .select('*')
      .eq('import_id', importId)
      .order('account_code')
    if (data) setLines(data)
  }, [])

  const fetchRiskAreas = useCallback(async () => {
    const { data: libRisks } = await (supabase.from as any)('library_risks')
      .select('area_code')
    const { data: exclusions } = await (supabase.from as any)('engagement_exclusions')
      .select('risk_id')
      .eq('engagement_id', engagementId)
    const { data: customRisks } = await (supabase.from as any)('engagement_custom_risks')
      .select('area_code')
      .eq('engagement_id', engagementId)

    const excludedIds = new Set((exclusions || []).map((e: any) => e.risk_id))
    const areas = new Set<string>()

    if (libRisks) {
      for (const r of libRisks) {
        if (!excludedIds.has(r.risk_id) && r.area_code) areas.add(r.area_code)
      }
    }
    if (customRisks) {
      for (const r of customRisks) {
        if (r.area_code) areas.add(r.area_code)
      }
    }
    setActiveRiskAreas(areas)
  }, [engagementId])

  const fetchCustomAreas = useCallback(async () => {
    const { data } = await (supabase.from as any)('engagement_custom_areas')
      .select('*')
      .eq('engagement_id', engagementId)
      .order('sort_order')
    if (data) setCustomAreas(data)
  }, [engagementId])

  const handleAddCustomArea = async () => {
    const code = newAreaCode.trim().toUpperCase()
    const name = newAreaName.trim()
    if (!code || !name) return
    if (code.length < 2 || code.length > 5) { alert('Area code must be 2–5 characters'); return }
    // Check for duplicates against defaults + existing custom
    const allCodes = new Set([...Object.keys(AREA_NAMES), ...customAreas.map(ca => ca.area_code)])
    if (allCodes.has(code)) { alert(`Area code "${code}" already exists`); return }

    setSaving(true)
    const { error } = await (supabase.from as any)('engagement_custom_areas').insert({
      engagement_id: engagementId,
      area_code: code,
      area_name: name,
      category: 'account',
      sort_order: 100 + customAreas.length,
    })
    if (error) { alert('Failed to add area: ' + error.message) }
    else {
      setNewAreaCode('')
      setNewAreaName('')
      setShowAddArea(false)
      await fetchCustomAreas()
    }
    setSaving(false)
  }

  const handleDeleteCustomArea = async (areaId: number, areaCode: string) => {
    if (!confirm(`Remove custom area "${areaCode}"? Lines mapped to it will become unmapped.`)) return
    setSaving(true)
    // Unmap any TB lines using this area
    const linesToUnmap = lines.filter(l => l.area_code === areaCode)
    for (const line of linesToUnmap) {
      await (supabase.from as any)('tb_lines')
        .update({ area_code: null, mapped_by: null, mapped_at: null })
        .eq('id', line.id)
    }
    await (supabase.from as any)('engagement_custom_areas').delete().eq('id', areaId)
    await fetchCustomAreas()
    if (activeImportId) await fetchLines(activeImportId)
    setSaving(false)
  }

  const fetchMateriality = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_materiality')
      .select('overall_materiality, performance_materiality, trivial_threshold')
      .eq('engagement_id', engagementId)
      .maybeSingle()
    if (data) {
      setMateriality({
        overall_materiality: data.overall_materiality ?? 0,
        performance_materiality: data.performance_materiality ?? 0,
        trivial_threshold: data.trivial_threshold ?? 0,
      })
    }
  }, [engagementId])

  const fetchScopedAreas = useCallback(async () => {
    const { data } = await supabase
      .from('engagement_areas')
      .select('area_code')
      .eq('engagement_id', engagementId)
    if (data) {
      setScopedAreas(new Set(data.map((a: any) => a.area_code)))
    }
  }, [engagementId])

  const fetchMisstatements = useCallback(async () => {
    const { data } = await (supabase.from as any)('engagement_misstatements')
      .select('area_code, net_impact, corrected')
      .eq('engagement_id', engagementId)
    if (data) setMisstatements(data as MisstatementAdjustment[])
  }, [engagementId])

  useEffect(() => {
    setLoading(true)
    Promise.all([
      fetchImports(),
      fetchRiskAreas(),
      fetchMateriality(),
      fetchScopedAreas(),
      fetchMisstatements(),
      fetchCustomAreas(),
    ]).then(() => setLoading(false))
  }, [fetchImports, fetchRiskAreas, fetchMateriality, fetchScopedAreas, fetchMisstatements, fetchCustomAreas])

  // When imports load, go to right view & load PY if available
  useEffect(() => {
    if (imports.length > 0 && view === 'upload') {
      const cyImport = imports.find(i => i.period_label === 'Current Year') || imports[0]
      setActiveImportId(cyImport.id)
      fetchLines(cyImport.id)
      setView('leadsheet')
    }
    // Load PY lines if available
    const pyImport = imports.find(i => i.period_label === 'Prior Year')
    if (pyImport && pyImport.id !== pyImportId) {
      setPyImportId(pyImport.id)
      ;(async () => {
        const { data } = await (supabase.from as any)('tb_lines')
          .select('*')
          .eq('import_id', pyImport.id)
          .order('account_code')
        if (data) setPyLines(data)
      })()
    }
  }, [imports, view, fetchLines, pyImportId])

  /* ---- File upload (CSV, Excel, Google Sheets export) ---- */
  const handleFileUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return
    setFileName(file.name)

    const isExcel = /\.(xlsx?|xls)$/i.test(file.name)

    const reader = new FileReader()
    reader.onload = (evt) => {
      let headers: string[]
      let rows: string[][]

      if (isExcel) {
        const data = new Uint8Array(evt.target?.result as ArrayBuffer)
        const workbook = XLSX.read(data, { type: 'array' })
        const sheetName = workbook.SheetNames[0]
        const sheet = workbook.Sheets[sheetName]
        const jsonData = XLSX.utils.sheet_to_json<string[]>(sheet, { header: 1, defval: '' })

        // Smart header detection: scan up to the first 15 rows for the best header row.
        // A header row typically contains recognised column-name keywords in multiple cells.
        const HEADER_KEYWORDS = ['code', 'account', 'name', 'description', 'debit', 'credit', 'balance', 'amount', 'total', 'nominal', 'ledger', 'dr', 'cr']
        let bestHeaderIdx = 0
        let bestScore = 0
        const scanLimit = Math.min(jsonData.length, 15)
        for (let i = 0; i < scanLimit; i++) {
          const rowCells = (jsonData[i] || []).map(c => String(c).toLowerCase())
          const score = rowCells.filter(cell => HEADER_KEYWORDS.some(kw => cell.includes(kw))).length
          if (score > bestScore) {
            bestScore = score
            bestHeaderIdx = i
          }
        }

        headers = (jsonData[bestHeaderIdx] || []).map(String)
        rows = jsonData.slice(bestHeaderIdx + 1).map(r => r.map(String)).filter(r => r.some(c => c !== ''))
      } else {
        const text = evt.target?.result as string
        const parsed = parseCSV(text)
        headers = parsed.headers
        rows = parsed.rows
      }

      setCsvHeaders(headers)
      setCsvRows(rows)

      // Auto-detect columns
      const lowerHeaders = headers.map(h => h.toLowerCase())
      const codeIdx = lowerHeaders.findIndex(h => h.includes('code') || h.includes('account no') || h.includes('acc no') || h.includes('nominal'))
      const nameIdx = lowerHeaders.findIndex(h => h.includes('name') || h.includes('description') || h.includes('account'))
      const balIdx = lowerHeaders.findIndex(h => h.includes('balance') || h.includes('amount') || h.includes('total'))
      const debIdx = lowerHeaders.findIndex(h => h.includes('debit'))
      const credIdx = lowerHeaders.findIndex(h => h.includes('credit'))

      if (codeIdx >= 0) setColCode(codeIdx)
      if (nameIdx >= 0 && nameIdx !== codeIdx) setColName(nameIdx)
      else if (codeIdx >= 0) setColName(codeIdx === 0 ? 1 : 0)

      if (debIdx >= 0 && credIdx >= 0) {
        setUseDebitCredit(true)
        setColDebit(debIdx)
        setColCredit(credIdx)
      } else if (balIdx >= 0) {
        setColBalance(balIdx)
        setUseDebitCredit(false)
      }

      setView('column-map')
    }

    if (isExcel) {
      reader.readAsArrayBuffer(file)
    } else {
      reader.readAsText(file)
    }
  }

  /* ---- parse & save to Supabase ---- */
  const handleImport = async () => {
    setSaving(true)
    try {
      const parsed: ParsedRow[] = csvRows.map(row => {
        const code = row[colCode] || ''
        const name = row[colName] || ''
        let balance: number
        if (useDebitCredit && colDebit !== null && colCredit !== null) {
          balance = parseNumber(row[colDebit]) - parseNumber(row[colCredit])
        } else {
          balance = parseNumber(row[colBalance])
        }
        return { account_code: code, account_name: name, balance }
      }).filter(r => r.account_code.trim() !== '')

      const existing = imports.find(i => i.period_label === periodLabel)
      if (existing) {
        await (supabase.from as any)('tb_lines').delete().eq('import_id', existing.id)
        await (supabase.from as any)('tb_imports').delete().eq('id', existing.id)
      }

      const { data: imp, error: impErr } = await (supabase.from as any)('tb_imports')
        .insert({
          engagement_id: engagementId,
          period_label: periodLabel,
          currency,
          file_name: fileName,
          row_count: parsed.length,
          mapped_count: 0,
          status: 'draft',
          imported_by: 'current_user',
        })
        .select()
        .single()

      if (impErr || !imp) { alert('Failed to create import: ' + (impErr?.message || 'unknown')); return }

      const linesData = parsed.map(r => ({
        import_id: imp.id,
        engagement_id: engagementId,
        account_code: r.account_code,
        account_name: r.account_name,
        balance: r.balance,
        area_code: suggestArea(r.account_name),
        mapped_by: suggestArea(r.account_name) ? 'auto' : null,
        mapped_at: suggestArea(r.account_name) ? new Date().toISOString() : null,
      }))

      for (let i = 0; i < linesData.length; i += 50) {
        const batch = linesData.slice(i, i + 50)
        const { error: lineErr } = await (supabase.from as any)('tb_lines').insert(batch)
        if (lineErr) { console.error('Line insert error:', lineErr); }
      }

      const autoMapped = linesData.filter(l => l.area_code !== null).length
      await (supabase.from as any)('tb_imports')
        .update({ mapped_count: autoMapped, status: autoMapped > 0 ? 'mapping' : 'draft' })
        .eq('id', imp.id)

      await fetchImports()
      setActiveImportId(imp.id)
      await fetchLines(imp.id)
      setView('area-map')
    } finally {
      setSaving(false)
    }
  }

  /* ---- area mapping actions ---- */
  const updateLineArea = async (lineId: number, areaCode: string | null) => {
    await (supabase.from as any)('tb_lines')
      .update({
        area_code: areaCode,
        mapped_by: areaCode ? 'manual' : null,
        mapped_at: areaCode ? new Date().toISOString() : null,
      })
      .eq('id', lineId)
    setLines(prev => prev.map(l => l.id === lineId ? { ...l, area_code: areaCode } : l))
  }

  const handleBulkMap = async () => {
    if (!bulkArea || selectedLines.size === 0) return
    setSaving(true)
    const ids = Array.from(selectedLines)
    for (const id of ids) {
      await updateLineArea(id, bulkArea || null)
    }
    setSelectedLines(new Set())
    setBulkArea('')
    if (activeImportId) {
      const mapped = lines.filter(l => l.area_code !== null).length
      await (supabase.from as any)('tb_imports')
        .update({ mapped_count: mapped })
        .eq('id', activeImportId)
    }
    setSaving(false)
  }

  const handleAutoSuggestAll = async () => {
    setSaving(true)
    const unmapped = lines.filter(l => !l.area_code)
    for (const line of unmapped) {
      const suggestion = suggestArea(line.account_name)
      if (suggestion) {
        await updateLineArea(line.id, suggestion)
      }
    }
    setSaving(false)
  }

  const finaliseMapping = async () => {
    if (!activeImportId) return
    const mapped = lines.filter(l => l.area_code !== null).length
    await (supabase.from as any)('tb_imports')
      .update({ mapped_count: mapped, status: 'complete' })
      .eq('id', activeImportId)
    await fetchImports()
    setView('leadsheet')
  }

  /* ---- computed data ---- */
  const filteredLines = useMemo(() => {
    let result = lines
    if (areaFilter === 'unmapped') result = result.filter(l => !l.area_code)
    else if (areaFilter === 'mapped') result = result.filter(l => !!l.area_code)
    else if (areaFilter !== 'all') result = result.filter(l => l.area_code === areaFilter)

    if (searchTerm) {
      const lower = searchTerm.toLowerCase()
      result = result.filter(l =>
        l.account_code.toLowerCase().includes(lower) ||
        l.account_name.toLowerCase().includes(lower)
      )
    }
    return result
  }, [lines, areaFilter, searchTerm])

  const activeCurrency = useMemo(() => {
    const imp = imports.find(i => i.id === activeImportId)
    return imp?.currency || 'GBP'
  }, [imports, activeImportId])

  const pmThreshold = materiality?.performance_materiality || 0

  // Group posted (corrected) misstatement adjustments by area
  const misstatementsByArea = useMemo(() => {
    const adj: Record<string, number> = {}
    for (const m of misstatements) {
      if (m.corrected && m.area_code) {
        adj[m.area_code] = (adj[m.area_code] || 0) + Number(m.net_impact)
      }
    }
    return adj
  }, [misstatements])

  const hasAdjustments = useMemo(() => Object.keys(misstatementsByArea).length > 0, [misstatementsByArea])

  const leadsheet: LeadsheetRow[] = useMemo(() => {
    const grouped: Record<string, { balance: number; count: number }> = {}
    for (const line of lines) {
      if (!line.area_code) continue
      if (!grouped[line.area_code]) grouped[line.area_code] = { balance: 0, count: 0 }
      grouped[line.area_code].balance += Number(line.balance)
      grouped[line.area_code].count += 1
    }
    return Object.entries(grouped)
      .map(([code, data]) => {
        const netAdj = misstatementsByArea[code] || 0
        return {
          area_code: code,
          area_name: AREA_NAMES[code] || code,
          balance: data.balance,
          adjusted_balance: data.balance + netAdj,
          net_adjustment: netAdj,
          line_count: data.count,
          has_risks: activeRiskAreas.has(code),
          is_scoped: scopedAreas.size === 0 || scopedAreas.has(code),
          is_material: pmThreshold > 0 ? Math.abs(data.balance) >= pmThreshold : false,
        }
      })
      .sort((a, b) => a.area_name.localeCompare(b.area_name))
  }, [lines, activeRiskAreas, scopedAreas, pmThreshold, misstatementsByArea])

  // Analytical review: CY vs PY movement per area
  const analyticalReview: AnalyticalRow[] = useMemo(() => {
    if (pyLines.length === 0) return []

    const cyGrouped: Record<string, number> = {}
    for (const line of lines) {
      if (!line.area_code) continue
      cyGrouped[line.area_code] = (cyGrouped[line.area_code] || 0) + Number(line.balance)
    }

    const pyGrouped: Record<string, number> = {}
    for (const line of pyLines) {
      if (!line.area_code) continue
      pyGrouped[line.area_code] = (pyGrouped[line.area_code] || 0) + Number(line.balance)
    }

    const allAreas = new Set([...Object.keys(cyGrouped), ...Object.keys(pyGrouped)])

    return Array.from(allAreas)
      .filter(code => !ENTITY_AREAS.has(code))
      .map(code => {
        const cy = cyGrouped[code] || 0
        const py = pyGrouped[code] || 0
        const movement = cy - py
        const pctChange = py !== 0 ? (movement / Math.abs(py)) * 100 : null

        let isSignificant = false
        let reason = ''
        if (pmThreshold > 0 && Math.abs(movement) >= pmThreshold) {
          isSignificant = true
          reason = 'Movement exceeds performance materiality'
        } else if (pctChange !== null && Math.abs(pctChange) > 10) {
          isSignificant = true
          reason = `${Math.abs(pctChange).toFixed(0)}% change exceeds 10% threshold`
        } else if (py === 0 && cy !== 0) {
          isSignificant = true
          reason = 'New balance — not in prior year'
        } else if (cy === 0 && py !== 0) {
          isSignificant = true
          reason = 'Balance cleared — was in prior year'
        }

        return {
          area_code: code,
          area_name: AREA_NAMES[code] || code,
          cy_balance: cy,
          py_balance: py,
          movement,
          pct_change: pctChange,
          is_significant: isSignificant,
          significance_reason: reason,
        }
      })
      .sort((a, b) => Math.abs(b.movement) - Math.abs(a.movement))
  }, [lines, pyLines, pmThreshold])

  const unmappedCount = lines.filter(l => !l.area_code).length
  const unmappedBalance = lines.filter(l => !l.area_code).reduce((sum, l) => sum + Number(l.balance), 0)
  const totalBalance = lines.reduce((sum, l) => sum + Number(l.balance), 0)
  const riskGaps = leadsheet.filter(r =>
    !r.has_risks &&
    Math.abs(r.balance) > 0 &&
    r.is_scoped &&
    (pmThreshold === 0 || r.is_material)
  )

  const hasPY = imports.some(i => i.period_label === 'Prior Year')
  const significantMovements = analyticalReview.filter(r => r.is_significant)

  /* ---- delete import ---- */
  const handleDeleteImport = async (importId: number) => {
    if (!confirm('Delete this TB import? All lines and mappings will be lost.')) return
    await (supabase.from as any)('tb_lines').delete().eq('import_id', importId)
    await (supabase.from as any)('tb_imports').delete().eq('id', importId)
    if (activeImportId === importId) {
      setActiveImportId(null)
      setLines([])
    }
    await fetchImports()
    if (imports.length <= 1) setView('upload')
  }

  /* ================================================================ */
  /*  RENDER                                                           */
  /* ================================================================ */

  if (loading) return <p style={{ color: 'var(--fg-muted)' }}>Loading trial balance…</p>

  return (
    <div>
      {/* ---- Header ---- */}
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 20 }}>
        <div>
          <h2 style={{ margin: 0, fontSize: 18 }}>Trial Balance</h2>
          <p style={{ color: 'var(--fg-muted)', fontSize: 13, margin: '4px 0 0' }}>
            Import, map accounts to ISA areas, and generate leadsheets
          </p>
        </div>
        <div style={{ display: 'flex', gap: 8 }}>
          {view !== 'upload' && view !== 'column-map' && (
            <button
              onClick={() => { if (fileInputRef.current) fileInputRef.current.click() }}
              style={{
                padding: '8px 16px', fontSize: 13, fontWeight: 600,
                background: 'var(--accent)', color: '#fff', border: 'none',
                borderRadius: 6, cursor: 'pointer',
              }}
            >
              + Import TB
            </button>
          )}
          {view === 'area-map' && (
            <button
              onClick={() => setView('leadsheet')}
              style={{
                padding: '8px 16px', fontSize: 13, fontWeight: 600,
                background: 'transparent', color: 'var(--accent)',
                border: '1px solid var(--accent)', borderRadius: 6, cursor: 'pointer',
              }}
            >
              View Leadsheet
            </button>
          )}
          {view === 'leadsheet' && activeImportId && (
            <button
              onClick={() => setView('area-map')}
              style={{
                padding: '8px 16px', fontSize: 13, fontWeight: 600,
                background: 'transparent', color: 'var(--accent)',
                border: '1px solid var(--accent)', borderRadius: 6, cursor: 'pointer',
              }}
            >
              Edit Mappings
            </button>
          )}
        </div>
      </div>

      <input
        ref={fileInputRef}
        type="file"
        accept=".csv,.xlsx,.xls"
        onChange={handleFileUpload}
        style={{ display: 'none' }}
      />

      {/* ---- UPLOAD VIEW ---- */}
      {view === 'upload' && imports.length === 0 && (
        <div style={{
          border: '2px dashed var(--border)', borderRadius: 12, padding: 48,
          textAlign: 'center', cursor: 'pointer',
        }}
          onClick={() => { if (fileInputRef.current) fileInputRef.current.click() }}
        >
          <div style={{ fontSize: 40, marginBottom: 12 }}>📊</div>
          <p style={{ fontSize: 16, fontWeight: 600, marginBottom: 4 }}>Import Trial Balance</p>
          <p style={{ color: 'var(--fg-muted)', fontSize: 13 }}>
            Upload a CSV or Excel file exported from your accounting software
          </p>
          <p style={{ color: 'var(--fg-muted)', fontSize: 12, marginTop: 8 }}>
            Supported: Excel (.xlsx), CSV, Google Sheets (download as .xlsx) — Xero, Sage, QuickBooks and any standard TB format
          </p>
        </div>
      )}

      {/* ---- COLUMN MAPPING VIEW ---- */}
      {view === 'column-map' && csvHeaders.length > 0 && (
        <div style={{
          background: 'var(--bg-card)', border: '1px solid var(--border)',
          borderRadius: 8, padding: 20,
        }}>
          <h3 style={{ margin: '0 0 16px', fontSize: 15 }}>Map CSV Columns</h3>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12, marginBottom: 16 }}>
            <label style={{ fontSize: 13 }}>
              <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Period</span>
              <select value={periodLabel} onChange={e => setPeriodLabel(e.target.value)}
                style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                <option value="Current Year">Current Year</option>
                <option value="Prior Year">Prior Year</option>
              </select>
            </label>
            <label style={{ fontSize: 13 }}>
              <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Currency</span>
              <select value={currency} onChange={e => setCurrency(e.target.value)}
                style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                {Object.keys(CURRENCY_SYMBOLS).map(c => (
                  <option key={c} value={c}>{c} ({CURRENCY_SYMBOLS[c]})</option>
                ))}
              </select>
            </label>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 12, marginBottom: 16 }}>
            <label style={{ fontSize: 13 }}>
              <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Account Code column</span>
              <select value={colCode} onChange={e => setColCode(Number(e.target.value))}
                style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                {csvHeaders.map((h, i) => <option key={i} value={i}>{h}</option>)}
              </select>
            </label>
            <label style={{ fontSize: 13 }}>
              <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Account Name column</span>
              <select value={colName} onChange={e => setColName(Number(e.target.value))}
                style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                {csvHeaders.map((h, i) => <option key={i} value={i}>{h}</option>)}
              </select>
            </label>
            <label style={{ fontSize: 13 }}>
              <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Balance type</span>
              <select
                value={useDebitCredit ? 'dc' : 'bal'}
                onChange={e => setUseDebitCredit(e.target.value === 'dc')}
                style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                <option value="bal">Single balance column</option>
                <option value="dc">Separate debit / credit columns</option>
              </select>
            </label>
          </div>

          {useDebitCredit ? (
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12, marginBottom: 16 }}>
              <label style={{ fontSize: 13 }}>
                <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Debit column</span>
                <select value={colDebit ?? 0} onChange={e => setColDebit(Number(e.target.value))}
                  style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                  {csvHeaders.map((h, i) => <option key={i} value={i}>{h}</option>)}
                </select>
              </label>
              <label style={{ fontSize: 13 }}>
                <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Credit column</span>
                <select value={colCredit ?? 0} onChange={e => setColCredit(Number(e.target.value))}
                  style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                  {csvHeaders.map((h, i) => <option key={i} value={i}>{h}</option>)}
                </select>
              </label>
            </div>
          ) : (
            <div style={{ marginBottom: 16 }}>
              <label style={{ fontSize: 13 }}>
                <span style={{ display: 'block', marginBottom: 4, fontWeight: 600 }}>Balance column</span>
                <select value={colBalance} onChange={e => setColBalance(Number(e.target.value))}
                  style={{ width: '100%', padding: 8, borderRadius: 6, background: 'var(--bg)', color: 'var(--fg)', border: '1px solid var(--border)' }}>
                  {csvHeaders.map((h, i) => <option key={i} value={i}>{h}</option>)}
                </select>
              </label>
            </div>
          )}

          {/* Preview */}
          <div style={{ marginBottom: 16 }}>
            <p style={{ fontSize: 13, fontWeight: 600, marginBottom: 8 }}>
              Preview (first 5 rows of {csvRows.length})
            </p>
            <div style={{ overflowX: 'auto' }}>
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 12 }}>
                <thead>
                  <tr>
                    <th style={{ padding: '6px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)' }}>Code</th>
                    <th style={{ padding: '6px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)' }}>Name</th>
                    <th style={{ padding: '6px 10px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)' }}>Balance</th>
                    <th style={{ padding: '6px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)' }}>Auto-area</th>
                  </tr>
                </thead>
                <tbody>
                  {csvRows.slice(0, 5).map((row, idx) => {
                    const code = row[colCode] || ''
                    const name = row[colName] || ''
                    let bal: number
                    if (useDebitCredit && colDebit !== null && colCredit !== null) {
                      bal = parseNumber(row[colDebit]) - parseNumber(row[colCredit])
                    } else {
                      bal = parseNumber(row[colBalance])
                    }
                    const area = suggestArea(name)
                    return (
                      <tr key={idx}>
                        <td style={{ padding: '6px 10px', borderBottom: '1px solid var(--border)', fontFamily: 'monospace' }}>{code}</td>
                        <td style={{ padding: '6px 10px', borderBottom: '1px solid var(--border)' }}>{name}</td>
                        <td style={{ padding: '6px 10px', borderBottom: '1px solid var(--border)', textAlign: 'right', fontFamily: 'monospace' }}>{fmt(bal, currency)}</td>
                        <td style={{ padding: '6px 10px', borderBottom: '1px solid var(--border)' }}>
                          {area ? (
                            <span style={{ background: '#00a86220', color: '#00c974', padding: '2px 6px', borderRadius: 4, fontSize: 11 }}>
                              {area} — {AREA_NAMES[area]}
                            </span>
                          ) : (
                            <span style={{ color: 'var(--fg-muted)' }}>—</span>
                          )}
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </div>
          </div>

          <div style={{ display: 'flex', gap: 8 }}>
            <button onClick={handleImport} disabled={saving}
              style={{
                padding: '10px 20px', fontSize: 13, fontWeight: 600,
                background: 'var(--accent)', color: '#fff', border: 'none',
                borderRadius: 6, cursor: saving ? 'default' : 'pointer',
                opacity: saving ? 0.6 : 1,
              }}>
              {saving ? 'Importing…' : `Import ${csvRows.length} accounts`}
            </button>
            <button onClick={() => setView('upload')}
              style={{
                padding: '10px 20px', fontSize: 13, background: 'transparent',
                color: 'var(--fg-muted)', border: '1px solid var(--border)',
                borderRadius: 6, cursor: 'pointer',
              }}>
              Cancel
            </button>
          </div>
        </div>
      )}

      {/* ---- AREA MAPPING VIEW ---- */}
      {view === 'area-map' && (
        <div>
          {/* Summary cards */}
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(160px, 1fr))', gap: 12, marginBottom: 16 }}>
            <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Total lines</div>
              <div style={{ fontSize: 20, fontWeight: 700 }}>{lines.length}</div>
            </div>
            <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Mapped</div>
              <div style={{ fontSize: 20, fontWeight: 700, color: '#00c974' }}>{lines.length - unmappedCount}</div>
            </div>
            <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Unmapped</div>
              <div style={{ fontSize: 20, fontWeight: 700, color: unmappedCount > 0 ? '#f59e0b' : '#00c974' }}>{unmappedCount}</div>
            </div>
            <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
              <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Unmapped balance</div>
              <div style={{ fontSize: 16, fontWeight: 700, fontFamily: 'monospace' }}>{fmt(unmappedBalance, activeCurrency)}</div>
            </div>
          </div>

          {/* Toolbar */}
          <div style={{ display: 'flex', gap: 8, marginBottom: 12, flexWrap: 'wrap', alignItems: 'center' }}>
            <input
              placeholder="Search accounts…"
              value={searchTerm}
              onChange={e => setSearchTerm(e.target.value)}
              style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, width: 200 }}
            />
            <select value={areaFilter} onChange={e => setAreaFilter(e.target.value)}
              style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
              <option value="all">All accounts</option>
              <option value="unmapped">Unmapped only</option>
              <option value="mapped">Mapped only</option>
              {MAPPABLE_AREAS.map(([code, name]) => (
                <option key={code} value={code}>{code} — {name}</option>
              ))}
            </select>
            <button onClick={handleAutoSuggestAll} disabled={saving}
              style={{
                padding: '7px 14px', fontSize: 12, background: '#8b5cf620', color: '#a78bfa',
                border: '1px solid #8b5cf640', borderRadius: 6, cursor: 'pointer',
              }}>
              Auto-suggest unmapped
            </button>
            <button onClick={() => setShowAddArea(!showAddArea)}
              style={{
                padding: '7px 14px', fontSize: 12, background: '#f59e0b20', color: '#f59e0b',
                border: '1px solid #f59e0b40', borderRadius: 6, cursor: 'pointer',
              }}>
              + Add area
            </button>
            {selectedLines.size > 0 && (
              <>
                <select value={bulkArea} onChange={e => setBulkArea(e.target.value)}
                  style={{ padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)', background: 'var(--bg)', color: 'var(--fg)', fontSize: 13 }}>
                  <option value="">Assign area…</option>
                  {MAPPABLE_AREAS.map(([code, name]) => (
                    <option key={code} value={code}>{code} — {name}</option>
                  ))}
                </select>
                <button onClick={handleBulkMap} disabled={!bulkArea || saving}
                  style={{
                    padding: '7px 14px', fontSize: 12, background: 'var(--accent)', color: '#fff',
                    border: 'none', borderRadius: 6, cursor: 'pointer',
                  }}>
                  Map {selectedLines.size} selected
                </button>
              </>
            )}
            <div style={{ flex: 1 }} />
            <button onClick={finaliseMapping}
              style={{
                padding: '8px 16px', fontSize: 13, fontWeight: 600,
                background: 'var(--accent)', color: '#fff', border: 'none',
                borderRadius: 6, cursor: 'pointer',
              }}>
              Finalise & view leadsheet →
            </button>
          </div>

          {/* Add custom area panel */}
          {showAddArea && (
            <div style={{
              background: '#f59e0b10', border: '1px solid #f59e0b30', borderRadius: 8,
              padding: 16, marginBottom: 12,
            }}>
              <div style={{ fontSize: 13, fontWeight: 600, marginBottom: 8, color: '#f59e0b' }}>
                Add custom audit area
              </div>
              <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
                <input
                  placeholder="Code (e.g. DER)"
                  value={newAreaCode}
                  onChange={e => setNewAreaCode(e.target.value.toUpperCase())}
                  maxLength={5}
                  style={{
                    padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)',
                    background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, width: 100,
                    textTransform: 'uppercase',
                  }}
                />
                <input
                  placeholder="Name (e.g. Derivatives & hedging)"
                  value={newAreaName}
                  onChange={e => setNewAreaName(e.target.value)}
                  style={{
                    padding: '7px 12px', borderRadius: 6, border: '1px solid var(--border)',
                    background: 'var(--bg)', color: 'var(--fg)', fontSize: 13, flex: 1, minWidth: 200,
                  }}
                />
                <button onClick={handleAddCustomArea} disabled={saving || !newAreaCode.trim() || !newAreaName.trim()}
                  style={{
                    padding: '7px 14px', fontSize: 12, background: '#f59e0b', color: '#000',
                    border: 'none', borderRadius: 6, cursor: 'pointer', fontWeight: 600,
                    opacity: (!newAreaCode.trim() || !newAreaName.trim()) ? 0.5 : 1,
                  }}>
                  Add
                </button>
                <button onClick={() => { setShowAddArea(false); setNewAreaCode(''); setNewAreaName('') }}
                  style={{
                    padding: '7px 14px', fontSize: 12, background: 'transparent',
                    color: 'var(--fg-muted)', border: '1px solid var(--border)', borderRadius: 6, cursor: 'pointer',
                  }}>
                  Cancel
                </button>
              </div>
              {customAreas.length > 0 && (
                <div style={{ marginTop: 10, fontSize: 12, color: 'var(--fg-muted)' }}>
                  <span style={{ fontWeight: 600 }}>Custom areas: </span>
                  {customAreas.map(ca => (
                    <span key={ca.id} style={{
                      display: 'inline-flex', alignItems: 'center', gap: 4,
                      background: '#f59e0b20', border: '1px solid #f59e0b30',
                      borderRadius: 4, padding: '2px 8px', marginRight: 6, marginTop: 4,
                    }}>
                      <strong>{ca.area_code}</strong> — {ca.area_name}
                      <button onClick={() => handleDeleteCustomArea(ca.id, ca.area_code)}
                        style={{
                          background: 'none', border: 'none', color: '#ef4444',
                          cursor: 'pointer', fontSize: 14, padding: '0 2px', lineHeight: 1,
                        }}
                        title="Remove custom area">×</button>
                    </span>
                  ))}
                </div>
              )}
            </div>
          )}

          {/* Lines table */}
          <div style={{ overflowX: 'auto', border: '1px solid var(--border)', borderRadius: 8 }}>
            <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 13 }}>
              <thead>
                <tr style={{ background: 'var(--bg-card)' }}>
                  <th style={{ padding: '8px 10px', textAlign: 'center', borderBottom: '1px solid var(--border)', width: 36 }}>
                    <input type="checkbox"
                      checked={selectedLines.size === filteredLines.length && filteredLines.length > 0}
                      onChange={e => {
                        if (e.target.checked) setSelectedLines(new Set(filteredLines.map(l => l.id)))
                        else setSelectedLines(new Set())
                      }}
                    />
                  </th>
                  <th style={{ padding: '8px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Code</th>
                  <th style={{ padding: '8px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Account Name</th>
                  <th style={{ padding: '8px 10px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Balance</th>
                  <th style={{ padding: '8px 10px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Area</th>
                </tr>
              </thead>
              <tbody>
                {filteredLines.map(line => (
                  <tr key={line.id} style={{ borderBottom: '1px solid var(--border)' }}>
                    <td style={{ padding: '6px 10px', textAlign: 'center' }}>
                      <input type="checkbox"
                        checked={selectedLines.has(line.id)}
                        onChange={e => {
                          const next = new Set(selectedLines)
                          if (e.target.checked) next.add(line.id)
                          else next.delete(line.id)
                          setSelectedLines(next)
                        }}
                      />
                    </td>
                    <td style={{ padding: '6px 10px', fontFamily: 'monospace', fontSize: 12 }}>{line.account_code}</td>
                    <td style={{ padding: '6px 10px' }}>{line.account_name}</td>
                    <td style={{ padding: '6px 10px', textAlign: 'right', fontFamily: 'monospace', color: Number(line.balance) < 0 ? '#ef4444' : 'var(--fg)' }}>
                      {fmt(Number(line.balance), activeCurrency)}
                    </td>
                    <td style={{ padding: '6px 10px' }}>
                      <select
                        value={line.area_code || ''}
                        onChange={e => updateLineArea(line.id, e.target.value || null)}
                        style={{
                          padding: '4px 8px', borderRadius: 4, fontSize: 12,
                          border: '1px solid var(--border)',
                          background: line.area_code ? '#00a86210' : 'var(--bg)',
                          color: 'var(--fg)',
                        }}>
                        <option value="">— Unmapped —</option>
                        {MAPPABLE_AREAS.map(([code, name]) => (
                          <option key={code} value={code}>{code} — {name}</option>
                        ))}
                      </select>
                    </td>
                  </tr>
                ))}
                {filteredLines.length === 0 && (
                  <tr>
                    <td colSpan={5} style={{ padding: 24, textAlign: 'center', color: 'var(--fg-muted)' }}>
                      No accounts match the current filter
                    </td>
                  </tr>
                )}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* ---- LEADSHEET VIEW ---- */}
      {view === 'leadsheet' && (
        <div>
          {/* Import selector */}
          {imports.length > 0 && (
            <div style={{ display: 'flex', gap: 8, marginBottom: 16, flexWrap: 'wrap' }}>
              {imports.map(imp => (
                <button key={imp.id}
                  onClick={() => { setActiveImportId(imp.id); fetchLines(imp.id) }}
                  style={{
                    padding: '8px 16px', fontSize: 13, borderRadius: 6, cursor: 'pointer',
                    background: activeImportId === imp.id ? 'var(--accent)' : 'var(--bg-card)',
                    color: activeImportId === imp.id ? '#fff' : 'var(--fg)',
                    border: activeImportId === imp.id ? 'none' : '1px solid var(--border)',
                    fontWeight: activeImportId === imp.id ? 600 : 400,
                  }}>
                  {imp.period_label}
                  <span style={{ marginLeft: 8, fontSize: 11, opacity: 0.8 }}>
                    {imp.mapped_count}/{imp.row_count} mapped
                  </span>
                </button>
              ))}
              <button
                onClick={() => { if (fileInputRef.current) fileInputRef.current.click() }}
                style={{
                  padding: '8px 16px', fontSize: 13, borderRadius: 6, cursor: 'pointer',
                  background: 'transparent', color: 'var(--accent)',
                  border: '1px dashed var(--accent)',
                }}>
                + Add period
              </button>
            </div>
          )}

          {/* Sub-view toggle: Leadsheet | Analytical Review */}
          <div style={{ display: 'flex', gap: 4, marginBottom: 16, background: 'var(--bg-card)', borderRadius: 8, padding: 4, width: 'fit-content' }}>
            {(['leadsheet', 'analytical'] as const).map(sv => (
              <button key={sv}
                onClick={() => setSubView(sv)}
                style={{
                  padding: '6px 16px', fontSize: 13, borderRadius: 6, cursor: 'pointer',
                  fontWeight: subView === sv ? 600 : 400,
                  background: subView === sv ? 'var(--accent)' : 'transparent',
                  color: subView === sv ? '#fff' : 'var(--fg-muted)',
                  border: 'none',
                }}>
                {sv === 'leadsheet' ? 'Leadsheet' : 'Analytical Review (ISA 520)'}
              </button>
            ))}
          </div>

          {/* ---- Materiality cross-reference card ---- */}
          {materiality && materiality.performance_materiality > 0 && subView === 'leadsheet' && (
            <div style={{
              display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(140px, 1fr))',
              gap: 12, marginBottom: 16,
            }}>
              <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginBottom: 2 }}>Overall materiality</div>
                <div style={{ fontSize: 16, fontWeight: 700, fontFamily: 'monospace', color: 'var(--accent)' }}>
                  {fmt(materiality.overall_materiality, activeCurrency)}
                </div>
              </div>
              <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginBottom: 2 }}>Performance materiality</div>
                <div style={{ fontSize: 16, fontWeight: 700, fontFamily: 'monospace', color: '#3b82f6' }}>
                  {fmt(materiality.performance_materiality, activeCurrency)}
                </div>
              </div>
              <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginBottom: 2 }}>Trivial threshold</div>
                <div style={{ fontSize: 16, fontWeight: 700, fontFamily: 'monospace', color: 'var(--fg-muted)' }}>
                  {fmt(materiality.trivial_threshold, activeCurrency)}
                </div>
              </div>
              <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 12 }}>
                <div style={{ fontSize: 11, color: 'var(--fg-muted)', marginBottom: 2 }}>Material areas</div>
                <div style={{ fontSize: 16, fontWeight: 700, color: '#f59e0b' }}>
                  {leadsheet.filter(r => r.is_material).length} / {leadsheet.length}
                </div>
              </div>
            </div>
          )}

          {/* ---- LEADSHEET SUB-VIEW ---- */}
          {subView === 'leadsheet' && (
            <>
              {/* Risk gap warnings — now scoping-aware */}
              {riskGaps.length > 0 && (
                <div style={{
                  background: '#f59e0b15', border: '1px solid #f59e0b40', borderRadius: 8,
                  padding: 14, marginBottom: 16,
                }}>
                  <p style={{ fontSize: 13, fontWeight: 600, color: '#f59e0b', margin: '0 0 6px' }}>
                    ⚠ Risk Gap Analysis — {riskGaps.length} scoped area{riskGaps.length > 1 ? 's' : ''} with {pmThreshold > 0 ? 'material ' : ''}balances but no active risks
                  </p>
                  <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                    {riskGaps.map(g => (
                      <span key={g.area_code} style={{
                        padding: '4px 10px', borderRadius: 4, fontSize: 12,
                        background: '#f59e0b20', color: '#f59e0b',
                      }}>
                        {g.area_code} — {g.area_name} ({fmt(g.balance, activeCurrency)})
                      </span>
                    ))}
                  </div>
                  <p style={{ fontSize: 12, color: 'var(--fg-muted)', marginTop: 8, marginBottom: 0 }}>
                    Navigate to the Risks tab to add library or custom risks for these areas.
                  </p>
                </div>
              )}

              {/* Leadsheet table — enhanced with materiality & scoping */}
              <div style={{ overflowX: 'auto', border: '1px solid var(--border)', borderRadius: 8 }}>
                <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 13 }}>
                  <thead>
                    <tr style={{ background: 'var(--bg-card)' }}>
                      <th style={{ padding: '10px 12px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Area</th>
                      <th style={{ padding: '10px 12px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Description</th>
                      <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Balance</th>
                      {hasAdjustments && (
                        <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Adjustment</th>
                      )}
                      {hasAdjustments && (
                        <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Adjusted Balance</th>
                      )}
                      <th style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Accounts</th>
                      {pmThreshold > 0 && (
                        <th style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Materiality</th>
                      )}
                      {scopedAreas.size > 0 && (
                        <th style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Scoped</th>
                      )}
                      <th style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Risk Status</th>
                    </tr>
                  </thead>
                  <tbody>
                    {leadsheet.map(row => (
                      <tr key={row.area_code} style={{
                        borderBottom: '1px solid var(--border)',
                        opacity: scopedAreas.size > 0 && !row.is_scoped ? 0.4 : 1,
                      }}>
                        <td style={{ padding: '8px 12px', fontWeight: 600, fontFamily: 'monospace' }}>{row.area_code}</td>
                        <td style={{ padding: '8px 12px' }}>{row.area_name}</td>
                        <td style={{
                          padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace', fontWeight: 600,
                          color: row.balance < 0 ? '#ef4444' : 'var(--fg)',
                        }}>
                          {fmt(row.balance, activeCurrency)}
                        </td>
                        {hasAdjustments && (
                          <td style={{
                            padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace', fontSize: 12,
                            color: row.net_adjustment !== 0 ? '#f59e0b' : 'var(--fg-muted)',
                          }}>
                            {row.net_adjustment !== 0 ? fmt(row.net_adjustment, activeCurrency) : '—'}
                          </td>
                        )}
                        {hasAdjustments && (
                          <td style={{
                            padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace', fontWeight: 600,
                            color: row.adjusted_balance < 0 ? '#ef4444' : 'var(--accent)',
                          }}>
                            {fmt(row.adjusted_balance, activeCurrency)}
                          </td>
                        )}
                        <td style={{ padding: '8px 12px', textAlign: 'center', color: 'var(--fg-muted)' }}>{row.line_count}</td>
                        {pmThreshold > 0 && (
                          <td style={{ padding: '8px 12px', textAlign: 'center' }}>
                            {row.is_material ? (
                              <span style={{ background: '#3b82f620', color: '#3b82f6', padding: '2px 8px', borderRadius: 4, fontSize: 11, fontWeight: 600 }}>
                                Material
                              </span>
                            ) : Math.abs(row.balance) >= (materiality?.trivial_threshold || 0) ? (
                              <span style={{ background: '#f59e0b15', color: '#f59e0b', padding: '2px 8px', borderRadius: 4, fontSize: 11 }}>
                                Above trivial
                              </span>
                            ) : (
                              <span style={{ color: 'var(--fg-muted)', fontSize: 11 }}>Trivial</span>
                            )}
                          </td>
                        )}
                        {scopedAreas.size > 0 && (
                          <td style={{ padding: '8px 12px', textAlign: 'center' }}>
                            {row.is_scoped ? (
                              <span style={{ color: '#00c974', fontSize: 12 }}>✓</span>
                            ) : (
                              <span style={{ color: 'var(--fg-muted)', fontSize: 11 }}>Not scoped</span>
                            )}
                          </td>
                        )}
                        <td style={{ padding: '8px 12px', textAlign: 'center' }}>
                          {row.has_risks ? (
                            <span style={{ color: '#00c974', fontSize: 12 }}>✓ Risks active</span>
                          ) : row.is_scoped && row.is_material ? (
                            <span style={{ color: '#ef4444', fontSize: 12, fontWeight: 600 }}>✗ Needs risks</span>
                          ) : (
                            <span style={{ color: '#f59e0b', fontSize: 12 }}>⚠ No risks</span>
                          )}
                        </td>
                      </tr>
                    ))}
                    {leadsheet.length > 0 && (
                      <tr style={{ background: 'var(--bg-card)', fontWeight: 700 }}>
                        <td style={{ padding: '10px 12px' }} colSpan={2}>Total mapped</td>
                        <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace' }}>
                          {fmt(leadsheet.reduce((s, r) => s + r.balance, 0), activeCurrency)}
                        </td>
                        {hasAdjustments && (
                          <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace', color: '#f59e0b' }}>
                            {fmt(leadsheet.reduce((s, r) => s + r.net_adjustment, 0), activeCurrency)}
                          </td>
                        )}
                        {hasAdjustments && (
                          <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace', color: 'var(--accent)' }}>
                            {fmt(leadsheet.reduce((s, r) => s + r.adjusted_balance, 0), activeCurrency)}
                          </td>
                        )}
                        <td style={{ padding: '10px 12px', textAlign: 'center' }}>
                          {leadsheet.reduce((s, r) => s + r.line_count, 0)}
                        </td>
                        {pmThreshold > 0 && <td />}
                        {scopedAreas.size > 0 && <td />}
                        <td />
                      </tr>
                    )}
                    {unmappedCount > 0 && (
                      <tr style={{ color: 'var(--fg-muted)' }}>
                        <td style={{ padding: '8px 12px' }} colSpan={2}>Unmapped accounts</td>
                        <td style={{ padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace' }}>
                          {fmt(unmappedBalance, activeCurrency)}
                        </td>
                        {hasAdjustments && <td />}
                        {hasAdjustments && <td />}
                        <td style={{ padding: '8px 12px', textAlign: 'center' }}>{unmappedCount}</td>
                        {pmThreshold > 0 && <td />}
                        {scopedAreas.size > 0 && <td />}
                        <td style={{ padding: '8px 12px', textAlign: 'center' }}>
                          <button onClick={() => setView('area-map')}
                            style={{ fontSize: 11, color: 'var(--accent)', background: 'none', border: 'none', cursor: 'pointer', textDecoration: 'underline' }}>
                            Map now
                          </button>
                        </td>
                      </tr>
                    )}
                    {leadsheet.length === 0 && unmappedCount === 0 && (
                      <tr>
                        <td colSpan={4 + (hasAdjustments ? 2 : 0) + (pmThreshold > 0 ? 1 : 0) + (scopedAreas.size > 0 ? 1 : 0)} style={{ padding: 24, textAlign: 'center', color: 'var(--fg-muted)' }}>
                          No trial balance imported yet
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </>
          )}

          {/* ---- ANALYTICAL REVIEW SUB-VIEW ---- */}
          {subView === 'analytical' && (
            <div>
              {!hasPY ? (
                <div style={{
                  background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8,
                  padding: 32, textAlign: 'center',
                }}>
                  <div style={{ fontSize: 32, marginBottom: 12 }}>📈</div>
                  <p style={{ fontSize: 15, fontWeight: 600, marginBottom: 4 }}>Import Prior Year to enable analytical review</p>
                  <p style={{ color: 'var(--fg-muted)', fontSize: 13, marginBottom: 16 }}>
                    Upload a Prior Year trial balance to auto-compute CY vs PY movements per ISA area, flag significant variances against performance materiality, and generate preliminary analytical review data.
                  </p>
                  <button
                    onClick={() => {
                      setPeriodLabel('Prior Year')
                      if (fileInputRef.current) fileInputRef.current.click()
                    }}
                    style={{
                      padding: '10px 20px', fontSize: 13, fontWeight: 600,
                      background: 'var(--accent)', color: '#fff', border: 'none',
                      borderRadius: 6, cursor: 'pointer',
                    }}>
                    Import Prior Year TB
                  </button>
                </div>
              ) : (
                <>
                  {/* Analytical review summary */}
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(160px, 1fr))', gap: 12, marginBottom: 16 }}>
                    <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
                      <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Areas compared</div>
                      <div style={{ fontSize: 20, fontWeight: 700 }}>{analyticalReview.length}</div>
                    </div>
                    <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
                      <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Significant movements</div>
                      <div style={{ fontSize: 20, fontWeight: 700, color: significantMovements.length > 0 ? '#f59e0b' : '#00c974' }}>
                        {significantMovements.length}
                      </div>
                    </div>
                    {materiality && materiality.performance_materiality > 0 && (
                      <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
                        <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>PM threshold</div>
                        <div style={{ fontSize: 16, fontWeight: 700, fontFamily: 'monospace', color: '#3b82f6' }}>
                          {fmt(materiality.performance_materiality, activeCurrency)}
                        </div>
                      </div>
                    )}
                    <div style={{ background: 'var(--bg-card)', border: '1px solid var(--border)', borderRadius: 8, padding: 14 }}>
                      <div style={{ fontSize: 12, color: 'var(--fg-muted)', marginBottom: 4 }}>Significance criteria</div>
                      <div style={{ fontSize: 12, color: 'var(--fg)' }}>
                        Movement &gt; PM{pmThreshold > 0 ? '' : ' (not set)'}, or &gt;10% change
                      </div>
                    </div>
                  </div>

                  {/* Significant movements warning */}
                  {significantMovements.length > 0 && (
                    <div style={{
                      background: '#f59e0b15', border: '1px solid #f59e0b40', borderRadius: 8,
                      padding: 14, marginBottom: 16,
                    }}>
                      <p style={{ fontSize: 13, fontWeight: 600, color: '#f59e0b', margin: '0 0 6px' }}>
                        ⚠ {significantMovements.length} significant movement{significantMovements.length > 1 ? 's' : ''} requiring explanation per ISA 520
                      </p>
                      <p style={{ fontSize: 12, color: 'var(--fg-muted)', margin: 0 }}>
                        Document the expectation, variance explanation, and follow-up action in the Analytics tab.
                      </p>
                    </div>
                  )}

                  {/* Analytical review table */}
                  <div style={{ overflowX: 'auto', border: '1px solid var(--border)', borderRadius: 8 }}>
                    <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 13 }}>
                      <thead>
                        <tr style={{ background: 'var(--bg-card)' }}>
                          <th style={{ padding: '10px 12px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Area</th>
                          <th style={{ padding: '10px 12px', textAlign: 'left', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Description</th>
                          <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Current Year</th>
                          <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Prior Year</th>
                          <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Movement</th>
                          <th style={{ padding: '10px 12px', textAlign: 'right', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>% Change</th>
                          <th style={{ padding: '10px 12px', textAlign: 'center', borderBottom: '1px solid var(--border)', color: 'var(--fg-muted)', fontSize: 12 }}>Significance</th>
                        </tr>
                      </thead>
                      <tbody>
                        {analyticalReview.map(row => (
                          <tr key={row.area_code} style={{
                            borderBottom: '1px solid var(--border)',
                            background: row.is_significant ? '#f59e0b08' : undefined,
                          }}>
                            <td style={{ padding: '8px 12px', fontWeight: 600, fontFamily: 'monospace' }}>{row.area_code}</td>
                            <td style={{ padding: '8px 12px' }}>{row.area_name}</td>
                            <td style={{ padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace' }}>
                              {fmt(row.cy_balance, activeCurrency)}
                            </td>
                            <td style={{ padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace', color: 'var(--fg-muted)' }}>
                              {fmt(row.py_balance, activeCurrency)}
                            </td>
                            <td style={{
                              padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace', fontWeight: 600,
                              color: row.movement < 0 ? '#ef4444' : row.movement > 0 ? '#00c974' : 'var(--fg-muted)',
                            }}>
                              {row.movement > 0 ? '+' : ''}{fmt(row.movement, activeCurrency)}
                            </td>
                            <td style={{
                              padding: '8px 12px', textAlign: 'right', fontFamily: 'monospace',
                              color: row.pct_change !== null && Math.abs(row.pct_change) > 10 ? '#f59e0b' : 'var(--fg-muted)',
                            }}>
                              {row.pct_change !== null
                                ? `${row.pct_change > 0 ? '+' : ''}${row.pct_change.toFixed(1)}%`
                                : 'N/A'}
                            </td>
                            <td style={{ padding: '8px 12px', textAlign: 'center' }}>
                              {row.is_significant ? (
                                <div>
                                  <span style={{ color: '#f59e0b', fontSize: 12, fontWeight: 600 }}>⚠ Significant</span>
                                  <div style={{ fontSize: 10, color: 'var(--fg-muted)', marginTop: 2 }}>{row.significance_reason}</div>
                                </div>
                              ) : (
                                <span style={{ color: 'var(--fg-muted)', fontSize: 12 }}>—</span>
                              )}
                            </td>
                          </tr>
                        ))}
                        {analyticalReview.length > 0 && (
                          <tr style={{ background: 'var(--bg-card)', fontWeight: 700 }}>
                            <td style={{ padding: '10px 12px' }} colSpan={2}>Total</td>
                            <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace' }}>
                              {fmt(analyticalReview.reduce((s, r) => s + r.cy_balance, 0), activeCurrency)}
                            </td>
                            <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace', color: 'var(--fg-muted)' }}>
                              {fmt(analyticalReview.reduce((s, r) => s + r.py_balance, 0), activeCurrency)}
                            </td>
                            <td style={{ padding: '10px 12px', textAlign: 'right', fontFamily: 'monospace' }}>
                              {fmt(analyticalReview.reduce((s, r) => s + r.movement, 0), activeCurrency)}
                            </td>
                            <td colSpan={2} />
                          </tr>
                        )}
                      </tbody>
                    </table>
                  </div>
                </>
              )}
            </div>
          )}

          {/* TB check: does the TB balance? */}
          {lines.length > 0 && subView === 'leadsheet' && (
            <div style={{
              marginTop: 16, padding: 14, borderRadius: 8,
              background: Math.abs(totalBalance) < 0.01 ? '#00a86215' : '#ef444415',
              border: `1px solid ${Math.abs(totalBalance) < 0.01 ? '#00a86240' : '#ef444440'}`,
            }}>
              <span style={{
                fontSize: 13, fontWeight: 600,
                color: Math.abs(totalBalance) < 0.01 ? '#00c974' : '#ef4444',
              }}>
                {Math.abs(totalBalance) < 0.01
                  ? '✓ Trial balance agrees (debits = credits)'
                  : `⚠ Trial balance difference: ${fmt(totalBalance, activeCurrency)} — check your import`
                }
              </span>
            </div>
          )}

          {/* Import management */}
          {imports.length > 0 && (
            <div style={{ marginTop: 16, fontSize: 12, color: 'var(--fg-muted)' }}>
              {imports.map(imp => (
                <div key={imp.id} style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '4px 0' }}>
                  <span>
                    {imp.period_label} · {imp.file_name} · {imp.row_count} lines · imported {new Date(imp.imported_at).toLocaleDateString('en-GB')}
                  </span>
                  <button onClick={() => handleDeleteImport(imp.id)}
                    style={{ fontSize: 11, color: '#ef4444', background: 'none', border: 'none', cursor: 'pointer' }}>
                    Delete
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      <RaiseReviewNote engagementId={engagementId} workpaperRef="trial-balance" />
    </div>
  )
}
