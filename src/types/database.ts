/**
 * Lirva database types — matches 015 + 016 + 017 + 018 schema.
 *
 * In production, generate these automatically with:
 *   npx supabase gen types typescript --project-id <id> > src/types/database.ts
 */

// ---- Enums ----

export type EntityType = 'Company' | 'LLP' | 'Partnership' | 'Sole trader' | 'Fund' | 'LP' | 'Trust' | 'Charity' | 'Other'
export type StakeholderRole = 'Partner' | 'Director' | 'Manager' | 'Senior' | 'Staff' | 'EQCR' | 'Client contact' | 'Other'
export type StakeholderSide = 'Firm' | 'Client'
export type AuditType = 'Statutory' | 'PE fund' | 'Group' | 'AUP' | 'Review' | 'Other'
export type EngagementStatus = 'Setup' | 'Planning' | 'Fieldwork' | 'Review' | 'Completion' | 'Signed off' | 'Archived'
export type EngagementRole = 'Engagement partner' | 'Engagement manager' | 'Senior' | 'Staff' | 'EQCR' | 'Client contact' | 'Other'
export type PhaseStatus = 'Not started' | 'In progress' | 'Blocked' | 'Closed'
export type SprintStatus = 'Open' | 'In progress' | 'Closed'
export type AreaStatus = 'Not started' | 'In progress' | 'Prepared' | 'Under review' | 'Review points raised' | 'Cleared' | 'Signed off'
export type RiskLevel = 'Higher' | 'Lower' | 'Not assessed'
export type ReviewPointStatus = 'Open' | 'Cleared'
export type Priority = 'Low' | 'Normal' | 'High' | 'Critical'
export type FirmRole = 'admin' | 'partner' | 'manager' | 'member'

// 018 enums
export type MaterialityBenchmark = 'Revenue' | 'Gross profit' | 'Profit before tax' | 'Total assets' | 'Net assets' | 'Total expenses' | 'Gross assets' | 'Other'
export type AcceptanceDecision = 'Pending' | 'Accepted' | 'Declined' | 'Referred'
export type AcceptanceCategory = 'Independence' | 'Competence' | 'Ethics' | 'Resources' | 'Risk assessment' | 'Predecessor' | 'Anti-money laundering' | 'Terms of engagement' | 'Other'
export type PlanningMemoStatus = 'Draft' | 'Manager reviewed' | 'Partner approved'
export type AnalyticsStage = 'Planning' | 'Final'
export type MisstatementType = 'Factual' | 'Judgemental' | 'Projected'
export type TCWGCommunicationType = 'Planned scope and timing' | 'Significant findings' | 'Independence' | 'Significant deficiencies' | 'Uncorrected misstatements' | 'Other'
export type TCWGMethod = 'Letter' | 'Meeting' | 'Email' | 'Report' | 'Other'
export type CompletionCategory = 'Subsequent events' | 'Going concern' | 'Written representations' | 'Misstatement evaluation' | 'Stand-back' | 'Related parties' | 'Laws and regulations' | 'Communication with TCWG' | 'Documentation' | 'Report' | 'Other'
export type WorkspaceCategory = 'General' | 'Planning' | 'Fieldwork' | 'Completion' | 'Correspondence' | 'Permanent file' | 'Other'
export type WorkspaceStatus = 'Open' | 'Closed' | 'Archived'
export type DocumentType = 'Workpaper' | 'Memo' | 'Checklist' | 'Correspondence' | 'Confirmation' | 'Schedule' | 'Supporting document' | 'Other'
export type DocumentStatus = 'Draft' | 'Prepared' | 'Under review' | 'Signed off'
export type AcceptanceResponse = 'Yes' | 'No' | 'N/A'
export type CompletionResponse = 'Yes' | 'No' | 'N/A'

// 019 enums
export type Assertion = 'Existence' | 'Completeness' | 'Accuracy' | 'Valuation' | 'Rights & obligations' | 'Presentation' | 'Cut-off' | 'Occurrence'
export type InherentRisk = 'Higher' | 'Lower' | 'Significant'
export type ControlRisk = 'Higher' | 'Lower' | 'Maximum'
export type PlannedResponse = 'Controls reliance' | 'Substantive only' | 'Combined'
export type RiskStatus = 'Identified' | 'Controls designed' | 'Testing planned' | 'Concluded'
export type SamplingMethod = 'Random' | 'Monetary unit' | 'Stratified' | 'Targeted' | 'Haphazard'
export type SamplingPurpose = 'Substantive' | 'Controls' | 'Dual purpose'
export type SampleStatus = 'Draft' | 'Selected' | 'In progress' | 'Completed'
export type SampleItemResult = 'No exception' | 'Exception - misstatement' | 'Exception - deviation' | 'Unable to test'
export type ControlType = 'Preventive' | 'Detective'
export type ControlNature = 'Manual' | 'Automated' | 'IT-dependent manual'
export type ControlFrequency = 'Continuous' | 'Daily' | 'Weekly' | 'Monthly' | 'Quarterly' | 'Semi-annually' | 'Annually' | 'Ad hoc'
export type DesignEffectiveness = 'Effective' | 'Ineffective' | 'Not assessed'
export type TestProcedure = 'Inquiry' | 'Observation' | 'Inspection' | 'Reperformance' | 'Recalculation' | 'Walkthrough' | 'Other'
export type ControlTestConclusion = 'Effective' | 'Ineffective - deviation' | 'Not tested'
export type ControlTestStatus = 'Planned' | 'In progress' | 'Completed' | 'N/A'
export type SubstantiveTestType = 'Test of details' | 'Substantive analytical procedure'
export type SubstantiveConclusion = 'Satisfactory' | 'Unsatisfactory' | 'Further work required'
export type SubstantiveTestStatus = 'Planned' | 'In progress' | 'Completed' | 'N/A'
export type AreaConclusionResult = 'Satisfactory' | 'Satisfactory with reservations' | 'Unsatisfactory' | 'Further work required'

// ---- Row types (015/016/017) ----

export type Entity = {
  id: number
  name: string
  entity_type: EntityType
  jurisdiction: string | null
  regulator: string | null
  year_end_month: number | null
  year_end_day: number | null
  group_parent_id: number | null
  notes: string | null
  created_by: string
  created_at: string
  updated_at: string
}

export type Stakeholder = {
  id: number
  name: string
  email: string | null
  role: StakeholderRole
  side: StakeholderSide
  active: boolean
  created_at: string
}

export type AuditTemplate = {
  id: number
  name: string
  audit_type: AuditType
  description: string | null
  default_sprint_pattern: string | null
  created_by: string
  created_at: string
}

export type DateRule = {
  id: number
  template_id: number
  milestone: string
  working_days_before_report: number | null
  source: 'calculated' | 'form'
  enforcement: 'warn' | 'block'
  min_days_before_report: number | null
  sort: number
}

export type Engagement = {
  id: number
  entity_id: number
  template_id: number
  name: string
  period_end: string
  start_date: string | null
  clearance_date: string | null
  report_date: string
  status: EngagementStatus
  created_by: string
  created_at: string
  updated_at: string
  // Joined fields (optional)
  entity?: Entity
  template?: AuditTemplate
}

export type EngagementStakeholder = {
  engagement_id: number
  stakeholder_id: number
  engagement_role: EngagementRole
  stakeholder?: Stakeholder
}

export type Phase = {
  id: number
  engagement_id: number
  name: string
  planned_start: string | null
  planned_end: string | null
  actual_start: string | null
  actual_end: string | null
  gate_condition: string | null
  is_core: boolean
  sort: number
  status: PhaseStatus
}

export type ReviewSprint = {
  id: number
  engagement_id: number
  phase_id: number | null
  sprint_name: string
  start_date: string
  end_date: string
  status: SprintStatus
  outlook_event_id: string | null
  ics_generated: boolean
  created_at: string
  // Joined
  reviewers?: Stakeholder[]
  review_points?: ReviewPoint[]
}

export type EngagementArea = {
  id: number
  engagement_id: number
  area_code: string
  phase_id: number | null
  risk_level: RiskLevel | null
  preparer_id: number | null
  reviewer_id: number | null
  status: AreaStatus
  due_date: string | null
  preparer_sign_off: string | null
  reviewer_sign_off: string | null
  notes: string | null
  // Joined
  preparer?: Stakeholder
  reviewer?: Stakeholder
}

export type ReviewPoint = {
  id: number
  sprint_id: number | null
  engagement_area_id: number | null
  engagement_id: number
  description: string
  raised_by: number | null
  raised_at: string
  cleared_by: number | null
  cleared_at: string | null
  status: ReviewPointStatus
  priority: Priority
  // Joined
  raised_by_stakeholder?: Stakeholder
}

export type AuditLogEntry = {
  id: number
  table_name: string
  record_id: string
  action: 'INSERT' | 'UPDATE' | 'DELETE'
  changed_by: string | null
  changed_at: string
  old_values: Record<string, unknown> | null
  new_values: Record<string, unknown> | null
}

export type FirmMember = {
  id: number
  user_id: string
  stakeholder_id: number | null
  firm_role: FirmRole
  active: boolean
  created_at: string
}

// ---- Row types (018) ----

export type EngagementMateriality = {
  id: number
  engagement_id: number
  benchmark: MaterialityBenchmark
  benchmark_amount: number
  percentage: number
  overall_materiality: number
  pm_percentage: number
  performance_materiality: number
  trivial_percentage: number
  trivial_threshold: number
  specific_materiality: number | null
  specific_materiality_items: string | null
  rationale: string
  prior_year_overall: number | null
  revised: boolean
  revision_reason: string | null
  prepared_by: number | null
  reviewed_by: number | null
  approved_at: string | null
  created_at: string
  updated_at: string
}

export type LibraryAcceptanceItem = {
  id: number
  category: AcceptanceCategory
  question: string
  isa_ref: string | null
  required: boolean
  sort: number
}

export type EngagementAcceptance = {
  id: number
  engagement_id: number
  decision: AcceptanceDecision
  decision_rationale: string | null
  decided_by: number | null
  decided_at: string | null
  predecessor_firm: string | null
  predecessor_contacted: boolean | null
  predecessor_response: string | null
  engagement_letter_sent: boolean
  engagement_letter_signed: boolean
  engagement_letter_date: string | null
  created_at: string
  updated_at: string
}

export type EngagementAcceptanceResponse = {
  id: number
  engagement_id: number
  item_id: number
  response: AcceptanceResponse | null
  comments: string | null
  responded_by: number | null
  responded_at: string | null
  // Joined
  item?: LibraryAcceptanceItem
}

export type EngagementPlanningMemo = {
  id: number
  engagement_id: number
  overall_strategy: string | null
  key_risks_summary: string | null
  industry_considerations: string | null
  regulatory_considerations: string | null
  group_considerations: string | null
  going_concern_indicators: string | null
  fraud_risk_factors: string | null
  team_and_expertise: string | null
  timing_considerations: string | null
  technology_tools: string | null
  additional_matters: string | null
  status: PlanningMemoStatus
  prepared_by: number | null
  reviewed_by: number | null
  approved_by: number | null
  approved_at: string | null
  created_at: string
  updated_at: string
}

export type EngagementAnalytic = {
  id: number
  engagement_id: number
  area_code: string | null
  metric: string
  current_year: number | null
  prior_year: number | null
  budget: number | null
  industry_benchmark: number | null
  expectation: string
  variance_explanation: string | null
  significant: boolean
  follow_up_action: string | null
  stage: AnalyticsStage
  performed_by: number | null
  performed_at: string | null
  created_at: string
}

export type EngagementMisstatement = {
  id: number
  engagement_id: number
  area_code: string | null
  misstatement_type: MisstatementType
  description: string
  amount_dr: number
  amount_cr: number
  net_impact: number
  tax_effect: number
  corrected: boolean
  corrected_at: string | null
  management_response: string | null
  raised_by: number | null
  raised_at: string
  created_at: string
}

export type MisstatementSummary = {
  engagement_id: number
  total_misstatements: number
  uncorrected_count: number
  uncorrected_total: number
  corrected_total: number
  overall_materiality: number | null
  performance_materiality: number | null
  trivial_threshold: number | null
  uncorrected_pct_of_materiality: number | null
  exceeds_materiality: boolean
}

export type EngagementTCWG = {
  id: number
  engagement_id: number
  communication_type: TCWGCommunicationType
  subject: string
  details: string | null
  method: TCWGMethod
  communicated_to: string
  communicated_by: number | null
  communicated_at: string
  response_received: boolean
  response_summary: string | null
  response_date: string | null
  created_at: string
}

export type LibraryCompletionItem = {
  id: number
  category: CompletionCategory
  question: string
  isa_ref: string | null
  required: boolean
  blocks_signoff: boolean
  sort: number
}

export type EngagementCompletionResponse = {
  id: number
  engagement_id: number
  item_id: number
  response: CompletionResponse | null
  comments: string | null
  responded_by: number | null
  responded_at: string | null
  // Joined
  item?: LibraryCompletionItem
}

export type EngagementWorkspace = {
  id: number
  engagement_id: number
  name: string
  description: string | null
  workspace_code: string | null
  category: WorkspaceCategory
  sort: number
  status: WorkspaceStatus
  created_by: number | null
  created_at: string
  updated_at: string
}

export type WorkspaceDocument = {
  id: number
  workspace_id: number
  engagement_id: number
  title: string
  document_type: DocumentType
  content: string | null
  file_reference: string | null
  status: DocumentStatus
  preparer_id: number | null
  reviewer_id: number | null
  preparer_sign_off: string | null
  reviewer_sign_off: string | null
  created_at: string
  updated_at: string
}

// ---- Row types (019 — Testing engine) ----

export type EngagementRisk = {
  id: number
  engagement_id: number
  area_code: string
  assertion: Assertion
  risk_description: string
  fraud_risk: boolean
  inherent_risk: InherentRisk
  control_risk: ControlRisk
  planned_response: PlannedResponse
  status: RiskStatus
  created_by: number | null
  created_at: string
  updated_at: string
}

// ---- Library risk register types (015 — assertion-driven schema) ----

export type RiskClassification = 'Higher' | 'Lower' | 'NROMM'

export type LibraryRisk = {
  id: string            // e.g. 'CSH.R1', 'REV.R3'
  area_code: string
  title: string
  assertions: string    // comma-separated assertion labels
  body: string
  fraud_flag: boolean
  sort: number
  inherent_risk_factors: string | null
  risk_classification: RiskClassification
  significant: boolean
}

export type EngagementRiskOverride = {
  id: number
  engagement_id: number
  risk_id: string
  original_classification: RiskClassification
  original_significant: boolean
  override_classification: RiskClassification
  override_significant: boolean
  rationale: string
  overridden_by: string
  overridden_at: string
}

export type EngagementExclusion = {
  id: number
  engagement_id: number
  item_type: 'risk' | 'procedure'
  item_id: string
  rationale: string
  excluded_by: string
  excluded_at: string
}

export type EngagementCustomRisk = {
  id: number
  engagement_id: number
  custom_risk_id: string
  area_code: string | null
  title: string
  assertions: string | null
  inherent_risk_factors: string | null
  risk_classification: RiskClassification
  significant: boolean
  fraud_flag: boolean
  body: string
  rationale: string
  created_by: string
  created_at: string
}

/** ISA 315R assertion definition (normalised) */
export type AssertionDef = {
  code: string        // e.g. 'EX', 'CO_B', 'AC'
  name: string        // e.g. 'Existence'
  category: 'BS' | 'IS' | 'PD'
  description: string | null
  sort: number
}

/** Risk-assertion mapping from junction table */
export type RiskAssertion = {
  id: number
  risk_id: string
  assertion_code: string
}

/** Per-engagement assertion override */
export type EngagementRiskAssertion = {
  id: number
  engagement_id: number
  risk_id: string
  assertion_code: string
  action: 'add' | 'remove'
  rationale: string | null
  modified_by: string
  modified_at: string
}

/** Merged risk for display — library risk with overrides applied, or custom risk */
export type MergedRisk = {
  risk_id: string
  area_code: string
  title: string
  assertions: string
  assertion_codes: string[]       // normalised assertion codes from junction table
  body: string
  fraud_flag: boolean
  inherent_risk_factors: string | null
  effective_classification: RiskClassification
  effective_significant: boolean
  source: 'library' | 'custom'
  override_rationale: string | null
  excluded: boolean
  exclusion_rationale: string | null
}

export type EngagementSample = {
  id: number
  engagement_id: number
  area_code: string
  risk_id: number | null
  population_description: string
  population_size: number
  population_value: number | null
  sampling_method: SamplingMethod
  confidence_level: number | null
  expected_error_rate: number | null
  tolerable_misstatement: number | null
  tolerable_deviation_rate: number | null
  calculated_sample_size: number
  actual_sample_size: number | null
  seed: number | null
  rationale: string | null
  purpose: SamplingPurpose
  status: SampleStatus
  created_by: number | null
  created_at: string
  updated_at: string
}

export type SampleItem = {
  id: number
  sample_id: number
  sequence: number
  item_reference: string
  item_description: string | null
  item_value: number | null
  stratum: string | null
  tested: boolean
  result: SampleItemResult | null
  exception_detail: string | null
  misstatement_amount: number | null
  created_at: string
}

export type EngagementControl = {
  id: number
  engagement_id: number
  area_code: string
  risk_id: number | null
  control_ref: string | null
  control_description: string
  control_objective: string | null
  control_type: ControlType
  nature: ControlNature
  frequency: ControlFrequency
  relevant_assertions: string[] | null
  design_effective: DesignEffectiveness
  implementation_effective: DesignEffectiveness
  notes: string | null
  created_by: number | null
  created_at: string
  updated_at: string
}

export type ControlTest = {
  id: number
  control_id: number
  engagement_id: number
  test_procedure: TestProcedure
  test_description: string
  planned_sample_size: number | null
  sample_id: number | null
  tested_by: number | null
  tested_at: string | null
  items_tested: number | null
  deviations_found: number | null
  deviation_rate: number | null
  tolerable_deviation_rate: number | null
  conclusion: ControlTestConclusion | null
  conclusion_rationale: string | null
  status: ControlTestStatus
  created_at: string
  updated_at: string
}

export type SubstantiveTest = {
  id: number
  engagement_id: number
  area_code: string
  risk_id: number | null
  test_type: SubstantiveTestType
  objective: string
  procedure_description: string
  assertions_covered: string[] | null
  sample_id: number | null
  tested_by: number | null
  tested_at: string | null
  items_tested: number | null
  exceptions_found: number | null
  exception_details: string | null
  misstatement_amount: number | null
  linked_misstatement_id: number | null
  conclusion: SubstantiveConclusion | null
  conclusion_rationale: string | null
  status: SubstantiveTestStatus
  created_at: string
  updated_at: string
}

export type AreaConclusion = {
  id: number
  engagement_id: number
  area_code: string
  controls_reliance_conclusion: string | null
  substantive_conclusion: string | null
  unadjusted_misstatements: number | null
  tolerable_misstatement: number | null
  sufficient_evidence: boolean | null
  overall_conclusion: AreaConclusionResult | null
  concluded_by: number | null
  concluded_at: string | null
  reviewed_by: number | null
  reviewer_sign_off: string | null
  created_at: string
  updated_at: string
}

// ---- Row types (020 — Evidence attachments) ----

export type EvidenceAttachment = {
  id: number
  engagement_id: number
  source_table: string
  source_id: number
  file_name: string
  file_path: string
  file_size: number | null
  mime_type: string | null
  uploaded_by: string
  uploaded_at: string
  notes: string | null
}

// ---- Utility: make fields that accept null optional for Insert types ----
// In Postgres, nullable columns default to NULL so they needn't be supplied on INSERT.
type NullableOptional<T> = {
  [K in keyof T as null extends T[K] ? never : K]: T[K]
} & {
  [K in keyof T as null extends T[K] ? K : never]?: T[K]
}

// ---- DB-only row types (no joined/virtual fields) ----
// Supabase's type system requires Row types to contain only actual DB columns.
// The full interfaces above (with optional joined fields) are for component use.

type EngagementRow = Omit<Engagement, 'entity' | 'template'>
type EngagementStakeholderRow = Omit<EngagementStakeholder, 'stakeholder'>
type ReviewSprintRow = Omit<ReviewSprint, 'reviewers' | 'review_points'>
type EngagementAreaRow = Omit<EngagementArea, 'preparer' | 'reviewer'>
type ReviewPointRow = Omit<ReviewPoint, 'raised_by_stakeholder'>
type AcceptanceResponseRow = Omit<EngagementAcceptanceResponse, 'item'>
type CompletionResponseRow = Omit<EngagementCompletionResponse, 'item'>

// ---- Supabase Database interface ----

// Helper: Supabase v2 requires Relationships[] on every table/view definition
type R = { Relationships: [] }

export interface Database {
  public: {
    Tables: {
      entities: R & { Row: Entity; Insert: NullableOptional<Omit<Entity, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<Entity, 'id'>> }
      stakeholders: R & { Row: Stakeholder; Insert: NullableOptional<Omit<Stakeholder, 'id' | 'created_at'>>; Update: Partial<Omit<Stakeholder, 'id'>> }
      audit_templates: R & { Row: AuditTemplate; Insert: NullableOptional<Omit<AuditTemplate, 'id' | 'created_at'>>; Update: Partial<Omit<AuditTemplate, 'id'>> }
      date_rules: R & { Row: DateRule; Insert: NullableOptional<Omit<DateRule, 'id'>>; Update: Partial<Omit<DateRule, 'id'>> }
      engagements: R & { Row: EngagementRow; Insert: NullableOptional<Omit<EngagementRow, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementRow, 'id'>> }
      engagement_stakeholders: R & { Row: EngagementStakeholderRow; Insert: EngagementStakeholderRow; Update: Partial<EngagementStakeholderRow> }
      phases: R & { Row: Phase; Insert: NullableOptional<Omit<Phase, 'id'>>; Update: Partial<Omit<Phase, 'id'>> }
      review_sprints: R & { Row: ReviewSprintRow; Insert: NullableOptional<Omit<ReviewSprintRow, 'id' | 'created_at'>>; Update: Partial<Omit<ReviewSprintRow, 'id'>> }
      sprint_reviewers: R & { Row: { sprint_id: number; stakeholder_id: number }; Insert: { sprint_id: number; stakeholder_id: number }; Update: never }
      engagement_areas: R & { Row: EngagementAreaRow; Insert: NullableOptional<Omit<EngagementAreaRow, 'id'>>; Update: Partial<Omit<EngagementAreaRow, 'id'>> }
      review_points: R & { Row: ReviewPointRow; Insert: NullableOptional<Omit<ReviewPointRow, 'id' | 'raised_at'>>; Update: Partial<Omit<ReviewPointRow, 'id'>> }
      audit_log: R & { Row: AuditLogEntry; Insert: never; Update: never }
      firm_members: R & { Row: FirmMember; Insert: NullableOptional<Omit<FirmMember, 'id' | 'created_at'>>; Update: Partial<Omit<FirmMember, 'id'>> }
      // 018 tables (revised/net_impact/corrected/response_received/ics_generated have DB defaults so are also omitted from Insert)
      engagement_materiality: R & { Row: EngagementMateriality; Insert: NullableOptional<Omit<EngagementMateriality, 'id' | 'created_at' | 'updated_at' | 'revised'>>; Update: Partial<Omit<EngagementMateriality, 'id'>> }
      library_acceptance_items: R & { Row: LibraryAcceptanceItem; Insert: NullableOptional<Omit<LibraryAcceptanceItem, 'id'>>; Update: Partial<Omit<LibraryAcceptanceItem, 'id'>> }
      engagement_acceptance: R & { Row: EngagementAcceptance; Insert: NullableOptional<Omit<EngagementAcceptance, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementAcceptance, 'id'>> }
      engagement_acceptance_responses: R & { Row: AcceptanceResponseRow; Insert: NullableOptional<Omit<AcceptanceResponseRow, 'id'>>; Update: Partial<Omit<AcceptanceResponseRow, 'id'>> }
      engagement_planning_memo: R & { Row: EngagementPlanningMemo; Insert: NullableOptional<Omit<EngagementPlanningMemo, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementPlanningMemo, 'id'>> }
      engagement_analytics: R & { Row: EngagementAnalytic; Insert: NullableOptional<Omit<EngagementAnalytic, 'id' | 'created_at'>>; Update: Partial<Omit<EngagementAnalytic, 'id'>> }
      engagement_misstatements: R & { Row: EngagementMisstatement; Insert: NullableOptional<Omit<EngagementMisstatement, 'id' | 'created_at' | 'raised_at' | 'net_impact'>>; Update: Partial<Omit<EngagementMisstatement, 'id'>> }
      engagement_tcwg: R & { Row: EngagementTCWG; Insert: NullableOptional<Omit<EngagementTCWG, 'id' | 'created_at'>>; Update: Partial<Omit<EngagementTCWG, 'id'>> }
      library_completion_items: R & { Row: LibraryCompletionItem; Insert: NullableOptional<Omit<LibraryCompletionItem, 'id'>>; Update: Partial<Omit<LibraryCompletionItem, 'id'>> }
      engagement_completion: R & { Row: CompletionResponseRow; Insert: NullableOptional<Omit<CompletionResponseRow, 'id'>>; Update: Partial<Omit<CompletionResponseRow, 'id'>> }
      engagement_workspaces: R & { Row: EngagementWorkspace; Insert: NullableOptional<Omit<EngagementWorkspace, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementWorkspace, 'id'>> }
      workspace_documents: R & { Row: WorkspaceDocument; Insert: NullableOptional<Omit<WorkspaceDocument, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<WorkspaceDocument, 'id'>> }
      // 015 tables (library-driven risk register)
      library_risks: R & { Row: LibraryRisk; Insert: NullableOptional<LibraryRisk>; Update: Partial<LibraryRisk> }
      engagement_risk_overrides: R & { Row: EngagementRiskOverride; Insert: NullableOptional<Omit<EngagementRiskOverride, 'id' | 'overridden_at'>>; Update: Partial<Omit<EngagementRiskOverride, 'id'>> }
      engagement_exclusions: R & { Row: EngagementExclusion; Insert: NullableOptional<Omit<EngagementExclusion, 'id' | 'excluded_at'>>; Update: Partial<Omit<EngagementExclusion, 'id'>> }
      engagement_custom_risks: R & { Row: EngagementCustomRisk; Insert: NullableOptional<Omit<EngagementCustomRisk, 'id' | 'created_at'>>; Update: Partial<Omit<EngagementCustomRisk, 'id'>> }
      // 019 tables (testing engine)
      engagement_risks: R & { Row: EngagementRisk; Insert: NullableOptional<Omit<EngagementRisk, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementRisk, 'id'>> }
      engagement_samples: R & { Row: EngagementSample; Insert: NullableOptional<Omit<EngagementSample, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementSample, 'id'>> }
      sample_items: R & { Row: SampleItem; Insert: NullableOptional<Omit<SampleItem, 'id' | 'created_at'>>; Update: Partial<Omit<SampleItem, 'id'>> }
      engagement_controls: R & { Row: EngagementControl; Insert: NullableOptional<Omit<EngagementControl, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<EngagementControl, 'id'>> }
      control_tests: R & { Row: ControlTest; Insert: NullableOptional<Omit<ControlTest, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<ControlTest, 'id'>> }
      substantive_tests: R & { Row: SubstantiveTest; Insert: NullableOptional<Omit<SubstantiveTest, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<SubstantiveTest, 'id'>> }
      area_conclusions: R & { Row: AreaConclusion; Insert: NullableOptional<Omit<AreaConclusion, 'id' | 'created_at' | 'updated_at'>>; Update: Partial<Omit<AreaConclusion, 'id'>> }
      // 020 tables (evidence attachments)
      evidence_attachments: R & { Row: EvidenceAttachment; Insert: NullableOptional<Omit<EvidenceAttachment, 'id' | 'uploaded_at'>>; Update: Partial<Omit<EvidenceAttachment, 'id'>> }
    }
    Views: {
      v_misstatement_summary: R & { Row: MisstatementSummary }
    }
    Functions: {
      is_firm_member: { Args: Record<string, never>; Returns: boolean }
      current_firm_role: { Args: Record<string, never>; Returns: string }
      current_stakeholder_id: { Args: Record<string, never>; Returns: number }
      set_current_user_context: { Args: Record<string, never>; Returns: void }
      fn_calculate_milestones: { Args: { p_engagement_id: number }; Returns: { milestone: string; calculated_date: string; source: string; enforcement: string; min_gap_met: boolean }[] }
      fn_populate_phases: { Args: { p_engagement_id: number }; Returns: number }
      fn_mus_sample_size: { Args: { p_population_value: number; p_tolerable_misstatement: number; p_confidence_level?: number; p_expected_errors?: number }; Returns: number }
      fn_attribute_sample_size: { Args: { p_confidence_level?: number; p_tolerable_deviation?: number; p_expected_deviation?: number }; Returns: number }
    }
  }
}
