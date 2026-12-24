-- ============================================================================
-- 018_planning_completion.sql
-- Lirva: Planning Documentation & Completion Module
-- Author: Adegoke Ayoola ACA · December 2026
-- Builds on: 015_sql_migration.sql, 016_engagement_planning.sql, 017_rls_policies.sql
--
-- Purpose: Fill the ISA-critical gaps identified in the CaseWare coverage
--          analysis. Without these tables the audit file is not ISA-compliant.
--
--   Phase 1 critical (ISA requirement):
--     - Materiality (ISA 320)
--     - Acceptance & continuance (ISA 220)
--     - Audit strategy & planning memo (ISA 300)
--     - Misstatement schedule (ISA 450)
--     - Completion checklist & sign-off gates (ISA 700)
--
--   Phase 1 practical (OMT necessity):
--     - Preliminary analytical procedures (ISA 520)
--     - TCWG communications log (ISA 260)
--     - Custom workspaces (practitioner-created working paper containers)
--
-- Convention: Dollar-quoting, UPSERT-safe, consistent with 015/016.
-- Migration: ALTER/CREATE IF NOT EXISTS — safe to re-run.
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: MATERIALITY (ISA 320)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1.1 Engagement materiality
-- Stores the materiality calculation for each engagement.
-- ISA 320 requires: overall materiality, performance materiality (PM),
-- and the threshold for clearly trivial misstatements.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_materiality (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- The benchmark and calculation
  benchmark         TEXT NOT NULL CHECK (benchmark IN (
    'Revenue', 'Gross profit', 'Profit before tax', 'Total assets',
    'Net assets', 'Total expenses', 'Gross assets', 'Other'
  )),
  benchmark_amount  NUMERIC NOT NULL,            -- the benchmark figure
  percentage        NUMERIC NOT NULL,            -- e.g. 5.0 for 5%
  overall_materiality NUMERIC NOT NULL,          -- benchmark × percentage

  -- Performance materiality (usually 50–75% of overall)
  pm_percentage     NUMERIC NOT NULL DEFAULT 75, -- % of overall materiality
  performance_materiality NUMERIC NOT NULL,      -- calculated PM

  -- Trivial threshold (usually 5% of overall, sometimes lower)
  trivial_percentage NUMERIC NOT NULL DEFAULT 5, -- % of overall materiality
  trivial_threshold NUMERIC NOT NULL,            -- below this = clearly trivial

  -- Specific materiality (ISA 320.A11 — for particular items)
  specific_materiality NUMERIC,                  -- NULL = not applicable
  specific_materiality_items TEXT,               -- what it applies to

  -- Rationale and judgement
  rationale         TEXT NOT NULL,                -- why this benchmark/percentage
  prior_year_overall NUMERIC,                    -- last year's materiality
  revised           BOOLEAN NOT NULL DEFAULT false, -- set true if revised during audit
  revision_reason   TEXT,

  -- Approval
  prepared_by       INTEGER REFERENCES stakeholders (id),
  reviewed_by       INTEGER REFERENCES stakeholders (id),
  approved_at       TIMESTAMPTZ,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id)
);

COMMENT ON TABLE engagement_materiality IS
  'ISA 320 materiality calculation. One record per engagement storing overall '
  'materiality, performance materiality, trivial threshold, and the benchmark '
  'basis with rationale. Revision tracking built in.';


-- ============================================================================
-- PART 2: ACCEPTANCE & CONTINUANCE (ISA 220 / ISQM 1)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 2.1 Library of acceptance checklist items (firm-wide)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS library_acceptance_items (
  id                SERIAL PRIMARY KEY,
  category          TEXT NOT NULL CHECK (category IN (
    'Independence', 'Competence', 'Ethics', 'Resources',
    'Risk assessment', 'Predecessor', 'Anti-money laundering',
    'Terms of engagement', 'Other'
  )),
  question          TEXT NOT NULL,
  isa_ref           TEXT,                        -- e.g. 'ISA 220.21', 'ISQM 1.30'
  required          BOOLEAN NOT NULL DEFAULT true, -- must answer before proceeding
  sort              INTEGER NOT NULL DEFAULT 0,
  UNIQUE (question)
);

COMMENT ON TABLE library_acceptance_items IS
  'Firm-wide acceptance & continuance checklist items. Each engagement gets '
  'a copy via engagement_acceptance_responses.';

-- ---------------------------------------------------------------------------
-- 2.2 Engagement-level responses
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_acceptance (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- Overall decision
  decision          TEXT NOT NULL DEFAULT 'Pending' CHECK (decision IN (
    'Pending', 'Accepted', 'Declined', 'Referred'
  )),
  decision_rationale TEXT,
  decided_by        INTEGER REFERENCES stakeholders (id),
  decided_at        TIMESTAMPTZ,

  -- Predecessor auditor
  predecessor_firm  TEXT,
  predecessor_contacted BOOLEAN,
  predecessor_response TEXT,

  -- Engagement letter
  engagement_letter_sent BOOLEAN NOT NULL DEFAULT false,
  engagement_letter_signed BOOLEAN NOT NULL DEFAULT false,
  engagement_letter_date DATE,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id)
);

CREATE TABLE IF NOT EXISTS engagement_acceptance_responses (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  item_id           INTEGER NOT NULL REFERENCES library_acceptance_items (id),
  response          TEXT CHECK (response IN ('Yes', 'No', 'N/A')),
  comments          TEXT,
  responded_by      INTEGER REFERENCES stakeholders (id),
  responded_at      TIMESTAMPTZ,
  UNIQUE (engagement_id, item_id)
);

COMMENT ON TABLE engagement_acceptance IS
  'ISA 220 / ISQM 1 acceptance & continuance decision per engagement. '
  'Gates the engagement — cannot move from Setup to Planning until decision = Accepted.';


-- ---------------------------------------------------------------------------
-- 2.3 Gate: engagement cannot move to Planning until acceptance is complete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_acceptance_gate()
RETURNS TRIGGER AS $$
DECLARE
  v_decision TEXT;
  v_unanswered INTEGER;
BEGIN
  -- Only check when moving INTO Planning from Setup
  IF NEW.status = 'Planning' AND OLD.status = 'Setup' THEN
    -- Check acceptance decision
    SELECT decision INTO v_decision
    FROM engagement_acceptance
    WHERE engagement_id = NEW.id;

    IF v_decision IS NULL OR v_decision != 'Accepted' THEN
      RAISE EXCEPTION 'Cannot move to Planning — acceptance & continuance decision is % (must be Accepted)',
        COALESCE(v_decision, 'not yet recorded');
    END IF;

    -- Check all required items are answered
    SELECT COUNT(*) INTO v_unanswered
    FROM library_acceptance_items lai
    LEFT JOIN engagement_acceptance_responses ear
      ON ear.item_id = lai.id AND ear.engagement_id = NEW.id
    WHERE lai.required = true
      AND (ear.response IS NULL);

    IF v_unanswered > 0 THEN
      RAISE EXCEPTION 'Cannot move to Planning — % required acceptance item(s) unanswered',
        v_unanswered;
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_acceptance_gate ON engagements;
CREATE TRIGGER trg_acceptance_gate
  BEFORE UPDATE ON engagements
  FOR EACH ROW
  EXECUTE FUNCTION fn_acceptance_gate();


-- ============================================================================
-- PART 3: AUDIT STRATEGY & PLANNING MEMO (ISA 300)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- A structured planning memo that pulls from data already in the system.
-- The narrative fields let the partner/manager document their judgements.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_planning_memo (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- ISA 300.7 — Overall audit strategy
  overall_strategy  TEXT,                        -- narrative: approach, scope, timing

  -- Key judgements
  key_risks_summary TEXT,                        -- summary of significant/higher risks
  industry_considerations TEXT,                  -- sector-specific matters
  regulatory_considerations TEXT,                -- regulator-specific requirements
  group_considerations TEXT,                     -- component auditors, consolidation
  going_concern_indicators TEXT,                 -- GCN indicators at planning stage
  fraud_risk_factors TEXT,                       -- ISA 240 fraud risk indicators

  -- Resource and timing
  team_and_expertise TEXT,                       -- specialist needs, team capabilities
  timing_considerations TEXT,                    -- interim vs final, year-end attendance
  technology_tools TEXT,                         -- data analytics, CAATs planned

  -- ISA 300.A14 — additional matters
  additional_matters TEXT,

  -- Approval
  status            TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN (
    'Draft', 'Manager reviewed', 'Partner approved'
  )),
  prepared_by       INTEGER REFERENCES stakeholders (id),
  reviewed_by       INTEGER REFERENCES stakeholders (id),
  approved_by       INTEGER REFERENCES stakeholders (id),
  approved_at       TIMESTAMPTZ,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id)
);

COMMENT ON TABLE engagement_planning_memo IS
  'ISA 300 audit strategy and planning memorandum. Structured form that pulls '
  'from existing engagement data and lets the engagement team document key '
  'planning judgements. Requires partner approval.';


-- ============================================================================
-- PART 4: PRELIMINARY ANALYTICAL PROCEDURES (ISA 520)
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_analytics (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT,                        -- NULL = entity-level, else area-specific

  -- The analytical procedure
  metric            TEXT NOT NULL,               -- e.g. 'Revenue growth %', 'Current ratio'
  current_year      NUMERIC,                     -- current period figure
  prior_year        NUMERIC,                     -- prior period figure
  budget            NUMERIC,                     -- budget/forecast figure (if available)
  industry_benchmark NUMERIC,                    -- industry comparator (if available)

  -- Expectation and evaluation
  expectation       TEXT NOT NULL,               -- what the auditor expected and why
  variance_explanation TEXT,                      -- explanation of significant differences
  significant       BOOLEAN NOT NULL DEFAULT false, -- flags items needing further investigation
  follow_up_action  TEXT,                        -- what further work is planned

  stage             TEXT NOT NULL DEFAULT 'Planning' CHECK (stage IN (
    'Planning', 'Final'                          -- ISA 520 requires at both stages
  )),

  performed_by      INTEGER REFERENCES stakeholders (id),
  performed_at      TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_analytics_engagement
  ON engagement_analytics (engagement_id);

COMMENT ON TABLE engagement_analytics IS
  'ISA 520 analytical procedures at planning and final stages. Each row is one '
  'ratio/metric with the auditor''s expectation and variance explanation.';


-- ============================================================================
-- PART 5: MISSTATEMENT SCHEDULE (ISA 450)
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_misstatements (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT,                        -- which audit area, NULL = general

  -- Classification
  misstatement_type TEXT NOT NULL CHECK (misstatement_type IN (
    'Factual', 'Judgemental', 'Projected'
  )),
  description       TEXT NOT NULL,

  -- Amounts (dr/cr convention — positive = dr, negative = cr)
  amount_dr         NUMERIC NOT NULL DEFAULT 0,  -- debit impact
  amount_cr         NUMERIC NOT NULL DEFAULT 0,  -- credit impact
  net_impact        NUMERIC GENERATED ALWAYS AS (amount_dr - amount_cr) STORED,

  -- Tax effect
  tax_effect        NUMERIC DEFAULT 0,

  -- Resolution
  corrected         BOOLEAN NOT NULL DEFAULT false,
  corrected_at      TIMESTAMPTZ,
  management_response TEXT,                      -- why management won't correct (if uncorrected)

  -- Linkage
  raised_by         INTEGER REFERENCES stakeholders (id),
  raised_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_misstatements_engagement
  ON engagement_misstatements (engagement_id);

COMMENT ON TABLE engagement_misstatements IS
  'ISA 450 misstatement schedule. Tracks factual, judgemental and projected '
  'misstatements with amounts and correction status. The completion checklist '
  'evaluates aggregate uncorrected misstatements against materiality.';

-- ---------------------------------------------------------------------------
-- 5.1 Misstatement summary view — aggregates for the completion evaluation
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_misstatement_summary AS
SELECT
  m.engagement_id,
  COUNT(m.id) AS total_misstatements,
  COUNT(m.id) FILTER (WHERE m.corrected = false) AS uncorrected_count,
  COALESCE(SUM(ABS(m.net_impact)) FILTER (WHERE m.corrected = false), 0) AS uncorrected_total,
  COALESCE(SUM(ABS(m.net_impact)) FILTER (WHERE m.corrected = true), 0) AS corrected_total,
  mat.overall_materiality,
  mat.performance_materiality,
  mat.trivial_threshold,
  CASE
    WHEN mat.overall_materiality IS NOT NULL AND mat.overall_materiality > 0 THEN
      ROUND(100.0 * COALESCE(SUM(ABS(m.net_impact)) FILTER (WHERE m.corrected = false), 0)
        / mat.overall_materiality, 1)
    ELSE NULL
  END AS uncorrected_pct_of_materiality,
  CASE
    WHEN mat.overall_materiality IS NOT NULL
      AND COALESCE(SUM(ABS(m.net_impact)) FILTER (WHERE m.corrected = false), 0) > mat.overall_materiality
    THEN true
    ELSE false
  END AS exceeds_materiality
FROM engagement_misstatements m
LEFT JOIN engagement_materiality mat ON mat.engagement_id = m.engagement_id
GROUP BY m.engagement_id, mat.overall_materiality, mat.performance_materiality, mat.trivial_threshold;


-- ============================================================================
-- PART 6: TCWG COMMUNICATIONS (ISA 260)
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_tcwg (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- What was communicated
  communication_type TEXT NOT NULL CHECK (communication_type IN (
    'Planned scope and timing', 'Significant findings',
    'Independence', 'Significant deficiencies',
    'Uncorrected misstatements', 'Other'
  )),
  subject           TEXT NOT NULL,               -- brief description
  details           TEXT,                        -- full narrative

  -- How and when
  method            TEXT NOT NULL CHECK (method IN (
    'Letter', 'Meeting', 'Email', 'Report', 'Other'
  )),
  communicated_to   TEXT NOT NULL,               -- name/role of recipient
  communicated_by   INTEGER REFERENCES stakeholders (id),
  communicated_at   DATE NOT NULL,

  -- Response
  response_received BOOLEAN NOT NULL DEFAULT false,
  response_summary  TEXT,
  response_date     DATE,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_tcwg_engagement
  ON engagement_tcwg (engagement_id);

COMMENT ON TABLE engagement_tcwg IS
  'ISA 260 communications with those charged with governance. Tracks what '
  'was communicated, when, to whom, by what method, and any response.';


-- ============================================================================
-- PART 7: COMPLETION CHECKLIST (ISA 700/720)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 7.1 Library of completion checklist items (firm-wide)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS library_completion_items (
  id                SERIAL PRIMARY KEY,
  category          TEXT NOT NULL CHECK (category IN (
    'Subsequent events', 'Going concern', 'Written representations',
    'Misstatement evaluation', 'Stand-back', 'Related parties',
    'Laws and regulations', 'Communication with TCWG',
    'Documentation', 'Report', 'Other'
  )),
  question          TEXT NOT NULL,
  isa_ref           TEXT,                        -- e.g. 'ISA 560.10', 'ISA 580.9'
  required          BOOLEAN NOT NULL DEFAULT true,
  blocks_signoff    BOOLEAN NOT NULL DEFAULT false, -- if true, must be Yes before sign-off
  sort              INTEGER NOT NULL DEFAULT 0,
  UNIQUE (question)
);

COMMENT ON TABLE library_completion_items IS
  'Firm-wide completion checklist items. Required items gate engagement sign-off.';

-- ---------------------------------------------------------------------------
-- 7.2 Engagement-level completion responses
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_completion (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  item_id           INTEGER NOT NULL REFERENCES library_completion_items (id),
  response          TEXT CHECK (response IN ('Yes', 'No', 'N/A')),
  comments          TEXT,
  responded_by      INTEGER REFERENCES stakeholders (id),
  responded_at      TIMESTAMPTZ,
  UNIQUE (engagement_id, item_id)
);

-- ---------------------------------------------------------------------------
-- 7.3 Strengthen the existing completion gate
-- Cannot sign off unless:
--   1. EQCR phase is closed (existing from 016)
--   2. All blocking completion items are answered 'Yes'
--   3. Uncorrected misstatements don't exceed materiality
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_completion_gate()
RETURNS TRIGGER AS $$
DECLARE
  v_eqcr_status TEXT;
  v_unanswered INTEGER;
  v_exceeds BOOLEAN;
BEGIN
  IF NEW.status = 'Signed off' AND (OLD.status IS NULL OR OLD.status != 'Signed off') THEN

    -- Check 1: EQCR phase (carried forward from 016)
    SELECT p.status INTO v_eqcr_status
    FROM phases p
    WHERE p.engagement_id = NEW.id AND LOWER(p.name) LIKE '%eqcr%'
    LIMIT 1;

    IF v_eqcr_status IS NOT NULL AND v_eqcr_status != 'Closed' THEN
      RAISE EXCEPTION 'Cannot sign off — EQCR phase is not closed';
    END IF;

    -- Check 2: Blocking completion items
    SELECT COUNT(*) INTO v_unanswered
    FROM library_completion_items lci
    LEFT JOIN engagement_completion ec
      ON ec.item_id = lci.id AND ec.engagement_id = NEW.id
    WHERE lci.blocks_signoff = true
      AND (ec.response IS NULL OR ec.response != 'Yes');

    IF v_unanswered > 0 THEN
      RAISE EXCEPTION 'Cannot sign off — % required completion item(s) not confirmed',
        v_unanswered;
    END IF;

    -- Check 3: Uncorrected misstatements vs materiality
    SELECT exceeds_materiality INTO v_exceeds
    FROM v_misstatement_summary
    WHERE engagement_id = NEW.id;

    IF v_exceeds = true THEN
      RAISE EXCEPTION 'Cannot sign off — uncorrected misstatements exceed overall materiality. '
        'Obtain management correction or modify the audit opinion.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Replace the existing trigger
DROP TRIGGER IF EXISTS trg_completion_gate ON engagements;
CREATE TRIGGER trg_completion_gate
  BEFORE UPDATE ON engagements
  FOR EACH ROW
  EXECUTE FUNCTION fn_completion_gate();


-- ============================================================================
-- PART 8: CUSTOM WORKSPACES (practitioner-created working paper containers)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 8.1 Workspaces — user-created containers for working papers that don't
--     fit the standard 18-area structure
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_workspaces (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  name              TEXT NOT NULL,               -- e.g. 'Bank confirmations', 'Tax computations'
  description       TEXT,
  workspace_code    TEXT,                        -- optional short code, e.g. 'BCONF'
  category          TEXT NOT NULL DEFAULT 'General' CHECK (category IN (
    'General', 'Planning', 'Fieldwork', 'Completion',
    'Correspondence', 'Permanent file', 'Other'
  )),
  sort              INTEGER NOT NULL DEFAULT 0,
  status            TEXT NOT NULL DEFAULT 'Open' CHECK (status IN (
    'Open', 'Closed', 'Archived'
  )),
  created_by        INTEGER REFERENCES stakeholders (id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id, name)
);

CREATE INDEX IF NOT EXISTS idx_workspaces_engagement
  ON engagement_workspaces (engagement_id);

COMMENT ON TABLE engagement_workspaces IS
  'Practitioner-created workspaces for working papers that don''t fit the '
  'standard 18-area structure. Equivalent to CaseWare''s "Unfiled" section '
  'but with categorisation. Each workspace can hold multiple documents.';

-- ---------------------------------------------------------------------------
-- 8.2 Working papers within workspaces
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS workspace_documents (
  id                SERIAL PRIMARY KEY,
  workspace_id      INTEGER NOT NULL REFERENCES engagement_workspaces (id),
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  title             TEXT NOT NULL,
  document_type     TEXT NOT NULL DEFAULT 'Workpaper' CHECK (document_type IN (
    'Workpaper', 'Memo', 'Checklist', 'Correspondence',
    'Confirmation', 'Schedule', 'Supporting document', 'Other'
  )),
  content           TEXT,                        -- narrative/notes content
  file_reference    TEXT,                        -- external file reference/path

  -- Workflow
  status            TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN (
    'Draft', 'Prepared', 'Under review', 'Signed off'
  )),
  preparer_id       INTEGER REFERENCES stakeholders (id),
  reviewer_id       INTEGER REFERENCES stakeholders (id),
  preparer_sign_off TIMESTAMPTZ,
  reviewer_sign_off TIMESTAMPTZ,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_wsdocs_workspace
  ON workspace_documents (workspace_id);

CREATE INDEX IF NOT EXISTS idx_wsdocs_engagement
  ON workspace_documents (engagement_id);

COMMENT ON TABLE workspace_documents IS
  'Individual working papers within a custom workspace. Each has its own '
  'preparation and review workflow. Can hold narrative content or reference '
  'external files.';


-- ============================================================================
-- PART 9: SEED DATA
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 9.1 Acceptance checklist items
-- ---------------------------------------------------------------------------
INSERT INTO library_acceptance_items (category, question, isa_ref, required, sort)
VALUES
  ('Independence', 'Has the firm confirmed independence from the entity and related parties?', 'ISA 220.21', true, 10),
  ('Independence', 'Have all team members confirmed personal independence?', 'ISA 220.22', true, 20),
  ('Independence', 'Have any threats to independence been identified and safeguards applied?', 'IESBA Code 600', true, 30),
  ('Competence', 'Does the engagement team have the competence and capabilities for this engagement?', 'ISA 220.25', true, 40),
  ('Competence', 'Is specialist expertise required? If so, has it been arranged?', 'ISA 620.7', false, 50),
  ('Ethics', 'Has the firm complied with relevant ethical requirements?', 'ISA 220.20', true, 60),
  ('Resources', 'Are sufficient resources available to complete the engagement within the required timeframe?', 'ISQM 1.32', true, 70),
  ('Risk assessment', 'Has the firm considered the risk profile of the engagement (money laundering, fraud indicators)?', 'ISA 220.23', true, 80),
  ('Anti-money laundering', 'Has the firm completed CDD and confirmed no sanctions issues?', 'MLR 2017', true, 90),
  ('Anti-money laundering', 'Has the engagement been risk-assessed under the firm''s AML framework?', 'MLR 2017', true, 100),
  ('Predecessor', 'Has communication with the predecessor auditor been initiated (if applicable)?', 'ISA 300.A4', false, 110),
  ('Predecessor', 'Have any matters from the predecessor auditor been considered in the acceptance decision?', 'ISA 300.A4', false, 120),
  ('Terms of engagement', 'Have the terms of the audit engagement been agreed and documented?', 'ISA 210.9', true, 130),
  ('Terms of engagement', 'Has the entity acknowledged its responsibility for the financial statements and internal controls?', 'ISA 210.6b', true, 140)
ON CONFLICT (question) DO UPDATE SET
  category = EXCLUDED.category,
  isa_ref = EXCLUDED.isa_ref,
  required = EXCLUDED.required,
  sort = EXCLUDED.sort;

-- ---------------------------------------------------------------------------
-- 9.2 Completion checklist items
-- ---------------------------------------------------------------------------
INSERT INTO library_completion_items (category, question, isa_ref, required, blocks_signoff, sort)
VALUES
  -- Subsequent events
  ('Subsequent events', 'Have procedures been performed to identify events occurring between the period end and the date of the auditor''s report?', 'ISA 560.6', true, true, 10),
  ('Subsequent events', 'Have any subsequent events requiring adjustment or disclosure been appropriately dealt with?', 'ISA 560.8', true, false, 20),

  -- Going concern
  ('Going concern', 'Has the going concern assessment been completed and documented?', 'ISA 570.10', true, true, 30),
  ('Going concern', 'Is the use of the going concern basis of accounting appropriate?', 'ISA 570.18', true, true, 40),
  ('Going concern', 'If material uncertainty exists, is it adequately disclosed in the financial statements?', 'ISA 570.19', true, false, 50),

  -- Written representations
  ('Written representations', 'Has a written representations letter been obtained from management?', 'ISA 580.9', true, true, 60),
  ('Written representations', 'Does the representations letter cover all matters required by ISAs?', 'ISA 580.10', true, false, 70),
  ('Written representations', 'Is the representations letter dated on or near the date of the auditor''s report?', 'ISA 580.14', true, false, 80),

  -- Misstatement evaluation
  ('Misstatement evaluation', 'Have all identified misstatements been accumulated and communicated to management?', 'ISA 450.5', true, true, 90),
  ('Misstatement evaluation', 'Has management corrected all material misstatements?', 'ISA 450.8', true, false, 100),
  ('Misstatement evaluation', 'Have uncorrected misstatements been evaluated individually and in aggregate against materiality?', 'ISA 450.11', true, true, 110),

  -- Stand-back
  ('Stand-back', 'Has the engagement team performed the ISA 315R stand-back evaluation over the completeness of risk identification?', 'ISA 315R.35', true, true, 120),
  ('Stand-back', 'Has the ISA 240R stand-back evaluation been performed (overall response to fraud risk)?', 'ISA 240.35', true, true, 130),

  -- Related parties
  ('Related parties', 'Have related party relationships and transactions been identified and appropriately disclosed?', 'ISA 550.25', true, false, 140),

  -- Laws and regulations
  ('Laws and regulations', 'Has the auditor considered whether there are any identified or suspected non-compliance with laws and regulations?', 'ISA 250.19', true, false, 150),

  -- TCWG communication
  ('Communication with TCWG', 'Have all required matters been communicated to those charged with governance?', 'ISA 260.9', true, true, 160),

  -- Documentation
  ('Documentation', 'Has the audit documentation been assembled in final form within the required timeframe?', 'ISA 230.14', true, false, 170),
  ('Documentation', 'Is the documentation sufficient to enable an experienced auditor to understand the work performed and conclusions reached?', 'ISA 230.8', true, false, 180),

  -- Report
  ('Report', 'Has the form and content of the auditor''s report been determined?', 'ISA 700.20', true, true, 190),
  ('Report', 'Have any modifications to the opinion, emphasis of matter or other matter paragraphs been considered?', 'ISA 705/706', true, false, 200)
ON CONFLICT (question) DO UPDATE SET
  category = EXCLUDED.category,
  isa_ref = EXCLUDED.isa_ref,
  required = EXCLUDED.required,
  blocks_signoff = EXCLUDED.blocks_signoff,
  sort = EXCLUDED.sort;


-- ============================================================================
-- PART 10: RLS POLICIES FOR NEW TABLES
-- ============================================================================

-- Enable RLS on all new tables
ALTER TABLE engagement_materiality ENABLE ROW LEVEL SECURITY;
ALTER TABLE library_acceptance_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_acceptance ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_acceptance_responses ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_planning_memo ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_analytics ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_misstatements ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_tcwg ENABLE ROW LEVEL SECURITY;
ALTER TABLE library_completion_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_completion ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE workspace_documents ENABLE ROW LEVEL SECURITY;

-- Library tables: SELECT for all firm members
DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'library_acceptance_items', 'library_completion_items'
  ]) LOOP
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR SELECT TO authenticated USING (is_firm_member())',
      'pol_' || t || '_select', t
    );
  END LOOP;
END;
$$;

-- Engagement-level tables: firm members get SELECT/INSERT/UPDATE
DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'engagement_materiality', 'engagement_acceptance',
    'engagement_acceptance_responses', 'engagement_planning_memo',
    'engagement_analytics', 'engagement_misstatements',
    'engagement_tcwg', 'engagement_completion',
    'engagement_workspaces', 'workspace_documents'
  ]) LOOP
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR SELECT TO authenticated USING (is_firm_member())',
      'pol_' || t || '_select', t
    );
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR INSERT TO authenticated WITH CHECK (is_firm_member())',
      'pol_' || t || '_insert', t
    );
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR UPDATE TO authenticated USING (is_firm_member())',
      'pol_' || t || '_update', t
    );
  END LOOP;
END;
$$;

-- Library tables: admin/partner can manage
DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'library_acceptance_items', 'library_completion_items'
  ]) LOOP
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR INSERT TO authenticated WITH CHECK (current_firm_role() IN (''admin'', ''partner''))',
      'pol_' || t || '_insert', t
    );
    EXECUTE format(
      'CREATE POLICY IF NOT EXISTS %I ON %I FOR UPDATE TO authenticated USING (current_firm_role() IN (''admin'', ''partner''))',
      'pol_' || t || '_update', t
    );
  END LOOP;
END;
$$;


-- ============================================================================
-- PART 11: AUDIT LOG TRIGGERS FOR NEW TABLES
-- ============================================================================

DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'engagement_materiality', 'engagement_acceptance',
    'engagement_acceptance_responses', 'engagement_planning_memo',
    'engagement_analytics', 'engagement_misstatements',
    'engagement_tcwg', 'engagement_completion',
    'engagement_workspaces', 'workspace_documents'
  ]) LOOP
    EXECUTE format(
      'DROP TRIGGER IF EXISTS trg_log_%I ON %I; '
      'CREATE TRIGGER trg_log_%I '
      'AFTER INSERT OR UPDATE OR DELETE ON %I '
      'FOR EACH ROW EXECUTE FUNCTION fn_log_change();',
      t, t, t, t
    );
  END LOOP;
END;
$$;


-- ============================================================================
-- PART 12: PROMPT VERSION
-- ============================================================================

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'prompt_versions') THEN
    INSERT INTO prompt_versions (version, description, applied_at)
    VALUES (
      '018',
      'Planning documentation & completion module: materiality (ISA 320), '
      'acceptance & continuance with gate (ISA 220), planning memo (ISA 300), '
      'preliminary analytics (ISA 520), misstatement schedule with summary view '
      '(ISA 450), TCWG communications (ISA 260), completion checklist with '
      'strengthened sign-off gate (ISA 700), and custom workspaces for '
      'practitioner-created working papers. 14 acceptance seed items, '
      '20 completion seed items. RLS and audit logging on all new tables.',
      NOW()
    )
    ON CONFLICT DO NOTHING;
  END IF;
END;
$$;


-- ============================================================================
-- PART 13: VERIFICATION
-- ============================================================================

-- New table counts
SELECT 'engagement_materiality' AS table_name, COUNT(*) AS rows FROM engagement_materiality
UNION ALL SELECT 'library_acceptance_items', COUNT(*) FROM library_acceptance_items
UNION ALL SELECT 'engagement_acceptance', COUNT(*) FROM engagement_acceptance
UNION ALL SELECT 'engagement_acceptance_responses', COUNT(*) FROM engagement_acceptance_responses
UNION ALL SELECT 'engagement_planning_memo', COUNT(*) FROM engagement_planning_memo
UNION ALL SELECT 'engagement_analytics', COUNT(*) FROM engagement_analytics
UNION ALL SELECT 'engagement_misstatements', COUNT(*) FROM engagement_misstatements
UNION ALL SELECT 'engagement_tcwg', COUNT(*) FROM engagement_tcwg
UNION ALL SELECT 'library_completion_items', COUNT(*) FROM library_completion_items
UNION ALL SELECT 'engagement_completion', COUNT(*) FROM engagement_completion
UNION ALL SELECT 'engagement_workspaces', COUNT(*) FROM engagement_workspaces
UNION ALL SELECT 'workspace_documents', COUNT(*) FROM workspace_documents
ORDER BY table_name;

-- Confirm new gates
SELECT proname AS function_name
FROM pg_proc
WHERE proname IN ('fn_acceptance_gate', 'fn_completion_gate')
ORDER BY proname;

-- Confirm RLS enabled
SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename IN (
    'engagement_materiality', 'library_acceptance_items',
    'engagement_acceptance', 'engagement_acceptance_responses',
    'engagement_planning_memo', 'engagement_analytics',
    'engagement_misstatements', 'engagement_tcwg',
    'library_completion_items', 'engagement_completion',
    'engagement_workspaces', 'workspace_documents'
  )
ORDER BY tablename;

-- Seed data counts
SELECT 'acceptance items' AS seed, COUNT(*) FROM library_acceptance_items
UNION ALL SELECT 'completion items', COUNT(*) FROM library_completion_items;

COMMIT;
