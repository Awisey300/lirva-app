/**
 * Shared audit area and assertion constants used across all testing/risk tabs.
 * Single source of truth — update here when areas or assertions change.
 */

export const AREA_NAMES: Record<string, string> = {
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

export const ENTITY_AREAS = new Set(['EST', 'FX', 'GCN', 'GRP', 'FRP', 'RPR', 'LIT'])

export type RiskCategory = 'account' | 'entity'

export function getAreaCategory(areaCode: string): RiskCategory {
  return ENTITY_AREAS.has(areaCode) ? 'entity' : 'account'
}

// ISA 315R assertion definitions — normalised codes
export const ASSERTION_DEFS: { code: string; label: string; category: 'BS' | 'IS' | 'PD' }[] = [
  // Balance sheet
  { code: 'EX',   label: 'Existence',       category: 'BS' },
  { code: 'RO',   label: 'Rights & Oblig.', category: 'BS' },
  { code: 'CO_B', label: 'Completeness',    category: 'BS' },
  { code: 'VA',   label: 'Valuation',       category: 'BS' },
  // Income statement (transactions)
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

export const CATEGORY_LABELS: Record<string, string> = { BS: 'Balance sheet', IS: 'Transactions', PD: 'Disclosure' }
export const CATEGORY_COLORS: Record<string, string> = { BS: '#8b5cf6', IS: '#3b82f6', PD: '#10b981' }
