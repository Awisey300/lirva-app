-- ============================================================================
-- Lirva: FULL RESET + INSTALL
-- Drops all Lirva tables and recreates everything from scratch.
-- Safe to run on a fresh project or one with a partial/failed install.
-- ============================================================================

-- Drop everything in reverse dependency order
DROP VIEW IF EXISTS v_isa540_est_procedure_demand CASCADE;
DROP VIEW IF EXISTS v_isa540_area_summary CASCADE;
DROP VIEW IF EXISTS v_isa540_overlay CASCADE;
DROP VIEW IF EXISTS v_engagement_exclusions CASCADE;
DROP VIEW IF EXISTS v_engagement_procedure_register CASCADE;
DROP VIEW IF EXISTS v_engagement_risk_register CASCADE;
DROP VIEW IF EXISTS v_effective_risk_classification CASCADE;
DROP VIEW IF EXISTS v_area_summary CASCADE;
DROP VIEW IF EXISTS v_orphan_procedures CASCADE;
DROP VIEW IF EXISTS v_significant_risk_gaps CASCADE;
DROP VIEW IF EXISTS v_uncovered_risks CASCADE;
DROP VIEW IF EXISTS v_risk_coverage CASCADE;
DROP VIEW IF EXISTS v_engagement_timeline CASCADE;
DROP VIEW IF EXISTS v_days_to_report CASCADE;
DROP VIEW IF EXISTS v_review_backlog CASCADE;
DROP VIEW IF EXISTS v_workload CASCADE;
DROP VIEW IF EXISTS v_engagement_progress CASCADE;

DROP TABLE IF EXISTS isa540_overlay CASCADE;
DROP TABLE IF EXISTS engagement_custom_procedures CASCADE;
DROP TABLE IF EXISTS engagement_custom_risks CASCADE;
DROP TABLE IF EXISTS engagement_exclusions CASCADE;
DROP TABLE IF EXISTS engagement_risk_overrides CASCADE;
DROP TABLE IF EXISTS area_conclusions CASCADE;
DROP TABLE IF EXISTS substantive_tests CASCADE;
DROP TABLE IF EXISTS control_tests CASCADE;
DROP TABLE IF EXISTS engagement_controls CASCADE;
DROP TABLE IF EXISTS sample_items CASCADE;
DROP TABLE IF EXISTS engagement_samples CASCADE;
DROP TABLE IF EXISTS engagement_risks CASCADE;
DROP TABLE IF EXISTS review_points CASCADE;
DROP TABLE IF EXISTS sprint_reviewers CASCADE;
DROP TABLE IF EXISTS review_sprints CASCADE;
DROP TABLE IF EXISTS engagement_areas CASCADE;
DROP TABLE IF EXISTS audit_log CASCADE;
DROP TABLE IF EXISTS phases CASCADE;
DROP TABLE IF EXISTS engagement_stakeholders CASCADE;
DROP TABLE IF EXISTS engagements CASCADE;
DROP TABLE IF EXISTS date_rules CASCADE;
DROP TABLE IF EXISTS audit_templates CASCADE;
DROP TABLE IF EXISTS stakeholders CASCADE;
DROP TABLE IF EXISTS entities CASCADE;
DROP TABLE IF EXISTS prompt_versions CASCADE;
DROP TABLE IF EXISTS library_procedures CASCADE;
DROP TABLE IF EXISTS library_risks CASCADE;
DROP TABLE IF EXISTS library_areas CASCADE;
DROP TABLE IF EXISTS planning_materiality CASCADE;
DROP TABLE IF EXISTS planning_risk_assessments CASCADE;
DROP TABLE IF EXISTS planning_understanding CASCADE;
DROP TABLE IF EXISTS acceptance_items CASCADE;
DROP TABLE IF EXISTS acceptance_continuance CASCADE;
DROP TABLE IF EXISTS planning_memos CASCADE;
DROP TABLE IF EXISTS preliminary_analytics CASCADE;
DROP TABLE IF EXISTS misstatements CASCADE;
DROP TABLE IF EXISTS tcwg_communications CASCADE;
DROP TABLE IF EXISTS completion_items CASCADE;
DROP TABLE IF EXISTS completion_checklists CASCADE;
DROP TABLE IF EXISTS custom_workpapers CASCADE;
DROP TABLE IF EXISTS firm_members CASCADE;

-- Drop functions
DROP FUNCTION IF EXISTS fn_audit_log_immutable CASCADE;
DROP FUNCTION IF EXISTS fn_log_change CASCADE;
DROP FUNCTION IF EXISTS fn_sprint_close_gate CASCADE;
DROP FUNCTION IF EXISTS fn_completion_gate CASCADE;
DROP FUNCTION IF EXISTS fn_core_phase_protection CASCADE;
DROP FUNCTION IF EXISTS fn_subtract_working_days CASCADE;
DROP FUNCTION IF EXISTS fn_calculate_milestones CASCADE;
DROP FUNCTION IF EXISTS fn_populate_phases CASCADE;
DROP FUNCTION IF EXISTS fn_generate_ics CASCADE;
DROP FUNCTION IF EXISTS fn_mus_sample_size CASCADE;
DROP FUNCTION IF EXISTS fn_attribute_sample_size CASCADE;
DROP FUNCTION IF EXISTS is_firm_member CASCADE;
DROP FUNCTION IF EXISTS current_firm_role CASCADE;

-- ============================================================================
-- Now install everything fresh
-- ============================================================================

-- ============================================================================
-- 000_foundation_schema.sql
-- Lirva: Foundation schema — creates the base tables that migrations
-- 008, 009, and 015+ depend on.
--
-- Run this FIRST on a fresh Supabase project, before any other migration.
--
-- Creates: library_areas, library_risks, library_procedures, prompt_versions
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. LIBRARY_AREAS — 18 canonical audit areas
-- ============================================================================
CREATE TABLE IF NOT EXISTS library_areas (
  code        TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  standards   TEXT,
  sort        INTEGER,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE library_areas IS
  'Firm-wide audit area definitions — 18 canonical areas covering '
  'all financial statement line items and cross-cutting concerns.';

-- Seed the 18 areas
INSERT INTO library_areas (code, name, standards, sort) VALUES
  ('CSH', 'Cash and bank',                      'ISA 315R; ISA 500; ISA 505',                1),
  ('REC', 'Trade and other receivables',         'ISA 315R; ISA 500; ISA 505; IFRS 9 / FRS 102 s.11', 2),
  ('INV', 'Inventory',                           'ISA 315R; ISA 501; IAS 2 / FRS 102 s.13',  3),
  ('PPE', 'Property, plant and equipment',       'ISA 315R; ISA 500; IAS 16 / FRS 102 s.17', 4),
  ('PAY', 'Trade and other payables',            'ISA 315R; ISA 500; ISA 505',                5),
  ('LON', 'Loans and borrowings',                'ISA 315R; ISA 500; ISA 505; IFRS 9 / FRS 102 s.11', 6),
  ('PRV', 'Provisions and contingencies',        'ISA 315R; ISA 540; IAS 37 / FRS 102 s.21', 7),
  ('LEA', 'Leases',                              'ISA 315R; IFRS 16 / FRS 102 s.20',         8),
  ('EQY', 'Equity and reserves',                 'ISA 315R; ISA 500',                         9),
  ('REV', 'Revenue and other income',            'ISA 240 (Revised), ISA 315R; IFRS 15 / FRS 102 s.23', 10),
  ('PUR', 'Purchases and cost of sales',         'ISA 315R; ISA 500',                        11),
  ('EXP', 'Operating expenses',                  'ISA 315R; ISA 500',                        12),
  ('PRL', 'Payroll and employee benefits',       'ISA 315R; IAS 19 / FRS 102 s.28',         13),
  ('TAX', 'Taxation',                            'ISA 315R; IAS 12 / FRS 102 s.29',         14),
  ('GCN', 'Going concern',                       'ISA 570 (Revised 2024)',                   15),
  ('MOJ', 'Management override and journals',    'ISA 240 (Revised) (non-rebuttable)',       16),
  ('RPT', 'Financial statement presentation',    'ISA 315R; IAS 1 / FRS 102 s.3-5',         17),
  ('EST', 'Accounting estimates',                'ISA 540 (Revised); ISA 315R',              18)
ON CONFLICT (code) DO UPDATE SET
  name      = EXCLUDED.name,
  standards = EXCLUDED.standards,
  sort      = EXCLUDED.sort;

-- ============================================================================
-- 2. LIBRARY_RISKS — firm-wide risk library
-- ============================================================================
CREATE TABLE IF NOT EXISTS library_risks (
  id          TEXT PRIMARY KEY,
  area_code   TEXT NOT NULL REFERENCES library_areas (code),
  title       TEXT NOT NULL,
  assertions  TEXT,
  body        TEXT NOT NULL,
  fraud_flag  BOOLEAN NOT NULL DEFAULT false,
  sort        INTEGER,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lr_area ON library_risks (area_code);

COMMENT ON TABLE library_risks IS
  'Firm-wide risk library — risks identified per audit area, '
  'linked to assertions and financial statement line items.';

-- ============================================================================
-- 3. LIBRARY_PROCEDURES — firm-wide procedure library
-- ============================================================================
CREATE TABLE IF NOT EXISTS library_procedures (
  id          TEXT PRIMARY KEY,
  area_code   TEXT NOT NULL REFERENCES library_areas (code),
  ptype       TEXT NOT NULL CHECK (ptype IN ('A', 'D', 'P')),
  body        TEXT NOT NULL,
  sort        INTEGER,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lp_area ON library_procedures (area_code);

COMMENT ON TABLE library_procedures IS
  'Firm-wide procedure library — analytical (A), detailed/substantive (D), '
  'and pragmatic/practical (P) procedures per audit area.';

-- ============================================================================
-- 4. PROMPT_VERSIONS — AI prompt templates versioning
-- ============================================================================
CREATE TABLE IF NOT EXISTS prompt_versions (
  route       TEXT PRIMARY KEY,
  version     INTEGER NOT NULL DEFAULT 1,
  prompt_text TEXT NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE prompt_versions IS
  'Versioned AI prompt templates for Lirva copilot, memo generator, '
  'risk response drafter, and shared guardrails.';

-- Seed initial prompt versions (v1)
INSERT INTO prompt_versions (route, version, prompt_text) VALUES
  ('shared_guardrails', 1, 'Base guardrails v1 — superseded by 008 migration.'),
  ('risk_response',     1, 'Risk response v1 — superseded by 008 migration.'),
  ('memo',              1, 'Memo v1 — superseded by 008 migration.'),
  ('copilot',           1, 'Copilot v1 — superseded by 008 migration.')
ON CONFLICT (route) DO NOTHING;

COMMIT;
-- ============================================================================
-- 015_sql_migration.sql
-- Lirva M1: Assertion-driven schema migration
-- Author: Adegoke Ayoola ACA · December 2026
-- Design framework: 011_isa315r_design_note.md
--
-- Purpose: Migrate all 18 library areas to the assertion-driven format
--          defined in the ISA 315 (Revised 2019) integration framework.
--
-- Sources: 010_csh_restructure.md  (CSH — pilot area)
--          013_est_restructure.md  (EST — accounting estimates)
--          014_full_restructure.md (16 remaining areas)
--
-- Schema changes:
--   library_risks:      + inherent_risk_factors  TEXT
--                        + risk_classification    TEXT  ('Higher'/'Lower')
--                        + significant            BOOLEAN DEFAULT false
--   library_procedures:  + responds_to            TEXT  (comma-separated risk IDs)
--   NEW TABLE:  engagement_risk_overrides — per-engagement overrides of
--               risk_classification and significant, with mandatory rationale
--   NEW TABLE:  engagement_exclusions — deselection of library risks/procedures
--               that do not apply to a particular engagement
--   NEW TABLE:  engagement_custom_risks — practitioner-added risks per engagement
--   NEW TABLE:  engagement_custom_procedures — practitioner-added procedures
--               (all with mandatory rationale per ISA 315R documented judgement)
--   NEW TABLE:  isa540_overlay — cross-area mapping of estimate-related risks
--               to EST procedures they trigger, with complexity classification
--
-- Migration strategy:
--   - ALTER TABLE to add new columns (idempotent — IF NOT EXISTS)
--   - UPSERT all risks: INSERT ... ON CONFLICT (id) DO UPDATE
--   - UPSERT all procedures: INSERT ... ON CONFLICT (id) DO UPDATE
--   - No DELETE — append-only rule preserved
--   - Existing sort orders recalculated per area
--   - Verification views and counts at end
--
-- Convention: Dollar-quoting ($$...$$) for body text, consistent with 008/009
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: SCHEMA CHANGES
-- ============================================================================

-- Add ISA 315R assertion-driven columns to library_risks
ALTER TABLE library_risks
  ADD COLUMN IF NOT EXISTS inherent_risk_factors TEXT;

ALTER TABLE library_risks
  ADD COLUMN IF NOT EXISTS risk_classification TEXT;

ALTER TABLE library_risks
  ADD COLUMN IF NOT EXISTS significant BOOLEAN DEFAULT false;

-- Add procedure-to-risk linkage column to library_procedures
ALTER TABLE library_procedures
  ADD COLUMN IF NOT EXISTS responds_to TEXT;

-- ---------------------------------------------------------------------------
-- Engagement-level risk classification overrides
-- ISA 315R requires the auditor to assess inherent risk for each engagement.
-- The library provides default classifications; practitioners override these
-- per engagement with a mandatory documented rationale.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_risk_overrides (
  id                      SERIAL PRIMARY KEY,
  engagement_id           INTEGER NOT NULL,
  risk_id                 TEXT NOT NULL,

  -- The library default at the time the override was recorded
  original_classification TEXT NOT NULL
    CHECK (original_classification IN ('Higher', 'Lower')),
  original_significant    BOOLEAN NOT NULL DEFAULT false,

  -- The practitioner's engagement-specific assessment
  override_classification TEXT NOT NULL
    CHECK (override_classification IN ('Higher', 'Lower')),
  override_significant    BOOLEAN NOT NULL DEFAULT false,

  -- Mandatory rationale (ISA 315R.A150 — documented judgement)
  rationale               TEXT NOT NULL
    CHECK (LENGTH(TRIM(rationale)) > 0),

  -- Audit trail
  overridden_by           TEXT NOT NULL,            -- username / practitioner ID
  overridden_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- Prevent duplicate overrides for the same risk on the same engagement
  UNIQUE (engagement_id, risk_id),

  -- Referential integrity to the library
  FOREIGN KEY (risk_id) REFERENCES library_risks (id)
);

-- Index for quick lookup of all overrides on an engagement
CREATE INDEX IF NOT EXISTS idx_ero_engagement
  ON engagement_risk_overrides (engagement_id);

-- Index for reverse lookup — which engagements overrode a given risk
CREATE INDEX IF NOT EXISTS idx_ero_risk
  ON engagement_risk_overrides (risk_id);

COMMENT ON TABLE engagement_risk_overrides IS
  'Per-engagement overrides of library risk classifications. '
  'The library_risks table holds firm-wide defaults; this table '
  'records engagement-level departures with mandatory rationale '
  'per ISA 315 (Revised 2019) documented judgement requirements.';

COMMENT ON COLUMN engagement_risk_overrides.rationale IS
  'Free-text rationale for the classification change. '
  'Must document the engagement-specific factors that justify '
  'departing from the library default (ISA 315R.A150).';

-- ---------------------------------------------------------------------------
-- Engagement-level exclusions (deselections)
-- Practitioners may exclude library risks or procedures that do not apply
-- to a particular engagement based on the nature of the entity's account
-- balances and the understanding obtained during planning (ISA 315R.26).
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_exclusions (
  id                      SERIAL PRIMARY KEY,
  engagement_id           INTEGER NOT NULL,

  -- What is being excluded: 'risk' or 'procedure'
  item_type               TEXT NOT NULL
    CHECK (item_type IN ('risk', 'procedure')),

  -- The library risk or procedure ID being deselected
  item_id                 TEXT NOT NULL,

  -- Mandatory rationale — why this item does not apply to this engagement
  rationale               TEXT NOT NULL
    CHECK (LENGTH(TRIM(rationale)) > 0),

  -- Audit trail
  excluded_by             TEXT NOT NULL,
  excluded_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  -- One exclusion per item per engagement
  UNIQUE (engagement_id, item_type, item_id)
);

CREATE INDEX IF NOT EXISTS idx_excl_engagement
  ON engagement_exclusions (engagement_id);

CREATE INDEX IF NOT EXISTS idx_excl_item
  ON engagement_exclusions (item_type, item_id);

COMMENT ON TABLE engagement_exclusions IS
  'Per-engagement deselections of library risks and procedures. '
  'Where an account balance or class of transactions does not exist '
  'or is not applicable to the entity, the practitioner excludes the '
  'corresponding library items with documented rationale.';

-- ---------------------------------------------------------------------------
-- Engagement-level custom risks and procedures
-- Practitioners may add engagement-specific risks and procedures that
-- are not in the library — arising from the entity's specific
-- circumstances, industry, regulatory environment, or prior-year findings.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_custom_risks (
  id                      SERIAL PRIMARY KEY,
  engagement_id           INTEGER NOT NULL,

  -- Follow the library ID convention but with an ENG prefix
  -- e.g. ENG.R1, ENG.R2 (auto-generated or practitioner-assigned)
  custom_risk_id          TEXT NOT NULL,

  -- Which library area this custom risk relates to (or NULL for cross-cutting)
  area_code               TEXT,

  title                   TEXT NOT NULL,
  assertions              TEXT,
  inherent_risk_factors   TEXT,
  risk_classification     TEXT NOT NULL
    CHECK (risk_classification IN ('Higher', 'Lower')),
  significant             BOOLEAN NOT NULL DEFAULT false,
  fraud_flag              BOOLEAN NOT NULL DEFAULT false,
  body                    TEXT NOT NULL,

  -- Why this risk exists for this engagement
  rationale               TEXT NOT NULL
    CHECK (LENGTH(TRIM(rationale)) > 0),

  -- Audit trail
  created_by              TEXT NOT NULL,
  created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (engagement_id, custom_risk_id)
);

CREATE INDEX IF NOT EXISTS idx_ecr_engagement
  ON engagement_custom_risks (engagement_id);

COMMENT ON TABLE engagement_custom_risks IS
  'Engagement-specific risks not in the firm library. '
  'Added by practitioners when planning identifies risks particular '
  'to the entity — industry-specific, regulatory, prior-year findings, '
  'or arising from the understanding of the entity and its environment.';

CREATE TABLE IF NOT EXISTS engagement_custom_procedures (
  id                      SERIAL PRIMARY KEY,
  engagement_id           INTEGER NOT NULL,

  -- Follow the library ID convention with an ENG prefix
  -- e.g. ENG.D1, ENG.A1
  custom_procedure_id     TEXT NOT NULL,

  -- Which library area this procedure relates to (or NULL for cross-cutting)
  area_code               TEXT,

  ptype                   TEXT NOT NULL
    CHECK (ptype IN ('A', 'D', 'P')),

  -- Can respond to library risks, custom risks, or both
  responds_to             TEXT,

  body                    TEXT NOT NULL,

  -- Why this procedure is needed for this engagement
  rationale               TEXT NOT NULL
    CHECK (LENGTH(TRIM(rationale)) > 0),

  -- Audit trail
  created_by              TEXT NOT NULL,
  created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (engagement_id, custom_procedure_id)
);

CREATE INDEX IF NOT EXISTS idx_ecp_engagement
  ON engagement_custom_procedures (engagement_id);

COMMENT ON TABLE engagement_custom_procedures IS
  'Engagement-specific procedures not in the firm library. '
  'Added by practitioners when the library procedures are insufficient '
  'to respond to the assessed risks for a particular entity — e.g. '
  'industry-specific substantive tests, regulatory compliance checks, '
  'or additional procedures arising from prior-year audit findings.';

-- ============================================================================
-- PART 1B: ISA 540 ESTIMATES OVERLAY
-- ============================================================================
-- Cross-cutting mapping: which library risks engage ISA 540 and what
-- additional EST procedures that triggers. The EST area holds the generic
-- estimate procedures; this overlay links area-specific risks to them.
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS isa540_overlay (
  id                      SERIAL PRIMARY KEY,

  -- The area-specific risk that involves an accounting estimate
  risk_id                 TEXT NOT NULL,

  -- The estimate type for categorisation and reporting
  estimate_category       TEXT NOT NULL
    CHECK (estimate_category IN (
      'Provision',           -- IAS 37 / FRS 102 s.21
      'Impairment',          -- IAS 36 / FRS 102 s.27
      'Fair value',          -- IFRS 13 / FRS 102 s.11-12
      'Depreciation/amortisation',  -- IAS 16/38 / FRS 102 s.17-18
      'Expected credit loss',       -- IFRS 9 / FRS 102 s.11
      'Revenue measurement',        -- IFRS 15 / FRS 102 s.23
      'Lease measurement',          -- IFRS 16 / FRS 102 s.20
      'Tax computation',            -- IAS 12 / FRS 102 s.29
      'Going concern forecast',     -- IAS 1 / FRS 102 s.3
      'Employee benefits',          -- IAS 19 / FRS 102 s.28
      'Share-based payment',        -- IFRS 2 / FRS 102 s.26
      'Other'
    )),

  -- Estimation complexity drives the depth of EST procedures required
  estimation_complexity   TEXT NOT NULL DEFAULT 'Standard'
    CHECK (estimation_complexity IN ('Simple', 'Standard', 'Complex')),

  -- Which EST procedures this risk triggers (comma-separated EST IDs)
  triggered_est_procedures TEXT NOT NULL,

  -- Brief note on why this risk engages ISA 540
  overlay_note            TEXT,

  -- One mapping per risk (a risk maps to one primary estimate category)
  UNIQUE (risk_id),

  FOREIGN KEY (risk_id) REFERENCES library_risks (id)
);

CREATE INDEX IF NOT EXISTS idx_isa540_category
  ON isa540_overlay (estimate_category);

COMMENT ON TABLE isa540_overlay IS
  'ISA 540 (Revised) estimates overlay. Maps area-specific risks to '
  'their estimate dimension and the EST procedures they trigger. '
  'Enables the platform to surface the full ISA 540 programme '
  'whenever an estimate-related risk is in scope for an engagement.';


-- ---------------------------------------------------------------------------
-- ISA 540 overlay views
-- ---------------------------------------------------------------------------

-- View: Full ISA 540 overlay — which risks engage estimates and what they trigger
CREATE OR REPLACE VIEW v_isa540_overlay AS
SELECT
  o.risk_id,
  r.area_code,
  r.title                 AS risk_title,
  o.estimate_category,
  o.estimation_complexity,
  o.triggered_est_procedures,
  o.overlay_note,
  r.risk_classification,
  r.significant,
  r.fraud_flag
FROM isa540_overlay o
JOIN library_risks r ON r.id = o.risk_id
ORDER BY r.area_code, r.sort;

-- View: ISA 540 summary by area — how many estimate-related risks per area
CREATE OR REPLACE VIEW v_isa540_area_summary AS
SELECT
  r.area_code,
  a.name                  AS area_name,
  COUNT(*)                AS estimate_risks,
  COUNT(CASE WHEN o.estimation_complexity = 'Simple'   THEN 1 END) AS simple_estimates,
  COUNT(CASE WHEN o.estimation_complexity = 'Standard' THEN 1 END) AS standard_estimates,
  COUNT(CASE WHEN o.estimation_complexity = 'Complex'  THEN 1 END) AS complex_estimates,
  STRING_AGG(DISTINCT o.estimate_category, ', ' ORDER BY o.estimate_category)
                          AS categories
FROM isa540_overlay o
JOIN library_risks r ON r.id = o.risk_id
JOIN library_areas a ON a.code = r.area_code
GROUP BY r.area_code, a.name
ORDER BY r.area_code;

-- View: EST procedure trigger frequency — which EST procedures are most demanded
CREATE OR REPLACE VIEW v_isa540_est_procedure_demand AS
SELECT
  est_proc                AS est_procedure_id,
  COUNT(*)                AS triggered_by_count,
  STRING_AGG(o.risk_id, ', ' ORDER BY o.risk_id)
                          AS triggering_risks
FROM isa540_overlay o,
     LATERAL unnest(string_to_array(REPLACE(o.triggered_est_procedures, ' ', ''), ','))
       AS est_proc
GROUP BY est_proc
ORDER BY triggered_by_count DESC;

-- ============================================================================
-- PART 2: AREA MIGRATIONS
-- ============================================================================


-- ----------------------------------------------------------------------------
-- CSH — Cash & bank
-- Risks: 5  |  Procedures: 6
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('CSH.R1', 'CSH',
   $$Cash does not exist at the reporting date$$,
   $$Existence [BS]$$,
   $$Bank balances on the ledger may not correspond to actual balances held at the reporting date — accounts may be closed, dormant, or fictitious. Reconciling items may conceal misappropriation of cash; stale outstanding items may mask timing differences that do not exist. Cash is inherently susceptible to misstatement due to its liquidity — the existence assertion is the primary audit concern for cash balances. IT dependency: where cash is managed through integrated treasury or banking modules, the accuracy of recorded balances depends on the IT environment — automated bank feeds, interface controls, and reconciliation processes.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('CSH.R2', 'CSH',
   $$Cash balances and related facilities are not completely recorded or disclosed$$,
   $$Completeness [BS]; Completeness [P&D]$$,
   $$Bank accounts, overdraft facilities, guarantees, security arrangements, or offset agreements exist but are not recorded in the financial statements or disclosed in the notes. Includes: accounts held at banks not included in the confirmation process; undrawn facilities or contingent liabilities arising from bank guarantees not disclosed; related party bank accounts or accounts in the entity's name not under management's direct control. The completeness risk is elevated where the entity maintains relationships with multiple banks or has complex treasury arrangements.$$,
   false, 2,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('CSH.R3', 'CSH',
   $$Entity does not hold unrestricted rights to cash balances$$,
   $$Rights and obligations [BS]; Classification and understandability [P&D]$$,
   $$Cash balances presented as freely available may be subject to restrictions — charges, liens, ring-fencing, or regulatory requirements — that limit the entity's ability to use the funds. Includes: client money held under CASS rules or solicitors' accounts rules; balances charged as security for borrowing facilities (cross-reference LON); escrow or retention accounts; foreign currency balances subject to exchange controls or repatriation restrictions. Where balances are restricted, the financial statements must disclose the nature and amount of the restriction (IAS 7.48 / FRS 102 s.7.17). Failure to identify restrictions also affects the going concern assessment (cross-reference GCN).$$,
   false, 3,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('CSH.R4', 'CSH',
   $$Cash balances are not accurately recorded or translated at the reporting date$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Cash balances are recorded at incorrect amounts due to errors in the bank reconciliation process, timing differences incorrectly treated, or foreign currency balances not retranslated at the closing rate. Includes: reconciling items that are incorrectly calculated or duplicated; cash-in-transit items recorded in the wrong period; foreign currency bank balances not retranslated per IAS 21 / FRS 102 s.30 at the spot rate at the reporting date; petty cash balances not counted or verified. For entities with material foreign currency cash balances, the retranslation process introduces a mechanical calculation risk that is separately testable.$$,
   false, 4,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('CSH.R5', 'CSH',
   $$Cash receipts and payments are recorded in the wrong period$$,
   $$Cut-off [IS]$$,
   $$Cash receipts and payments around the year end are recorded in the incorrect period — window-dressing transfers, delayed banking of receipts, or accelerated/delayed payments to manage the reported cash position at the reporting date. The susceptibility factor reflects the ease with which cash timing can be manipulated to present a more favourable position. Cross-reference: receivables cut-off (REC.R3), payables cut-off (PAY.R4), revenue cut-off (REV.R4).$$,
   false, 5,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.A1', 'CSH',
   'A',
   $$Perform analytical procedures over cash balances and movements: (a) compare closing cash balances to prior year and to expectations derived from operating cash flows; (b) proof-in-total of bank interest income/expense against average balances and applicable rates — investigate material variances as potential indicators of unrecorded accounts or inaccurate balances; (c) review monthly cash balance trends for unusual patterns or spikes around period end; (d) for entities with foreign currency balances, reconcile the exchange gain/loss on cash to the movement in closing rates applied to average balances. This analytical procedure provides corroborative evidence and may identify areas requiring further substantive testing.$$,
   1,
   $$CSH.R1, CSH.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.D1', 'CSH',
   'D',
   $$Obtain bank confirmations for all banking relationships in accordance with ISA 505: (a) confirm balances on all accounts — current, deposit, loan, and dormant; (b) confirm facilities — overdrafts, revolving credit, guarantees, letters of credit; (c) confirm security given — charges over assets, liens, pledges; (d) confirm signatories and mandates; (e) confirm whether any accounts have been closed during the period. The auditor must maintain control over the confirmation process (ISA 505.07) — requests sent directly to the bank, not via the client. For UK audits, use the standard CPAB bank confirmation letter format. Evaluate reliability of responses (ISA 505.10-11) and investigate discrepancies. For non-replies, perform alternative procedures (ISA 505.12) — see CSH.P1. Cross-reference: LON.D1 for loan-specific confirmation items.$$,
   2,
   $$CSH.R1, CSH.R2, CSH.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.D2', 'CSH',
   'D',
   $$For each material bank account, obtain the year-end bank reconciliation and test: (a) agree the bank balance per reconciliation to the bank confirmation or bank statement; (b) agree the book balance per reconciliation to the general ledger; (c) test reconciling items — outstanding cheques, deposits in transit, bank charges not yet posted — to post-year-end bank statements; (d) investigate stale outstanding items (typically >3-6 months) — these may indicate errors, disputed items, or misappropriation; (e) reperform the arithmetical accuracy of the reconciliation; (f) for automated reconciliation processes, evaluate the reliability of the IT system performing the reconciliation.$$,
   3,
   $$CSH.R1, CSH.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.D3', 'CSH',
   'D',
   $$Test cash cut-off around the year end: (a) review bank statements for a period either side of the year end (minimum 5 business days before and after) for large or unusual transfers — window-dressing transactions designed to inflate or deflate the cash position at the reporting date; (b) for significant receipts in the last days of the year, verify that the corresponding receivable or revenue has been derecognised; (c) for significant payments in the last days of the year, verify that the corresponding payable or expense has been recorded; (d) identify any round-trip transactions — funds transferred out before year end and returned shortly after (or vice versa) — which may indicate manipulation. Cross-reference: REC.D5 (receivables cut-off), PAY.D3 (payables cut-off).$$,
   4,
   $$CSH.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.D4', 'CSH',
   'D',
   $$Identify and test restricted cash balances: (a) review loan agreements (cross-reference LON) for balances charged as security or subject to minimum balance requirements; (b) inquire of management regarding client money, escrow accounts, retention accounts, or any other restricted funds; (c) for client money arrangements, verify compliance with applicable regulations (CASS, SRA rules) and that client money is separately disclosed; (d) verify that the nature and amount of any restrictions on cash are adequately disclosed per IAS 7.48 / FRS 102 s.7.17; (e) evaluate the effect of restrictions on the entity's liquidity and going concern assessment (cross-reference GCN.D1).$$,
   5,
   $$CSH.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('CSH.P1', 'CSH',
   'P',
   $$Where bank confirmation is impracticable (bank does not respond, overseas bank, or timeliness issues): (a) obtain bank statements directly — the auditor observes the client accessing online banking and downloads statements directly (not from client-provided printouts); (b) obtain bank mandate/signatory details directly from the online banking portal; (c) review the entity's bank mandate register for completeness of accounts confirmed; (d) for identified accounts where neither confirmation nor direct statement access is possible, obtain management representations and assess alternative evidence (year-end statements, post-year-end transactions, loan agreements). This is a less reliable alternative per ISA 505 — document why the alternative was used and evaluate the increased detection risk.$$,
   6,
   $$CSH.R1, CSH.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- REC — Receivables (trade debtors)
-- Risks: 5  |  Procedures: 9
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REC.R1', 'REC',
   $$Receivables do not exist at the reporting date$$,
   $$Existence [BS]$$,
   $$Balances recorded in the trade receivables ledger may not represent genuine amounts owed to the entity at the reporting date. Includes: fictitious invoices raised without underlying transactions; amounts invoiced to customers who have ceased trading or are otherwise uncollectible; balances retained on the ledger after credit notes have been issued or cash received. Where revenue fraud is a significant risk (REV.R1), fictitious receivables are a consequential balance sheet risk — the revenue occurrence test (REV.D2) and receivables existence test (REC.D2/D3) operate as complementary procedures. IT dependency: where the sales ledger is integrated with the invoicing system, the integrity of receivables data depends on the IT environment — master data accuracy, automated postings, interface completeness.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REC.R2', 'REC',
   $$Receivables are not valued at recoverable amounts — bad debt provision inadequate or excessive$$,
   $$Valuation and allocation [BS]$$,
   $$The provision for doubtful debts (or expected credit losses) does not reflect the actual recoverability of the receivables book. Under IFRS 9, entities apply the expected credit loss (ECL) model — for trade receivables without a significant financing component, the simplified approach (provision matrix based on lifetime ECL) applies (IFRS 9.5.5.15). Under FRS 102 s.11.21-22, the incurred-loss model applies — a provision is recognised only where there is objective evidence of impairment. Includes: ageing deterioration not reflected in provisioning rates; concentration risk in a small number of large debtors; post-period-end defaults indicating pre-existing impairment; forward-looking factors (economic downturn, sector distress) not incorporated into ECL estimates. Cross-reference EST procedures for significant estimates. IT dependency: where aged debt reports are system-generated, data integrity depends on correct invoice dates, credit note processing and cash allocation in the accounting software.$$,
   false, 2,
   $$Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REC.R3', 'REC',
   $$Receivables are recorded in the wrong period$$,
   $$Cut-off [IS]$$,
   $$Revenue and the corresponding receivable are recorded before the performance obligation is satisfied or after the period end for transactions that belong in the current period. Links to REV.R2 (revenue cut-off) — the receivables cut-off test operates on the balance sheet side while revenue cut-off operates on the income statement side. Heightened where despatch and invoicing decouple or where manual invoicing occurs near the period end.$$,
   false, 3,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REC.R4', 'REC',
   $$Receivables sold or assigned under factoring or invoice discounting arrangements are not properly accounted for$$,
   $$Existence [BS]; Rights and obligations [BS]; Completeness [BS]$$,
   $$Where the entity uses factoring, invoice discounting or other receivables financing arrangements, receivables may be: (a) derecognised when the entity retains significant risks and rewards (recourse arrangements — derecognition criteria under IFRS 9.3.2.6 or FRS 102 s.11.33 not met); (b) retained on balance sheet when they should be derecognised (non-recourse arrangements where substantially all risks transferred); (c) disclosed without adequate explanation of the arrangement terms, recourse obligations and security given. The continuing involvement model (IFRS 9.3.2.16) adds further complexity for partial risk retention. For OMTs, invoice discounting with recourse is the most common arrangement — the receivables remain on balance sheet and the advance is a liability.$$,
   false, 4,
   $$Complexity, Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REC.R5', 'REC',
   $$Related party receivables are not separately identified or are inadequately disclosed$$,
   $$Classification and understandability [P&D]; Completeness [P&D]$$,
   $$Amounts due from directors, shareholders, group companies or other related parties are included within trade receivables without separate identification. Disclosure requirements: IAS 24.18 (amounts outstanding, terms and conditions, provisions for doubtful debts) / FRS 102 s.33.9. For small companies applying s.1A, transactions not at market value must be disclosed. Director loans attract CA 2006 s.197 (loans to directors require shareholder approval) and CTA 2010 s.455 (tax charge on overdrawn accounts). Cross-reference: RPT.D2 (intercompany and director balance reconciliation), LON.D3 (director loan movements).$$,
   false, 5,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.A1', 'REC',
   'A',
   $$Perform analytical procedures on trade receivables: (a) compute debtor days (trade receivables / revenue × 365) and compare to prior year, budget and industry benchmarks — investigate significant increases indicating potential existence or recoverability issues; (b) analyse the aged receivables profile year-on-year — investigate shifts in ageing bands (particularly increases in 90+ days); (c) compute post-year-end cash recovery rate (cash received in the first 30/60 days after year end as a percentage of the year-end receivables balance) — a low recovery rate is a valuation indicator; (d) where data permits, analyse receivables concentration by customer. Corroborative — not sufficient as the sole procedure for significant risks (ISA 330.21).$$,
   1,
   $$REC.R1, REC.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D1', 'REC',
   'D',
   $$For a sample of receivable balances (selected from the year-end aged debt listing, biased towards larger and older balances): (a) agree to post-year-end cash receipts in the bank statement or cash book — receipt of cash is the strongest evidence of both existence and recoverability; (b) for balances not cleared by after-date cash, obtain alternative evidence (customer correspondence, delivery records, subsequent invoices evidencing continuing trade); (c) investigate long-outstanding items (typically >90 days) where no after-date cash has been received — assess whether a provision is required. Document the period of after-date cash testing (typically to the date of the audit fieldwork or a reasonable cut-off point).$$,
   2,
   $$REC.R1, REC.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D2', 'REC',
   'D',
   $$Where after-date cash receipts are limited or insufficient to corroborate material balances, perform positive external confirmations in accordance with ISA 505: (a) select balances for confirmation — bias towards large, unusual or long-outstanding balances; (b) maintain control over the confirmation process (ISA 505.07) — the auditor sends requests directly to the debtor; (c) evaluate reliability of responses received (ISA 505.10-11) — investigate discrepancies between confirmed amounts and book balances; (d) for non-replies, perform alternative procedures (ISA 505.12) — after-date cash, despatch evidence, customer order documentation; (e) evaluate the results of the confirmation process, including the implications of non-replies, for the assessed risk of material misstatement (ISA 505.16). For small entity populations where individual balances exceed CTT, consider confirming all material balances (see REC.P1).$$,
   3,
   $$REC.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D3', 'REC',
   'D',
   $$For a sample of receivable balances or transactions: (a) agree the invoice to despatch evidence (goods despatch note, delivery confirmation, proof of service completion) — establishing that the transaction occurred; (b) agree to customer purchase order or contract — establishing the customer's obligation; (c) verify correct period — the despatch or service completion date falls within the reporting period; (d) verify the amount agrees to the sales ledger posting and the year-end balance. This procedure provides existence evidence (direction: ledger → support) complementary to the completeness direction tested in REV.D3 (direction: despatch → ledger).$$,
   4,
   $$REC.R1, REC.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D4', 'REC',
   'D',
   $$Evaluate and test the bad debt provision: (a) obtain management's methodology and assumptions — for IFRS 9, review the provision matrix (grouping by shared credit risk characteristics, historical loss rates, forward-looking adjustments per IFRS 9.5.5.17-18); for FRS 102, review the basis for identifying objective evidence of impairment and the measurement approach (FRS 102 s.11.25); (b) test the data feeding the calculation — agree aged debt report to the ledger; verify ageing accuracy by testing invoice dates; (c) challenge assumptions — compare historical loss rates to actual write-off experience; evaluate whether forward-looking factors (IFRS 9) are supported by external evidence; (d) for individually significant balances, assess recoverability individually — customer financial position, payment history, security held, legal action taken; (e) where management's provision differs from the auditor's assessment, propose as a judgemental misstatement per ISA 450 (cross-reference EST.D7). IT dependency: aged debt reports are typically system-generated — verify the accuracy of the ageing by testing a sample of invoice dates to source documents.$$,
   5,
   $$REC.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D5', 'REC',
   'D',
   $$Test receivables cut-off at the year end: (a) select a sample of sales transactions recorded in the last five working days before year end — agree to despatch evidence dated before year end (goods left the entity's control before the period end); (b) select a sample of sales transactions recorded in the first five working days after year end — verify despatch occurred after year end (goods did not leave before period end); (c) for credit notes issued after year end, verify whether they relate to pre-year-end sales and assess the impact on the year-end receivables balance and revenue; (d) where the entity uses an electronic invoicing system with automated posting, evaluate the system's cut-off controls. Cross-reference: REV.D1 (revenue cut-off operates on the income statement side); PAY.D3 (payables/purchases cut-off is the mirror test).$$,
   6,
   $$REC.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D6', 'REC',
   'D',
   $$(a) Scan the receivables ledger for credit balances — investigate whether these represent advance payments (reclassify to liabilities), overpayments, or mispostings; (b) where the entity has factoring, invoice discounting or other receivables financing arrangements: inquire of management and obtain the facility agreement; evaluate whether derecognition criteria are met — under IFRS 9.3.2.6, substantially all risks and rewards must be transferred for derecognition; under FRS 102 s.11.33, the entity must have transferred to the transferee the significant risks and rewards of ownership; (c) for recourse arrangements, verify that receivables remain on balance sheet and the advance is recorded as a liability; (d) verify disclosure of the arrangement terms and any security given over receivables. Cross-reference: CSH.D1 (bank confirmation will disclose factoring facilities).$$,
   7,
   $$REC.R1, REC.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.D7', 'REC',
   'D',
   $$(a) From the related party identification (RPT.D1), obtain a list of all related party receivable balances; (b) agree balances to the counterparty's records where possible (intercompany reconciliation for group entities; director loan account to director's confirmation); (c) assess the recoverability of related party receivables — director loan balances require particular scrutiny (CA 2006 s.197 approval; CTA 2010 s.455 tax charge if overdrawn at year end); (d) verify separate disclosure per IAS 24.18 / FRS 102 s.33.9 — amounts outstanding, terms, provisions, expense for bad debts; (e) for small companies applying s.1A, verify disclosure of transactions not at market value. Cross-reference: RPT.D2 (reconciliation), RPT.D4 (disclosure completeness), LON.D3 (director loan movements).$$,
   8,
   $$REC.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REC.P1', 'REC',
   'P',
   $$Where the receivables population is small (fewer than ~30 individually identifiable balances) and total receivables exceed CTT: test all balances above CTT individually using after-date cash receipts, invoice-to-despatch evidence, and confirmation where necessary. For remaining balances below CTT, perform REC.A1 analytics and investigate exceptions. This approach replaces sampling with full coverage of material items — typically more efficient for OMTs with concentrated customer bases.$$,
   9,
   $$REC.R1, REC.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- INV — Inventory & work in progress
-- Risks: 6  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R1', 'INV',
   $$Inventory quantities are overstated — items do not exist or are damaged/obsolete$$,
   $$Existence [BS]; Valuation and allocation [BS]$$,
   $$Inventory quantities recorded in the financial statements exceed the quantities physically present and in usable condition. Includes: goods counted inaccurately at the year-end stocktake; damaged, obsolete or slow-moving stock not written down or written off; goods recorded at multiple locations without adequate tracking; consignment stock held on behalf of third parties incorrectly included in the entity's inventory. Where the entity does not maintain a perpetual inventory system, the year-end count is the primary evidence of existence — weaknesses in count procedures directly affect inventory reliability. The auditor's attendance at the physical inventory count is required by ISA 501.04 unless impracticable. IT dependency: where the entity uses an inventory management system, quantities depend on accurate receipt, despatch and adjustment processing; cycle count systems require properly functioning exception reporting.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R2', 'INV',
   $$Inventory is not valued at the lower of cost and net realisable value$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Inventory cost is incorrectly determined or net realisable value (NRV) is not assessed. Includes: (a) Cost errors — standard cost variances not allocated; labour and overhead absorption rates inappropriate for manufacturing or contracting entities; first-in-first-out (FIFO) or weighted average cost not consistently applied; directly attributable costs included that should be expensed (IAS 2.16 / FRS 102 s.13.6); (b) NRV errors — selling price less costs to complete and sell not assessed for each product line or category; post-year-end selling prices below cost not identified; seasonal or fashion-sensitive stock not written down. Under both IAS 2 and FRS 102 s.13, inventory is measured at the lower of cost and estimated selling price less costs to complete and sell (NRV). IT dependency: where cost build-up is automated (standard cost modules, BOM explosion), valuation depends on master data accuracy — standard costs, absorption rates, BOM components.$$,
   false, 2,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R3', 'INV',
   $$Inventory is misclassified between categories$$,
   $$Classification [IS]; Valuation and allocation [BS]$$,
   $$Inventory is misclassified between raw materials, work-in-progress (WIP) and finished goods, or between categories within those headings. Misclassification affects: (a) the cost build-up (WIP includes conversion costs that raw materials do not); (b) NRV assessment (finished goods assessed against selling price, WIP against selling price less costs to complete); (c) financial statement presentation (IAS 2.36 / FRS 102 s.13.22 require disclosure by category). Elevated where the entity has manufacturing or contracting operations with material WIP balances. Cross-reference: PUR.R2 (cost of sales classification) addresses the income statement side.$$,
   false, 3,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R4', 'INV',
   $$Year-end inventory count procedures are inadequate or not observed$$,
   $$Existence [BS]; Completeness [BS]$$,
   $$Where the entity does not maintain a perpetual inventory system with adequate cycle counting, the year-end physical count is the primary (often sole) evidence for inventory quantities. Risks include: count instructions unclear or not followed; count teams inadequately supervised; items double-counted or omitted; movements during the count not controlled; count sheets not sequentially numbered or controlled; third-party locations not counted. ISA 501.04-08 requires the auditor to attend the physical inventory count (unless impracticable), perform test counts, evaluate management's count procedures, and retain evidence of the final inventory. Where attendance is impracticable, alternative procedures are required (ISA 501.07) — see INV.P1.$$,
   false, 4,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R5', 'INV',
   $$Inventory is recorded in the wrong period$$,
   $$Cut-off [IS]; Existence [BS]; Completeness [BS]$$,
   $$Goods received before year end are excluded from inventory (or included in inventory but not in payables), or goods despatched before year end are included in inventory (or excluded from inventory but not from receivables). The cut-off test ensures consistency between inventory, payables and receivables at the reporting date. Includes: goods in transit at year end — the entity may hold goods in transit from suppliers (included if risks transferred) or to customers (excluded if risks transferred); purchase invoices received after year end for goods received before year end (the unrecorded liabilities mirror). Cross-reference: REV.D1 (sales cut-off); PAY.D3 (purchases/payables cut-off).$$,
   false, 5,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('INV.R6', 'INV',
   $$Consignment inventory or inventory held by/for third parties is not properly accounted for$$,
   $$Existence [BS]; Rights and obligations [BS]$$,
   $$Inventory held by the entity on behalf of third parties (consignment-in) may be incorrectly included in the entity's own inventory, overstating existence. Conversely, inventory held by third parties on the entity's behalf (consignment-out, goods at external processors, bonded warehouses) may be omitted, understating completeness. The key distinction is whether risks and rewards of ownership have transferred: consignment-in stock belongs to the consignor; consignment-out stock belongs to the entity. For OMTs, common scenarios include: goods held at customer premises on sale-or-return; raw materials at subcontractors for processing; stock in bonded warehouses or fulfilment centres.$$,
   false, 6,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.A1', 'INV',
   'A',
   $$Perform analytical procedures on inventory: (a) gross margin analysis by product line or segment vs prior year, budget and industry benchmarks — investigate significant shifts that may indicate valuation issues (IAS 2 / FRS 102 s.13 — cost above NRV); (b) inventory days (inventory / cost of sales × 365) vs prior year — increasing days may indicate slow-moving or obsolete stock; (c) inventory turnover by category — identify slow-moving lines for NRV assessment; (d) compare inventory composition (raw materials : WIP : finished goods) to prior year — investigate significant shifts. Corroborative — not sufficient as the sole procedure for significant risks (ISA 330.21).$$,
   1,
   $$INV.R1, INV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D1', 'INV',
   'D',
   $$Attend the year-end physical inventory count in accordance with ISA 501.04-08: (a) evaluate management's count instructions — adequacy, sequential numbering of count sheets, movement controls, treatment of damaged/obsolete items, supervision arrangements; (b) observe count procedures in action — assess whether the instructions are being followed; (c) perform two-directional test counts — floor-to-sheet (existence direction) and sheet-to-floor (completeness direction); record sufficient detail to compare to the final inventory listing; (d) record cut-off information at the count — last GRN number, last despatch note number, details of any movements during the count; (e) inspect the physical condition of inventory — identify damaged, obsolete or slow-moving items for NRV consideration (INV.D3); (f) where inventory is held at multiple locations, assess which locations to attend based on materiality and risk; (g) retain evidence: completed test count sheets, photographs where appropriate, copies of count instructions.$$,
   2,
   $$INV.R1, INV.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D2', 'INV',
   'D',
   $$Test inventory pricing and valuation: (a) for a sample of inventory items, agree cost to recent purchase invoices (raw materials and finished goods purchased for resale), or to cost build-up records (manufactured items — materials, labour, production overhead per IAS 2.12-14 / FRS 102 s.13.5-9); (b) for manufactured items or WIP, test the overhead absorption rate — verify the basis (normal capacity per IAS 2.13), recalculate the rate, and assess consistency with prior year; (c) test NRV — compare carrying amount to post-year-end selling prices less estimated costs to complete and sell; for items where NRV is below cost, verify write-down is recorded; (d) verify the costing method (FIFO, weighted average) is consistently applied and appropriate; (e) for standard cost systems, verify that variances are allocated to inventory and cost of sales rather than expensed in full. Cross-reference: EST procedures for significant estimates (NRV write-downs, overhead absorption).$$,
   3,
   $$INV.R2, INV.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D3', 'INV',
   'D',
   $$Obtain the aged inventory analysis (or prepare one from purchase/receipt dates): (a) identify items with no movement for an extended period (typically >6-12 months depending on the entity's stock cycle); (b) for each slow-moving line, inquire of management about expected use or sale — challenge assertions with purchase order evidence, customer commitments, or usage data; (c) where NRV write-down is required, test management's estimate (selling price less costs to complete and sell) against supporting evidence; (d) where management has not provided for slow-moving stock, assess whether a provision should be proposed; (e) inspect physical condition notes from count attendance (INV.D1(e)) — corroborate ageing analysis with physical evidence of damage or deterioration.$$,
   4,
   $$INV.R1, INV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D4', 'INV',
   'D',
   $$Reconcile the final inventory to the financial statements: (a) agree test counts performed at attendance (INV.D1(c)) to the final inventory listing — investigate all differences; (b) reconcile the final inventory listing to the financial statements (count sheets → inventory summary → trial balance → financial statements); (c) review adjustments made between the count and the financial statements — verify they are supported (e.g. movements between count date and year end where counts are not at year end); (d) verify the count was complete — all locations, all categories, all count sheets accounted for.$$,
   5,
   $$INV.R1, INV.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D5', 'INV',
   'D',
   $$Test inventory cut-off at the year end: (a) using cut-off information recorded at count attendance (INV.D1(d)), verify that the last goods received before year end are included in both inventory and payables; (b) verify that the first goods received after year end are excluded from inventory and not in payables; (c) verify that goods despatched before year end are excluded from inventory and included in receivables; (d) test goods in transit at year end — establish whether risks and rewards had transferred at the reporting date (Incoterms where applicable); (e) cross-reference to PAY.D3 (purchases cut-off) and REV.D1 (sales cut-off) to ensure three-way consistency between inventory, payables and receivables at the reporting date.$$,
   6,
   $$INV.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.D6', 'INV',
   'D',
   $$(a) Obtain a schedule of all inventory held at third-party locations (external warehouses, subcontractors, fulfilment centres, customer premises on sale-or-return) — agree quantities to third-party confirmations or stock reports; (b) for material third-party holdings, consider whether attendance at the third-party location is necessary (ISA 501.04); (c) identify any consignment-in stock (stock held on behalf of third parties) — verify exclusion from the entity's inventory; (d) review agreements to determine whether risks and rewards of ownership have transferred; (e) verify that the entity's inventory listing includes all locations and that the GL balance is complete for all holdings the entity owns.$$,
   7,
   $$INV.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('INV.P1', 'INV',
   'P',
   $$Where attendance at the year-end count is impracticable (ISA 501.07): (a) attend a count at an alternative date — perform rollback or rollforward testing by verifying intervening transactions between the count date and the year end (purchases, sales, adjustments); (b) where no attendance is possible at any date, perform alternative procedures — physical inspection of inventory on hand at the date of the audit visit, combined with testing of purchases and sales records to roll back/forward to year end; (c) consider the implications for the audit opinion if alternative procedures cannot provide sufficient appropriate evidence (ISA 501.08 — scope limitation). Document the reason attendance was impracticable and the nature and extent of alternative procedures performed.$$,
   8,
   $$INV.R1, INV.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- PPE — Property, plant & equipment
-- Risks: 6  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R1', 'PPE',
   $$Tangible assets do not exist or the entity does not hold rights to them$$,
   $$Existence [BS]; Rights and obligations [BS]$$,
   $$Assets recorded on the fixed asset register may not physically exist at the reporting date — scrapped, stolen, or disposed assets may not have been removed from the register. Alternatively, assets may exist but the entity may not hold legal title or the right to use them: assets held in the personal name of a director or shareholder; assets subject to retention-of-title clauses; finance lease assets where the lease has terminated; assets pledged as security where the charge has crystallised. For OMTs, the fixed asset register is frequently maintained outside the accounting system (spreadsheet-based), increasing the risk of register-to-reality divergence.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R2', 'PPE',
   $$Revenue expenditure is capitalised or capital expenditure is expensed$$,
   $$Accuracy [IS]; Valuation and allocation [BS]$$,
   $$Expenditure that does not meet the capitalisation criteria is included in PPE (overstating assets and understating expenses), or expenditure meeting the criteria is expensed (overstating expenses and understating assets). IAS 16.7 / FRS 102 s.17.4 — capitalise where it is probable that future economic benefits will flow to the entity and the cost can be measured reliably. Includes: repairs and maintenance capitalised as improvements; directly attributable costs excluded from initial measurement (IAS 16.16-17 — delivery, installation, professional fees, testing); subsequent expenditure capitalised that does not enhance the asset beyond its original standard; small items expensed under a de minimis policy that cumulatively may be material. Where profit is under pressure, management may capitalise to improve current-period results — link to Susceptibility factor.$$,
   false, 2,
   $$Susceptibility, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R3', 'PPE',
   $$Depreciation charges do not reflect the pattern of economic benefit consumption$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Depreciation methods, useful lives, or residual values are inappropriate or inconsistently applied. Under IAS 16.60-62 / FRS 102 s.17.22-23, the depreciation method reflects the pattern of consumption of economic benefits; useful lives and residual values are reviewed at least annually (IFRS) or where there is an indication of change (FRS 102). Includes: stale useful lives not revised following changes in asset usage; residual values set at levels unsupported by market evidence; fully depreciated assets still in active use (indicating lives were too short — no current-year impact but flags a systematic issue); depreciation not charged from the date available for use or not ceased at the date of disposal/classification as held for sale. Cross-reference: EST procedures where depreciation involves significant estimation uncertainty.$$,
   false, 3,
   $$Subjectivity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R4', 'PPE',
   $$Impairment indicators exist but impairment is not recognised$$,
   $$Valuation and allocation [BS]$$,
   $$Internal or external indicators of impairment exist but management has not performed an impairment review, or the impairment review conclusion is unreasonable. IAS 36.12 / FRS 102 s.27.9 — indicators include: significant decline in market value; adverse changes in the entity's economic, legal or market environment; increases in market interest rates affecting value-in-use discount rates; the carrying amount of net assets exceeds market capitalisation; evidence of obsolescence or physical damage; significant adverse change in the extent or manner of use; internal reporting indicating economic performance worse than expected. Framework distinction: under FRS 102, goodwill is amortised (s.19.23) and tested only where indicators exist; under IFRS, goodwill is not amortised but tested annually (IAS 36.10). Recoverable amount is the higher of fair value less costs of disposal and value in use. Cross-reference: EST procedures for significant impairment estimates.$$,
   false, 4,
   $$Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R5', 'PPE',
   $$Revalued tangible assets are not stated at fair value$$,
   $$Valuation and allocation [BS]$$,
   $$Where the entity applies the revaluation model (IAS 16.31-42 / FRS 102 s.17.15B-15D), the carrying amount may not reflect fair value at the reporting date. Includes: valuations are stale (not performed with sufficient regularity); the valuer's competence, objectivity or methodology is deficient; assumptions underlying the valuation are unreasonable; the revaluation surplus and related deferred tax are incorrectly computed; depreciation is not adjusted to reflect the revalued amount. Elevated where the entity holds investment property at fair value (IAS 40 / FRS 102 s.16) and the valuation affects profit directly (FRS 102) or through OCI (IAS 16). Cross-reference: EST.R8 (management's expert) for valuer competence; EST.D8 for valuer evaluation procedures.$$,
   false, 5,
   $$Subjectivity, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PPE.R6', 'PPE',
   $$Disposed or scrapped assets are not derecognised or the gain/loss is incorrect$$,
   $$Completeness [BS]; Accuracy [IS]$$,
   $$Assets disposed of, scrapped or destroyed during the period are not removed from the fixed asset register, or the gain or loss on disposal is incorrectly computed. IAS 16.67-71 / FRS 102 s.17.28-30 — derecognise when no future economic benefits are expected; the gain or loss is the net disposal proceeds less carrying amount. Includes: proceeds not recorded (potential misappropriation — link to MOJ.R1 where override is involved); accumulated depreciation not eliminated on disposal; revaluation surplus not transferred to retained earnings on disposal (IAS 16.41); part-disposals of composite assets not separately identified.$$,
   false, 6,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.A1', 'PPE',
   'A',
   $$Perform a proof-in-total of the depreciation charge: (a) for each asset class, compute the expected depreciation charge using opening NBV, additions (pro-rated), disposals (pro-rated), useful lives and depreciation method; (b) compare the expected charge to the actual charge per the GL; (c) investigate variances beyond an acceptable threshold — common causes include mid-year additions/disposals, changes in useful lives, impairment write-downs, or errors. This analytical provides a high-level reasonableness check that is efficient for OMTs where the fixed asset register may not be fully integrated with the accounting system.$$,
   1,
   $$PPE.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D1', 'PPE',
   'D',
   $$For additions above CTT (or all additions above a de minimis threshold): (a) agree to supplier invoice — verify the amount, date and description; (b) assess whether the item meets the capitalisation criteria (IAS 16.7 / FRS 102 s.17.4 — probable future economic benefits; reliably measurable cost); (c) verify that directly attributable costs are correctly included (delivery, installation, professional fees, testing — IAS 16.16-17) and that non-attributable costs are excluded (administration, general overheads unless directly attributable); (d) confirm the useful life and depreciation method assigned are appropriate; (e) verify physical existence where practicable; (f) for internally generated assets (development costs), verify capitalisation criteria under IAS 38.57 / FRS 102 s.18.8H.$$,
   2,
   $$PPE.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D2', 'PPE',
   'D',
   $$For disposals during the period: (a) agree proceeds to remittance advice, bank receipt or sale agreement; (b) recompute the gain or loss on disposal (proceeds less carrying amount at date of disposal — cost less accumulated depreciation to date of derecognition); (c) verify the asset is removed from the fixed asset register and the GL; (d) where a revaluation surplus exists for the disposed asset, verify transfer to retained earnings (IAS 16.41 / FRS 102 s.17.15E); (e) scan the register for fully depreciated assets still recorded — inquire whether they are still in use or should be derecognised (no current-year profit impact but useful for assessing useful life estimates).$$,
   3,
   $$PPE.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D3', 'PPE',
   'D',
   $$Perform a two-directional physical verification of significant assets: (a) register-to-floor — select a sample of high-value items from the fixed asset register and physically verify their existence and condition at the entity's premises; (b) floor-to-register — during the site visit, select assets observed on the premises and trace back to the register, verifying they are recorded. Focus on: assets with the highest carrying amounts; assets in locations prone to loss or misuse; assets nearing the end of their useful life. Record the condition of assets inspected — evidence of obsolescence, damage or non-use supports the impairment indicator assessment (PPE.D4).$$,
   4,
   $$PPE.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D4', 'PPE',
   'D',
   $$Evaluate whether indicators of impairment exist (IAS 36.12 / FRS 102 s.27.9): (a) review external indicators — significant decline in asset values, adverse changes in economic or market conditions, increases in discount rates; (b) review internal indicators — evidence of obsolescence or physical damage (from PPE.D3), significant adverse change in the extent or manner of use, internal reports indicating underperformance of the asset or CGU; (c) where indicators exist, evaluate management's impairment assessment — the recoverable amount (higher of fair value less costs of disposal and value in use); (d) challenge key assumptions in value-in-use calculations — discount rate, cash flow projections, growth rates, terminal values; (e) for goodwill: under IFRS, verify annual impairment testing is performed regardless of indicators (IAS 36.10); under FRS 102, verify goodwill is amortised (s.19.23, maximum 5 years unless longer can be justified, max 10 years) and tested only where indicators exist; (f) where impairment is identified, verify the write-down is correctly recognised (income statement, or revaluation surplus first for revalued assets). Cross-reference: EST procedures for significant impairment estimates.$$,
   5,
   $$PPE.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D5', 'PPE',
   'D',
   $$Where the entity applies the revaluation model: (a) evaluate the valuer's competence, capabilities and objectivity (ISA 500.8 — management's expert; cross-reference EST.D8); (b) understand the valuation method and assess its appropriateness (comparable market transactions, depreciated replacement cost, income capitalisation); (c) challenge key assumptions — yield rates, comparable evidence, condition adjustments; (d) assess the frequency of revaluation — IAS 16.34 requires regularity sufficient to ensure the carrying amount does not differ materially from fair value; FRS 102 s.17.15C requires regularity; (e) recompute the revaluation surplus and verify the revaluation reserve movement in equity; (f) recompute the deferred tax impact — revaluation surpluses give rise to temporary differences (IAS 12 / FRS 102 s.29); (g) verify that depreciation is adjusted to reflect the revalued amount.$$,
   6,
   $$PPE.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.D6', 'PPE',
   'D',
   $$Verify completeness and accuracy of PPE disclosures: (a) reconciliation of gross carrying amount and accumulated depreciation at the beginning and end of the period — additions, disposals, impairment write-downs, revaluation movements, reclassifications, depreciation charge (IAS 16.73 / FRS 102 s.17.31); (b) measurement bases, useful lives and depreciation methods per class (IAS 16.73 / FRS 102 s.17.31); (c) where revalued — the effective date of revaluation, whether an independent valuer was involved, the methods and significant assumptions, the carrying amount that would have been recognised under the cost model (IAS 16.77 / FRS 102 s.17.15E); (d) capital commitments (IAS 16.74(c) / CA 2006 s.410A — contracted but not provided for); (e) title restrictions and assets pledged as security (IAS 16.74 / FRS 102 s.17.32).$$,
   7,
   $$PPE.R1, PPE.R3, PPE.R4, PPE.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PPE.P1', 'PPE',
   'P',
   $$For OMTs with a small and stable asset base (few additions or disposals, immaterial carrying amounts relative to total assets): (a) perform PPE.A1 (depreciation proof-in-total) as the primary procedure for the depreciation charge; (b) test any additions above CTT per PPE.D1; (c) for the opening balance, agree to prior-year signed accounts; (d) physical verification may be performed on a rotational basis — verify a sample of the highest-value items and all additions in the period rather than a full two-directional exercise. This approach is proportionate for entities where PPE is not material or where the register is small.$$,
   8,
   $$PPE.R1, PPE.R2, PPE.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- PAY — Payables (trade creditors)
-- Risks: 5  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PAY.R1', 'PAY',
   $$Trade payables are understated — liabilities for goods and services received are not recorded$$,
   $$Completeness [BS]$$,
   $$Liabilities for goods and services received by the reporting date are not recorded in the purchase ledger, understating both payables and expenses. This is the primary risk in the payables area because the natural testing direction is completeness (understatement). Common causes: the purchase ledger is closed before all year-end invoices are received; goods received near year end are not accrued; suppliers are paid by direct debit or standing order without matching to purchase invoices; credit card liabilities are not reconciled. Elevated where the entity has a compressed close process and limited accruals capability. The mirror test is PAY.D2 (unrecorded liabilities search).$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PAY.R2', 'PAY',
   $$Trade payable balances are not accurate — amounts do not agree to underlying obligations$$,
   $$Accuracy [IS]; Valuation and allocation [BS]$$,
   $$Amounts recorded in the purchase ledger do not agree to the entity's actual obligations to suppliers. Includes: supplier statements not reconciled — disputed items, unmatched invoices, or mispostings remain unresolved; duplicate invoices posted; foreign currency payables not retranslated at the closing rate; debit balances on creditors (overpayments, prepayments or returns) not reclassified to receivables where material. Cross-reference: REC.D6 (credit balances on receivables are the mirror issue).$$,
   false, 2,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PAY.R3', 'PAY',
   $$Accrued liabilities are understated — recurring costs are not accrued at the period end$$,
   $$Completeness [BS]; Accuracy [IS]$$,
   $$Recurring costs that have been incurred but not invoiced by the reporting date are not accrued, understating both liabilities and expenses. Distinguished from PAY.R1: PAY.R1 covers liabilities arising from specific invoiced purchases; PAY.R3 covers liabilities for ongoing services and periodic costs where the invoice has not yet been received — utilities, professional fees, rent, insurance, rates, subscriptions, audit fees, bonuses, commissions. Under IAS 37.11 / FRS 102 s.21.3, accruals are liabilities for goods or services received but not yet paid for or invoiced — they are within the scope of financial liabilities, not provisions. Includes: accruals released in the subsequent period without an offsetting invoice (may indicate prior-year over-accrual to manage profits — link to MOJ.R1 where override is involved).$$,
   false, 3,
   $$Susceptibility, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PAY.R4', 'PAY',
   $$Purchases and payables are recorded in the wrong period$$,
   $$Cut-off [IS]$$,
   $$Purchase transactions and the corresponding payable are recorded in the wrong accounting period. Goods received before year end but invoiced after year end may be excluded from both payables and cost of sales (understatement). Conversely, goods received after year end may be recorded in payables before year end (overstatement). The payables cut-off test verifies that the recording of purchases is consistent with the physical receipt of goods and services at the period boundary. Cross-reference: INV.D5 (inventory cut-off); REV.D1 (revenue cut-off) — the three cut-off tests operate together at the balance sheet date.$$,
   false, 4,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PAY.R5', 'PAY',
   $$Debit balances on the purchase ledger are not investigated or reclassified$$,
   $$Classification [IS]; Existence [BS]$$,
   $$Debit balances within the purchase ledger represent prepayments, overpayments, returned goods or mispostings. Where material, debit balances should be reclassified as assets (prepayments or receivables) rather than netted against creditors. Netting is permitted only where a legally enforceable right of set-off exists and the entity intends to settle net (IAS 32.42 / FRS 102 s.11.38A). Common in OMTs where payments on account or refunds are posted to the purchase ledger without reclassification. Cross-reference: REC.D6 (credit balances on receivables is the mirror issue).$$,
   false, 5,
   $$Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.A1', 'PAY',
   'A',
   $$Perform analytical procedures on trade payables: (a) compute creditor days (trade payables / purchases × 365) and compare to prior year and to supplier payment terms — a decrease may indicate unrecorded liabilities; (b) compare key supplier balances year-on-year — investigate significant decreases (may indicate unrecorded invoices or changed payment patterns); (c) compare the accruals balance year-on-year and as a percentage of total expenses — investigate significant decreases; (d) review the ageing of payables — investigate amounts outstanding beyond normal terms. Corroborative — not sufficient as the sole procedure for significant risks (ISA 330.21).$$,
   1,
   $$PAY.R1, PAY.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D1', 'PAY',
   'D',
   $$For the largest and most active suppliers (by value and transaction volume), and for a sample of unusual or new suppliers: (a) obtain supplier statements at or near the year end; (b) reconcile each statement to the purchase ledger balance; (c) investigate reconciling items — invoices on the statement not in the ledger (potential unrecorded liabilities); amounts in the ledger not on the statement (potential mispostings or disputes); timing differences (invoices in transit); (d) for reconciling items representing unrecorded liabilities, verify whether the amount should be accrued at the year end; (e) where supplier statements are unavailable, extend the unrecorded liabilities search (PAY.D2) and consider confirmation.$$,
   2,
   $$PAY.R1, PAY.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D2', 'PAY',
   'D',
   $$Perform a search for unrecorded liabilities — the primary completeness test for trade payables: (a) examine invoices received after the year end but relating to goods or services received before the year end — trace to the purchase ledger and verify that a liability is recorded (either as a creditor or an accrual); (b) examine payments made after the year end — verify that the corresponding liability was recorded at the year end; (c) the search period should extend from the year end to the date of audit fieldwork or a minimum of two months post year end, covering the typical invoice receipt lag for the entity's suppliers; (d) for items identified as unrecorded, assess materiality and propose adjustment where the aggregate exceeds CTT. This is the most important procedure in the payables area.$$,
   3,
   $$PAY.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D3', 'PAY',
   'D',
   $$Test the purchases and payables cut-off at the year end: (a) select a sample of GRNs (goods received notes) or delivery notes dated before the year end — verify the corresponding invoice is recorded in payables or accrued; (b) select a sample of GRNs dated after the year end — verify the invoice is not recorded in pre-year-end payables; (c) for service-based expenses (where no GRN exists), verify the period of service to contracts or invoices; (d) reconcile the cut-off information recorded during the inventory count (INV.D1(d)) to the payables ledger — the last GRN before year end should correspond to a recorded liability. Cross-reference: INV.D5 (inventory cut-off); REV.D1 (revenue cut-off).$$,
   4,
   $$PAY.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D4', 'PAY',
   'D',
   $$Test the completeness and accuracy of accruals at the year end: (a) obtain the accruals schedule — agree to the prior-year schedule and investigate items added, removed or changed; (b) for each material accrual, test to post-year-end invoice or other supporting evidence — verify the amount and that the expense relates to the pre-year-end period; (c) for recurring items (utilities, rent, professional fees, insurance, rates), verify that an accrual or prepayment is recorded by reference to the most recent invoice and the period it covers; (d) challenge accruals that are unchanged from the prior year without supporting evidence — stale accruals may indicate over-provision in prior years; (e) investigate accruals released without settlement — where an accrual is reversed without an offsetting invoice, assess whether the original accrual was genuine (released accruals used to manage profits are a manipulation indicator — link to MOJ.R1). Cross-reference: EXP.D2 (expense accruals testing coordinates with this procedure).$$,
   5,
   $$PAY.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D5', 'PAY',
   'D',
   $$(a) Extract all debit balances from the purchase ledger at the year end; (b) investigate the nature of each material debit balance — prepayments (reclassify to prepayments), supplier refunds due (reclassify to receivables), returns credited (net against payable if permitted under IAS 32.42 / FRS 102 s.11.38A, otherwise reclassify), or mispostings (correct); (c) where aggregate debit balances are material relative to the gross payables balance, assess whether reclassification is required for fair presentation; (d) for the largest debit balances, obtain supporting documentation (payment records, credit notes, return authorisations).$$,
   6,
   $$PAY.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.D6', 'PAY',
   'D',
   $$Verify completeness and accuracy of payables disclosures: (a) current/non-current classification of trade and other payables (IAS 1.60-76 / FRS 102 s.4.7); (b) separate presentation of trade payables, amounts owed to group undertakings, amounts owed to related parties, other payables, accruals (s.1A / CA 2006 Sch 1A); (c) payment practices reporting — where applicable (large companies), verify the payment practices and performance report is consistent with the financial statements; (d) for entities reporting under CA 2006, verify that the statutory categories are correctly populated.$$,
   7,
   $$PAY.R1, PAY.R2, PAY.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PAY.P1', 'PAY',
   'P',
   $$Where supplier statements cannot be obtained for a sufficient number of key suppliers: (a) extend the unrecorded liabilities search period (PAY.D2) — test payments and invoices received up to the date of audit report sign-off; (b) for the largest suppliers, consider requesting a balance confirmation directly from the supplier (applying ISA 505 principles — control the process, evaluate responses); (c) compare purchase volumes by supplier year-on-year and investigate significant decreases in the final months (may indicate unrecorded year-end invoices); (d) review purchase orders outstanding at the year end and assess whether the goods or services have been received. This approach compensates for the absence of supplier statements as corroborating evidence.$$,
   8,
   $$PAY.R1, PAY.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- LON — Loans & borrowings
-- Risks: 5  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LON.R1', 'LON',
   $$Loans and borrowings are not classified at appropriate amounts between current and non-current$$,
   $$Classification and understandability [P&D]; Valuation and allocation [BS]$$,
   $$The current/non-current split of borrowings does not reflect the contractual terms at the reporting date. Includes: loan tranches maturing within 12 months not reclassified to current; revolving credit facilities presented as non-current despite being repayable on demand; covenant breaches at the reporting date triggering acceleration clauses that reclassify the entire loan as current (IAS 1.74–76 / FRS 102 s.4.7). The classification assessment must be performed at the reporting date, not based on expected refinancing or waivers obtained after the reporting date (IAS 1.75 — a waiver received after the reporting date does not restore non-current classification under IFRS; under FRS 102 the treatment may differ). IT dependency: where loan amortisation schedules are system-generated, master data accuracy (maturity dates, repayment terms) affects the classification output. Cross-reference: GCN.R1 — covenant breaches have a direct going concern linkage under ISA 570 (Revised 2024).$$,
   false, 1,
   $$Complexity, Change$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LON.R2', 'LON',
   $$Loans and borrowings are not measured at appropriate amounts$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Borrowings measured at amortised cost contain errors in the effective interest rate (EIR) calculation — arrangement fees, transaction costs and premiums not correctly amortised over the instrument's life. Under FRS 102 s.11, basic financial liabilities are measured at amortised cost using the EIR method; non-basic instruments (s.12) are measured at fair value through profit or loss — the basic/non-basic classification test requires evaluation of the instrument's terms against s.11.9 criteria (contractual return is fixed, variable based on a single referenced rate, or a combination). Under IFRS 9, measurement depends on classification — financial liabilities are generally at amortised cost unless designated at fair value or held for trading. The IFRS 9 SPPI (solely payments of principal and interest) test applies to financial assets, not liabilities, but the business model assessment and fair value option remain relevant for complex liability structures. For simple bank loans common in OMTs, amortised cost applies under both frameworks — the distinction matters for convertible instruments, profit-participating loans and instruments with embedded derivatives. IT dependency: where EIR calculations are automated in accounting software, verify the system handles fee amortisation correctly.$$,
   false, 2,
   $$Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LON.R3', 'LON',
   $$Borrowings and related obligations have not been completely recorded$$,
   $$Completeness [BS]$$,
   $$Borrowings, credit facilities, guarantees, pledges, offset arrangements or informal funding are not recorded or disclosed. Includes: director or intercompany loans not formalised; oral overdraft arrangements; supplier financing (reverse factoring) with extended payment terms that may constitute borrowings; hire purchase agreements not recognised as liabilities (FRS 102 s.20 / IFRS 16). Elevated in owner-managed entities where funding arrangements may be informal, undocumented or made between connected parties. CA 2006 s.413 requires disclosure of loans and quasi-loans to directors; CTA 2010 s.455 imposes a tax charge on overdrawn director loan accounts — an overdrawn DLA not identified means both a financial statement and tax error. Cross-reference: RPT.R1 (related party completeness) for intercompany and director balances.$$,
   false, 3,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LON.R4', 'LON',
   $$Covenant compliance status is not accurately assessed or disclosed$$,
   $$Accuracy and valuation [P&D]; Classification and understandability [P&D]$$,
   $$Covenant test results at reporting-date test dates are incorrectly computed, or a breach at the reporting date is not reflected in classification and disclosure. Covenant definitions in loan agreements frequently differ from GAAP measures (e.g. adjusted EBITDA, tangible net worth with specific exclusions) — applying GAAP figures without adjustment produces incorrect test results. A breach at the reporting date triggers potential acceleration and current classification (see LON.R1). ISA 570 (Revised 2024) requires the auditor to evaluate covenant compliance as part of the going concern assessment — a breach or near-breach is an event or condition that, on a gross basis, may cast significant doubt. Cross-reference: GCN.R1, GCN.D1 (going concern assessment and gross-basis identification).$$,
   false, 4,
   $$Uncertainty, Change$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LON.R5', 'LON',
   $$Borrowings disclosures are incomplete or misleading$$,
   $$Completeness [P&D]; Classification and understandability [P&D]; Accuracy and valuation [P&D]$$,
   $$Disclosures of borrowings do not meet framework requirements. IFRS 7 requires: carrying amount by category, maturity analysis, nature and extent of risks, fair value disclosure for loans at amortised cost; FRS 102 s.11.40–48 and s.12.26–29 require: carrying amount, interest, maturity profile, details of collateral, defaults and breaches. Additionally: CA 2006 Sch.1 paras 50–51 require aggregate amounts of debts repayable in more than five years and details of security; FRS 102 s.1A requires simplified disclosures for small entities. Disclosure of related party borrowings (IAS 24 / FRS 102 s.33) is a separate but overlapping requirement — cross-reference RPT.R2.$$,
   false, 5,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.A1', 'LON',
   'A',
   $$Compute expected interest charge from weighted average borrowing balances and contracted rates for each facility; compare to recorded interest expense and capitalised interest (if any). Investigate variances beyond CTT — a significant positive variance (charge higher than expected) may indicate unrecorded borrowings; a significant negative variance may indicate misapplied rates or unrecorded repayments. For variable-rate borrowings, use the period-average reference rate plus the contractual margin. Corroborative — not sufficient as sole procedure for significant risks.$$,
   1,
   $$LON.R2, LON.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D1', 'LON',
   'D',
   $$For bank borrowings: agree balances, facilities, security and terms to bank confirmation (ISA 505 — obtained through CSH.D1 bank confirmation process; ensure the confirmation request covers all borrowing relationships, not only current account balances). For non-bank lenders (related parties, finance companies, other entities): obtain direct confirmation (ISA 505.07 — auditor maintains control) or, where impracticable, agree to lender statements, loan agreements and post-year-end correspondence. Recompute interest accrued at the reporting date. Agree facility terms (drawdown limits, repayment schedules, security, covenants) to the original agreement and any subsequent amendments.$$,
   2,
   $$LON.R2, LON.R3, LON.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D2', 'LON',
   'D',
   $$For each material borrowing measured at amortised cost: (a) identify transaction costs (arrangement fees, legal fees, broker fees) and any premium or discount; (b) recompute the EIR that exactly discounts the expected cash flows to the net proceeds; (c) verify that the carrying amount at the reporting date equals the net present value of remaining cash flows discounted at the EIR; (d) verify the split of the period's interest charge between the cash coupon and the EIR amortisation. For simple fixed-rate bank loans with immaterial fees, verify the carrying amount agrees to the loan balance per the lender.$$,
   3,
   $$LON.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D3', 'LON',
   'D',
   $$(a) Current/non-current: for each borrowing, compare the contractual repayment date to the reporting date — amounts due within 12 months are current; evaluate whether any covenant breach at the reporting date triggers acceleration (see LON.D4); verify any refinancing or waiver obtained before the reporting date and assess whether it restores non-current classification (IAS 1.75 vs FRS 102 position). (b) Instrument classification — FRS 102: for each instrument, evaluate against s.11.9 basic criteria (contractual return, referenced rate) — instruments failing the test are s.12 "other" and require fair value measurement; document the conclusion. IFRS 9: verify classification as amortised cost or FVTPL; evaluate any fair value option elections. (c) For convertible instruments: verify the split between liability and equity components (IAS 32 / FRS 102 s.22.13–15).$$,
   4,
   $$LON.R1, LON.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D4', 'LON',
   'D',
   $$(a) Obtain the covenant definitions from the loan agreement — not the management summary; (b) for each financial covenant at the most recent test date(s) up to and including the reporting date, independently recompute the covenant metric using the agreement's definitions (which may differ from GAAP), not management's calculation; (c) compare to the covenant threshold — document headroom or breach; (d) where breached at the reporting date: assess impact on classification (LON.R1), going concern (GCN.R1) and disclosure; (e) where close to breach ("close call"): assess whether disclosure of the risk is required (IAS 1.125 / FRS 102 s.8.7 — sources of estimation uncertainty); (f) for covenants tested after the reporting date: evaluate whether post-year-end results provide evidence of conditions existing at the reporting date.$$,
   5,
   $$LON.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D5', 'LON',
   'D',
   $$(a) Obtain a schedule of all director, shareholder and intercompany loan balances; (b) agree opening balances to prior-year signed accounts; (c) test movements to bank statements, board minutes and supporting documentation; (d) for overdrawn director loan accounts: compute the s.455 CTA 2010 tax charge and verify it is provided for; assess whether the loan has been repaid within nine months of the year end (the s.455 relief window); (e) verify disclosure under CA 2006 s.413 (loans and quasi-loans to directors) and FRS 102 s.33 / IAS 24 (related party transactions); (f) assess whether interest is charged at a market rate — if not, evaluate the accounting implications (FRS 102 s.11.13 for below-market loans from a related party; IFRS: IAS 24 disclosure of terms). Cross-reference: RPT.D2, RPT.D3.$$,
   6,
   $$LON.R3, LON.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.D6', 'LON',
   'D',
   $$Against the applicable framework disclosure checklist: (a) verify carrying amount by category and maturity band; (b) verify details of security given over assets; (c) verify disclosure of defaults and breaches (even if waived); (d) verify the maturity analysis shows contractual undiscounted cash flows for each significant class (IFRS 7.39 / FRS 102 s.11.42); (e) verify CA 2006 requirements for aggregate debts due after five years; (f) for entities applying s.1A: verify the reduced disclosure set is complete and correctly applied.$$,
   7,
   $$LON.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LON.P1', 'LON',
   'P',
   $$Where the entity has three or fewer borrowing facilities (common in OMTs): test every facility in full — agree balance, terms, classification and EIR — rather than sampling. This pragmatic approach often takes less time than designing a sampling strategy for small populations and provides complete coverage.$$,
   8,
   $$LON.R1, LON.R2, LON.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- PRV — Provisions & contingencies
-- Risks: 6  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R1', 'PRV',
   $$Provisions are not recognised when required, or are recognised without a present obligation$$,
   $$Completeness [BS]; Existence [BS]$$,
   $$Provisions required by the applicable framework are not recognised (completeness direction) — IAS 37.14 / FRS 102 s.21.4 recognition criteria: (a) present obligation from a past event, (b) probable outflow of economic benefits, (c) reliable estimate. Conversely, provisions may be recognised where no genuine obligation exists (existence direction) — "big bath" or profit-smoothing provisions created in good years and released in poor years. The probability threshold is subjective: "probable" under IAS 37 means "more likely than not" (>50%); FRS 102 s.21.4 uses the same threshold. Management has discretion on whether specific situations meet the criteria, particularly for legal claims, restructuring, and warranty obligations. Cross-reference: EST.R5 (management bias in estimates).$$,
   false, 1,
   $$Subjectivity, Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R2', 'PRV',
   $$Provisions are not measured at the best estimate of the expenditure required$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$The amount recognised as a provision does not represent the best estimate of the expenditure required to settle the present obligation at the reporting date. Includes: legal provisions based on optimistic or pessimistic assumptions without adequate basis; warranty provisions calculated from insufficient claims data; restructuring provisions including costs not directly and necessarily caused by the restructuring (IAS 37.80 / FRS 102 s.21.11C); dilapidations provisions using incorrect cost assumptions, discount rates or remaining lease terms. Where the effect of the time value of money is material, the provision must be the present value of the expected expenditure (IAS 37.45 / FRS 102 s.21.7) — discount rate selection is judgemental. For large populations of obligations (e.g. warranties), the expected value method is required (IAS 37.39); for a single obligation, the most likely outcome may be the best estimate (IAS 37.40). Cross-reference: EST procedures apply to all material provision measurements.$$,
   false, 2,
   $$Subjectivity, Uncertainty, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R3', 'PRV',
   $$Contingent liabilities are not disclosed or disclosures are incomplete$$,
   $$Completeness [P&D]; Accuracy and valuation [P&D]$$,
   $$Contingent liabilities — possible obligations where the outflow is not probable, or probable obligations that cannot be reliably estimated — are not disclosed. IAS 37.86 / FRS 102 s.21.15 require disclosure of: the nature of the contingency, an estimate of its financial effect (or a statement that such estimate cannot be made), an indication of the uncertainties, and the possibility of any reimbursement. Particular sources of undisclosed contingencies: legal claims where the solicitor advises the outcome is "possible" but not "probable"; guarantees and indemnities given on behalf of group companies or related parties; pending tax enquiries (cross-reference TAX.R3); environmental remediation obligations; product liability claims. The boundary between provision and contingent liability is subjective — a "probable" outflow requires a provision; a "possible" outflow requires disclosure. ISA 501.09 provides for direct communication with the entity's legal counsel to obtain audit evidence regarding litigation and claims.$$,
   false, 3,
   $$Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R4', 'PRV',
   $$Lease reinstatement and dilapidation obligations are not provided for or are incorrectly measured$$,
   $$Completeness [BS]; Valuation and allocation [BS]$$,
   $$Where the entity occupies leased premises with reinstatement clauses requiring return to original condition at lease expiry, a provision should be recognised from lease inception (IAS 37.14 — the obligation arises from the past event of entering the lease with a reinstatement clause; FRS 102 s.21.4 is equivalent). Common in OMTs: the dilapidation provision is often absent until the lease approaches expiry, or is set up at an inadequate amount. Measurement requires assumptions about: reinstatement costs (which may require a surveyor's estimate for significant premises), the remaining lease term (including any extension options the entity is reasonably certain to exercise), and the discount rate. Under IFRS 16, the initial estimate forms part of the right-of-use asset cost (IFRS 16.24(d)); under FRS 102, it is a provision linked to the leased asset. Cross-reference: LEA.R1 (lease identification), LEA.D4 (lease modifications).$$,
   false, 4,
   $$Complexity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R5', 'PRV',
   $$Onerous contracts are not identified or provided for$$,
   $$Completeness [BS]; Valuation and allocation [BS]$$,
   $$A contract is onerous where the unavoidable costs of meeting the obligations under it exceed the economic benefits expected (IAS 37.66 / FRS 102 s.21.4 — same principle). The provision is the lower of the cost of fulfilling the contract and the penalty for not fulfilling it (IAS 37.68). Elevated where the entity has experienced significant business changes — loss of a key customer, market downturn, office relocation leaving vacant leased space. The definition of "unavoidable costs" under IFRS was clarified by amendments to IAS 37 (effective 1 January 2022) to include directly related costs (both incremental and an allocation of other costs), not only incremental costs. FRS 102 does not specify this distinction. Cross-reference: LEA area for onerous lease obligations (IFRS 16 entities account for these through the lease model, not IAS 37).$$,
   false, 5,
   $$Subjectivity, Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRV.R6', 'PRV',
   $$Provisions and contingent liabilities are not updated for events after the reporting date$$,
   $$Valuation and allocation [BS]; Completeness [P&D]$$,
   $$Post-balance-sheet events that provide additional evidence about conditions existing at the reporting date (adjusting events under IAS 10 / FRS 102 s.32) are not reflected in provisions. Includes: settlement of a legal claim confirming the obligation existed at the reporting date; receipt of information indicating an asset was impaired; determination of the cost of assets purchased before the reporting date. Conversely, non-adjusting events that are material may require disclosure even though they do not affect the provision measurement — e.g. a new legal claim after the reporting date. The cut-off between adjusting and non-adjusting events is judgemental. The auditor must consider events up to the date of the auditor's report (ISA 560).$$,
   false, 6,
   $$Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.A1', 'PRV',
   'A',
   $$Obtain the provisions schedule showing opening balance, additions, utilisations, releases and closing balance for each class. Compare to prior year: (a) investigate provisions held unchanged for multiple periods — a static provision likely indicates either inadequate re-estimation or an obligation that no longer exists (supports PRV.R1 existence testing); (b) investigate released provisions — was the release justified, or is it being used to inflate current-year profit? (supports EST.R5 bias assessment); (c) compare aggregate provisions as a percentage of revenue or relevant expense base to prior periods and industry benchmarks. Corroborative — not sufficient as sole procedure for significant risks.$$,
   1,
   $$PRV.R1, PRV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D1', 'PRV',
   'D',
   $$For each material provision: (a) identify the past event giving rise to the obligation — legal claim, contractual commitment, constructive obligation from published policies or past practice; (b) evaluate whether the outflow is probable (>50%) — test against supporting evidence (legal opinions, correspondence, board minutes, claims history); (c) evaluate whether a reliable estimate can be made; (d) for provisions recognised: verify all three IAS 37.14 / FRS 102 s.21.4 criteria are met. For provisions released: verify the obligation no longer exists or the outflow is no longer probable. For the existence direction: scan for provisions that may have been created without a genuine obligation — examine board minutes for general or unspecified provisions.$$,
   2,
   $$PRV.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D2', 'PRV',
   'D',
   $$For each material provision (ISA 540 (Revised) response approach): (a) evaluate the estimation method — expected value for large populations (warranties), most likely outcome for single obligations (legal claims); (b) challenge key assumptions against external evidence — cost estimates to independent quotes or surveyor reports, probability assessments to legal counsel opinions, discount rates to market rates (risk-free rate adjusted for risk specific to the liability, per IAS 37.47); (c) evaluate whether the discount rate and remaining settlement period are appropriate; (d) for restructuring provisions: verify the entity has a detailed formal plan and has raised a valid expectation in those affected (IAS 37.72 / FRS 102 s.21.11B); verify only directly attributable costs are included (IAS 37.80); (e) develop an auditor's estimate or range where management's assumptions are not adequately supported — treat differences per EST.D7. Cross-reference: EST.D4 (assumption challenge), EST.D6 (auditor's estimate).$$,
   3,
   $$PRV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D3', 'PRV',
   'D',
   $$(a) Request a letter from the entity's solicitor(s) in line with ISA 501.09 — the request should be prepared by management, sent by the auditor, and should ask the solicitor to communicate directly with the auditor regarding litigation, claims and assessments; (b) where the solicitor's response identifies claims assessed as "possible" — evaluate whether the disclosure is adequate (IAS 37.86 / FRS 102 s.21.15); (c) scan board minutes for references to disputes, claims or regulatory matters; (d) review legal fee invoices for matters not disclosed by management; (e) inquire of management and TCWG about claims, potential claims, and guarantees or indemnities given; (f) review post-year-end correspondence for new information about existing or new claims. Where the solicitor declines to respond or the response is inadequate: consider the implications for the audit opinion (ISA 501.11 — scope limitation).$$,
   4,
   $$PRV.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D4', 'PRV',
   'D',
   $$(a) Review all lease agreements for reinstatement or dilapidation clauses; (b) where a provision exists: test the cost assumption against independent evidence (surveyor's estimate, comparable reinstatement projects, prior actual costs for similar premises); test the remaining term to the lease expiry or break date (verify consistency with LEA lease schedule); test the discount rate; recompute the provision; (c) where no provision exists and a reinstatement clause is present: assess whether the clause creates a present obligation — if so, the absence of a provision is a misstatement; document the rationale for no provision only where the clause does not create a present obligation (e.g. the entity has a reasonable expectation of waiver evidenced by past practice with the same landlord); (d) where the entity uses a management's expert (surveyor): evaluate per EST.D8 (competence, capabilities, objectivity, data, methods). Cross-reference: LEA.D1 (complete lease schedule), EST.D8 (management's expert).$$,
   5,
   $$PRV.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D5', 'PRV',
   'D',
   $$(a) Inquire of management whether any contracts are or may be onerous — specifically ask about: loss-making customer contracts, vacant leased premises, above-market supply contracts, long-term commitments where the market has moved; (b) for identified onerous contracts: verify the unavoidable cost calculation (the lower of fulfilment cost and termination penalty); verify that unavoidable costs include an allocation of directly related costs, not only incremental costs (IAS 37, as amended effective 1 January 2022 — note FRS 102 does not specify this); (c) for IFRS 16 entities: verify that onerous lease assessments are performed through the lease impairment model (ROU asset impairment under IAS 36), not through IAS 37 provisions; (d) where management asserts no onerous contracts exist: corroborate by scanning for contracts with post-year-end cancellation, loss-making projects, and premises vacancies.$$,
   6,
   $$PRV.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D6', 'PRV',
   'D',
   $$(a) Review events after the reporting date up to the date of the auditor's report for information affecting provisions and contingencies (ISA 560); (b) for adjusting events: verify provisions are updated — settlement of claims, receipt of cost information, resolution of uncertainties; (c) for non-adjusting events that are material: verify disclosure; (d) specific review: post-year-end legal correspondence, settlement offers, insurance claim developments, regulatory actions, customer complaints resulting in claims.$$,
   7,
   $$PRV.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRV.D7', 'PRV',
   'D',
   $$Against the applicable framework disclosure checklist: (a) provisions note — opening/closing reconciliation for each class, brief description of nature, expected timing of outflows, indication of uncertainties, expected reimbursement (IAS 37.84–85 / FRS 102 s.21.14); (b) contingent liabilities note — nature, estimate of financial effect (or statement that estimate cannot be made), uncertainties, possibility of reimbursement (IAS 37.86 / FRS 102 s.21.15); (c) where extremely rare disclosure exemption is taken (IAS 37.92 — disclosures prejudicial to the entity's position in a dispute): verify the conditions are met and minimum disclosure is given. For s.1A reporters: verify reduced disclosures are correct and complete.$$,
   8,
   $$PRV.R3, PRV.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- LEA — Leases
-- Risks: 7  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R1', 'LEA',
   $$Arrangements containing leases have not been completely identified$$,
   $$Completeness [BS]$$,
   $$Arrangements containing a lease are not identified, resulting in unrecognised right-of-use assets and lease liabilities (IFRS 16) or unrecognised finance lease assets and liabilities / undisclosed operating lease commitments (FRS 102 s.20). Sources of unidentified leases: service contracts with embedded leases (IT outsourcing, managed print, fleet management — the IFRS 16 definition of a lease is "a contract, or part of a contract, that conveys the right to use an asset for a period of time in exchange for consideration" which is broader than the FRS 102 risks-and-rewards approach); informal premises arrangements without written leases; hire purchase agreements; peppercorn or below-market leases from related parties; licences that are in substance leases. Elevated where the entity has undergone changes — office relocations, fleet renewals, IT infrastructure changes — introducing new arrangements. Cross-reference: LON.R3 (completeness of borrowings — hire purchase), PPE.R1 (asset existence — ROU assets).$$,
   false, 1,
   $$Complexity, Change$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R2', 'LEA',
   $$Leases are not correctly classified between finance and operating$$,
   $$Classification and understandability [P&D]; Valuation and allocation [BS]$$,
   $$**[FRS 102 only]** The finance/operating classification under FRS 102 s.20.5 (transfer of substantially all risks and rewards of ownership) is incorrect. Classification is judgemental — indicators include: transfer of ownership at lease end, bargain purchase option, lease term is for the major part of the asset's economic life, present value of minimum lease payments substantially equals fair value, specialised nature of the asset. Borderline cases include: hire purchase agreements (usually finance leases); long property leases with break clauses (the exercisability of break options affects the lease term assessment); equipment leases with guaranteed residual values. Incorrect classification has a material impact: a finance lease creates an asset and liability on the balance sheet; an operating lease results in straight-line rental expense and a commitments disclosure only. Not applicable under IFRS 16 where nearly all leases are on-balance-sheet (see LEA.R3).$$,
   false, 2,
   $$Subjectivity, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R3', 'LEA',
   $$Right-of-use assets and lease liabilities are not measured at appropriate amounts$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$**[IFRS 16 only]** Initial or subsequent measurement of the ROU asset or lease liability contains errors. Initial measurement: the lease liability is the present value of lease payments not paid at the commencement date, discounted at the interest rate implicit in the lease (or, if not readily determinable, the lessee's incremental borrowing rate — IBR); the ROU asset equals the lease liability plus initial direct costs, prepayments, and estimated dismantling/restoration costs (IFRS 16.24), less any incentives received. Key judgement areas: (a) discount rate — the IBR requires estimation of the rate the entity would pay to borrow funds for a similar term, security and economic environment, which is inherently judgemental; (b) lease term — includes periods covered by extension options if reasonably certain to exercise, and excludes periods covered by termination options if reasonably certain to exercise (IFRS 16.18–19); (c) variable lease payments — only those that depend on an index or rate are included in the liability; performance-based variable payments are expensed as incurred. Subsequent measurement: depreciation of the ROU asset (over the shorter of lease term and useful life unless ownership transfers — IFRS 16.32), interest unwinding on the lease liability, and remeasurement triggers (IFRS 16.39–43 — changes in lease payments due to index adjustment, reassessment of extension/termination options, or lease modifications). IT dependency: where lease calculations are performed by specialist software (e.g. LeaseAccelerator, CoStar), data integrity and calculation accuracy depend on the software's configuration and the data input.$$,
   false, 3,
   $$Complexity, Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R4', 'LEA',
   $$Changes in lease terms or payments are not reflected in the accounts$$,
   $$Accuracy [IS]; Valuation and allocation [BS]; Completeness [BS]$$,
   $$Lease modifications — renegotiated terms, rent reviews, concessions, early terminations, extension exercises — are not accounted for. Under IFRS 16: a modification that is not a separate lease requires remeasurement of the lease liability using a revised discount rate and an adjustment to the ROU asset (IFRS 16.44–46); a modification that is a separate lease (additional right-of-use at commensurate consideration) is accounted for as a new lease. Under FRS 102 s.20: revised rentals are spread over the remaining lease term on a straight-line basis for operating leases; finance lease modifications may require remeasurement of the asset and liability. Common OMT scenarios: rent reviews (upward-only or indexed), rent-free periods ending, break clause exercises, early lease terminations with dilapidation payments, extensions exercised on equipment or vehicle leases. Cross-reference: PRV.R4 (dilapidation obligation changes on modification).$$,
   false, 4,
   $$Change, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R5', 'LEA',
   $$Sale and leaseback transactions are not accounted for in accordance with the framework$$,
   $$Occurrence [IS]; Accuracy [IS]; Valuation and allocation [BS]$$,
   $$A sale and leaseback transaction involves the transfer of an asset by the entity (the seller-lessee) to another entity (the buyer-lessor) and the leaseback of the same asset. Under IFRS 16.98–103: if the transfer is a sale (satisfies IFRS 15 performance obligation criteria), the seller-lessee measures the ROU asset at the proportion of the previous carrying amount relating to the right retained, recognising only the gain on the right transferred; if not a sale, the transaction is a financing arrangement. Under FRS 102 s.20.33–s.20.35: the treatment depends on whether the leaseback is a finance lease (defer and amortise any excess gain) or operating lease (various scenarios for over/under fair value). Susceptibility factor: sale and leaseback can be structured to achieve off-balance-sheet treatment or to accelerate gains — scrutinise the commercial substance. Cross-reference: PPE area (disposal of the underlying asset), RPT.R3 (where the buyer-lessor is a related party).$$,
   false, 5,
   $$Complexity, Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R6', 'LEA',
   $$Lease disclosures do not comply with framework requirements$$,
   $$Completeness [P&D]; Classification and understandability [P&D]; Accuracy and valuation [P&D]$$,
   $$Disclosure requirements differ materially between frameworks. IFRS 16.47–60: ROU asset reconciliation by class (cost and depreciation), maturity analysis of lease liabilities (contractual undiscounted cash flows), expense breakdown (depreciation, interest, short-term exemption, low-value exemption, variable payments not in the liability), income from subleasing, total cash outflow for leases. FRS 102 s.20.13–16: for finance leases — net carrying amount by class, reconciliation of minimum payments to present value, contingent rents; for operating leases — total future minimum payments under non-cancellable leases split into <1 year, 1–5 years, >5 years for each category (land and buildings, other). Small entities (s.1A): reduced disclosures — verify the reduced set is applied correctly. Cross-reference: LON.R5 (borrowings disclosure — lease liabilities are included in IFRS maturity analyses).$$,
   false, 6,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('LEA.R7', 'LEA',
   $$Lease incentives are not recognised over the correct period$$,
   $$Accuracy [IS]; Valuation and allocation [BS]$$,
   $$Lease incentives (rent-free periods, tenant improvement contributions, cash inducements) are not spread over the lease term on an appropriate basis. Under FRS 102 s.20.15A: incentives are recognised as a reduction of the lease expense over the lease term on a straight-line basis unless another systematic basis is representative. Under IFRS 16: incentives received are deducted from the initial measurement of the ROU asset (IFRS 16.24(b)) and so are effectively spread through the depreciation charge. Common error in OMTs: rent-free periods taken as a holiday from expense recognition rather than spread over the full lease term.$$,
   false, 7,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.A1', 'LEA',
   'A',
   $$(a) IFRS 16 entities: compute expected depreciation charge on ROU assets from opening balances, additions and disposals, using the lease terms as the depreciation period; compute expected interest expense from weighted average lease liabilities and applicable rates; compare both to recorded charges. (b) FRS 102 entities: compute expected operating lease expense from the lease schedule (annual rentals, adjusted for straight-lining incentives); compute expected finance lease depreciation and interest from asset/liability schedules; compare to recorded charges. Investigate variances beyond CTT — may indicate unrecorded leases (LEA.R1), miscalculated charges (LEA.R3) or incorrectly spread incentives (LEA.R7). Corroborative only.$$,
   1,
   $$LEA.R2, LEA.R3, LEA.R7$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D1', 'LEA',
   'D',
   $$(a) Obtain management's complete lease schedule — all property, vehicle, equipment and other leases; (b) test completeness against: rent expense in the GL (trace all rental payments to a lease in the schedule), rates and utility accounts (may indicate premises not in the schedule), insurance records for leased assets, capital commitments disclosed in prior-year accounts, Companies House filings (registered office and other premises), and inquiry of management about informal arrangements; (c) for IFRS 16: verify that short-term (≤12 months) and low-value asset exemptions are correctly identified and that qualifying leases are expensed, not capitalised; (d) agree each lease in the schedule to the executed agreement — verify commencement date, term, payment amounts, escalation clauses, break options, renewal options and reinstatement obligations.$$,
   2,
   $$LEA.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D2', 'LEA',
   'D',
   $$**[FRS 102 only]** For each material lease: (a) evaluate the classification against FRS 102 s.20.5 indicators — transfer of ownership, bargain purchase option, major part of economic life, present value of minimum lease payments substantially equals fair value, specialised nature; (b) for borderline cases: document the judgement and the factors considered; (c) for finance leases: verify the initial recognition of asset and liability; agree the implicit interest rate calculation; verify the depreciation policy is consistent with owned assets of the same class (or over the lease term if shorter and no transfer of ownership); (d) for operating leases: verify rental expense is recognised on a straight-line basis over the lease term (FRS 102 s.20.15) and that the commitments note is complete.$$,
   3,
   $$LEA.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D3', 'LEA',
   'D',
   $$**[IFRS 16 only]** For each material new or modified lease: (a) recompute the lease liability — present value of lease payments using the discount rate (rate implicit in the lease if determinable; otherwise IBR); verify the lease payments included in the calculation (fixed, in-substance fixed, variable based on index/rate, expected residual value guarantees, purchase option if reasonably certain, termination penalties if lease term reflects exercise); (b) challenge the discount rate — where IBR is used, obtain management's basis and compare to the entity's borrowing rates for similar term and security; (c) challenge the lease term — where extension or termination options exist, evaluate management's assessment of "reasonably certain" against economic incentives, past practice, entity-specific factors and leasehold improvements; (d) recompute the ROU asset — lease liability + initial direct costs + prepayments + estimated dismantling/restoration (cross-reference PRV.R4) − incentives received; (e) verify subsequent measurement: depreciation to date, interest unwinding, any remeasurements; (f) where lease calculations are performed by specialist software: evaluate the data input for a sample of leases and verify the system's calculation against a manual recomputation.$$,
   4,
   $$LEA.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D4', 'LEA',
   'D',
   $$(a) Obtain a schedule of all lease modifications, renewals, terminations and rent reviews during the period; (b) for each material modification — IFRS 16: determine whether it is a separate lease (IFRS 16.44) or requires remeasurement (IFRS 16.45); if remeasurement, recompute the revised lease liability at a revised discount rate and verify the ROU asset adjustment; (c) FRS 102: for operating leases, verify revised rentals are spread over the remaining term on a straight-line basis; for finance leases, verify remeasurement of asset and liability; (d) for rent reviews linked to indices: verify the index is correctly applied and the revision is effective from the contractually specified date; (e) for early terminations: verify any termination payments are correctly accounted for — IFRS 16: derecognise the ROU asset and lease liability with any difference in profit or loss; FRS 102: recognise the settlement gain or loss. Cross-reference: PRV.R4 (dilapidation provisions may need updating on modification).$$,
   5,
   $$LEA.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D5', 'LEA',
   'D',
   $$(a) Identify all sale and leaseback transactions during the period; (b) IFRS 16: evaluate whether the transfer qualifies as a sale under IFRS 15 (control transfer criteria); if a sale — recompute the ROU asset (proportion of previous carrying amount relating to right retained) and the gain recognised (only on the right transferred, IFRS 16.100); if not a sale — verify the proceeds are accounted for as a financing (the asset remains on balance sheet, a financial liability is recognised); (c) FRS 102: determine whether the leaseback is a finance or operating lease; for operating leaseback — apply FRS 102 s.20.33–34 (at fair value: immediate gain; above fair value: defer excess; below fair value: immediate loss unless offset by below-market future payments); (d) evaluate commercial substance — is the arrangement designed to achieve a particular accounting outcome? Cross-reference: RPT.R3 where the counterparty is a related party.$$,
   6,
   $$LEA.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.D6', 'LEA',
   'D',
   $$Against the applicable framework disclosure checklist: (a) IFRS 16 entities: ROU asset reconciliation by class (cost, depreciation, carrying amount); maturity analysis of lease liabilities (contractual undiscounted cash flows); expense breakdown (depreciation, interest, short-term, low-value, variable not in liability); total cash outflow; (b) FRS 102 entities: finance lease — net carrying amount by class, minimum payments reconciliation, contingent rents; operating lease — future minimum payments under non-cancellable leases by time band and category; (c) for s.1A reporters: verify reduced disclosures are applied correctly; (d) verify consistency of disclosed amounts with the underlying lease schedule and GL.$$,
   7,
   $$LEA.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('LEA.P1', 'LEA',
   'P',
   $$**[IFRS 16 only]** (a) Verify the entity's accounting policy for short-term leases (≤12 months at commencement, no purchase option — IFRS 16.5) and low-value asset leases (IFRS 16.5(b) — typically below US$5,000 when new); (b) for a sample of leases classified as exempt: verify the lease term is ≤12 months (and that extension options, if present, do not extend the lease beyond 12 months) or the underlying asset is of low value; (c) verify that exempt lease payments are recognised as expense on a straight-line basis or another systematic basis; (d) verify that the exemption is disclosed separately in the notes.$$,
   8,
   $$LEA.R3, LEA.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- EQY — Equity & reserves
-- Risks: 5  |  Procedures: 7
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EQY.R1', 'EQY',
   $$Share capital and related reserves do not reflect all transactions during the period$$,
   $$Completeness [BS]; Accuracy [BS]$$,
   $$Share issues, buybacks, redemptions, conversions, subdivisions or consolidations during the period are not reflected in the financial statements or are recorded at incorrect amounts. Includes: share premium not calculated correctly (proceeds less nominal value less issue costs); new classes of share created without updating the accounting records or disclosures; Companies House filings (SH01 Statement of Capital on allotment, SH02 on consolidation/subdivision) inconsistent with the accounts. For OMTs, share capital movements are infrequent — the risk is Change-driven (when a movement does occur, it may not be routine and the accounting team may not have established procedures). Cross-reference: EQY.D1 for the reconciliation procedure.$$,
   false, 1,
   $$Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EQY.R2', 'EQY',
   $$Dividends are paid or proposed from non-distributable reserves$$,
   $$Accuracy and valuation [P&D]; Classification and understandability [P&D]$$,
   $$Dividends (interim or final) are paid from reserves that are not distributable under CA 2006 s.830 — a company may only make a distribution out of profits available for the purpose, being accumulated realised profits less accumulated realised losses. Non-distributable reserves include: share premium (s.610), capital redemption reserve (s.733), revaluation reserve (to the extent unrealised), and any reserve the articles of association restrict. For interim dividends: the company must have relevant accounts (most recent annual accounts or interim accounts if necessary — s.836) showing sufficient distributable reserves at the time of payment. For final dividends: the reserves test is at the date of payment, not declaration. Unlawful distributions expose directors to personal liability (s.847) and may constitute a breach requiring the company to recover the distribution from the shareholder (s.847(2)). The distributable reserves calculation requires careful treatment of: prior-year adjustments (which affect accumulated realised profits), goodwill amortisation (a realised loss under Tech 02/17), impairment charges, unrealised gains on revaluation, and fair value movements on investment property.$$,
   false, 2,
   $$Susceptibility, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EQY.R3', 'EQY',
   $$Reserves are not correctly classified or movement disclosures are incomplete$$,
   $$Classification and understandability [P&D]; Completeness [P&D]$$,
   $$Reserves are misclassified between distributable and non-distributable, or movements during the period are not fully disclosed. The statement of changes in equity (IAS 1.106 / FRS 102 s.6) or statement of income and retained earnings (FRS 102 s.6.3–6.5 for qualifying entities) must present a reconciliation for each component of equity. Specific risks: revaluation surplus movements not matching PPE revaluation; share premium applied where statutory conditions for reduction are not met (s.610 — section 641 court-confirmed or s.641 solvency statement reduction); merger relief (s.612) or group reconstruction relief (s.611A) incorrectly applied — these are relevant only in group or business combination contexts and are uncommon in standalone OMTs. For OCI items: foreign currency translation reserve (FRS 102 s.30 / IAS 21), cash flow hedge reserve (IFRS 9), revaluation surplus — each requires separate tracking and disclosure.$$,
   false, 3,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EQY.R4', 'EQY',
   $$Own shares held are not correctly accounted for or disclosed$$,
   $$Existence [BS]; Valuation and allocation [BS]; Classification and understandability [P&D]$$,
   $$Where the company holds its own shares (treasury shares under CA 2006 s.724–732 or shares held by an EBT/ESOP trust): own shares must be deducted from equity, not presented as an asset (IAS 32.33 / FRS 102 s.22.16); no gain or loss is recognised on purchase, sale, issue or cancellation. Redemption or cancellation requirements under CA 2006 must be met, including: payment only from distributable profits or proceeds of a fresh issue (s.687); creation of a capital redemption reserve where shares are redeemed from distributable profits (s.733). The distributable reserves impact must be assessed (see EQY.R2). This risk is conditional — relevant only where the entity has purchased, redeemed or holds own shares. For many OMTs this risk will not be in scope.$$,
   false, 4,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EQY.R5', 'EQY',
   $$Share-based payment transactions are not recognised or measured correctly$$,
   $$Completeness [BS]; Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Where the entity has share option schemes, share appreciation rights, or other equity-settled or cash-settled share-based payments, the charge is not recognised or is incorrectly measured. IFRS 2 / FRS 102 s.26 require: equity-settled — fair value at grant date, spread over the vesting period; cash-settled — fair value at each reporting date, spread over the vesting period. Fair value measurement may require an option pricing model (Black-Scholes, binomial) where market-priced instruments are not available. For OMTs: EMI (Enterprise Management Incentive) schemes are common — these still require IFRS 2 / FRS 102 s.26 recognition. The tax deduction timing differs from the accounting charge (deferred tax arises). This risk is conditional — relevant only where share-based payment arrangements exist. Cross-reference: EST area for the estimation aspects; TAX.R2 for the deferred tax on share-based payments.$$,
   false, 5,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.A1', 'EQY',
   'A',
   $$Prepare or obtain the opening-to-closing reconciliation of each component of equity: share capital, share premium, retained earnings, revaluation reserve, other reserves, own shares. Verify that each movement category (profit/loss for the period, dividends, share issues/buybacks, revaluations, OCI items) is separately identified and that the total reconciles from opening to closing balances per the balance sheet. This is the standard statement of changes in equity — if the entity presents one, agree it to the GL; if not, prepare it as an analytical working paper. Investigate any "balancing" or unidentified movements.$$,
   1,
   $$EQY.R1, EQY.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D1', 'EQY',
   'D',
   $$(a) Agree opening share capital and share premium to prior-year signed accounts; (b) for each share transaction during the period: agree to board minutes, shareholder resolutions and Companies House filings (SH01 Statement of Capital on allotment; annual confirmation statement for consistency); verify the number of shares, nominal value, premium calculation (proceeds less nominal less directly attributable issue costs), and correct classification of proceeds between share capital and share premium; (c) for share buybacks or redemptions: verify compliance with CA 2006 requirements (payment source, capital redemption reserve, cancellation or treasury treatment); (d) verify the register of members is consistent with the financial statements; (e) verify disclosure: allotted, called-up and paid-up share capital; number and nominal value of each class; rights attaching to each class (voting, dividend, capital).$$,
   2,
   $$EQY.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D2', 'EQY',
   'D',
   $$(a) Compute distributable reserves under CA 2006 s.830: accumulated realised profits less accumulated realised losses — identify the starting point (usually retained earnings per the accounts, but adjustments may be needed for items in other reserves); (b) specific adjustments: deduct goodwill amortisation (realised loss per Tech 02/17), deduct unrealised revaluation gains, add back unrealised revaluation losses only to the extent previously recognised as gains; consider whether prior-year adjustments affect the accumulated position; (c) for each dividend declared or paid during the period: verify to board minutes (declaration, amount per share); verify that distributable reserves were sufficient at the date of payment (not date of declaration); for interim dividends: verify that relevant accounts existed at the time and showed sufficient reserves (CA 2006 s.836); (d) for proposed dividends after the reporting date: verify they are disclosed, not accrued (IAS 10.12–13 / FRS 102 s.32.8); (e) if distributable reserves are marginal or negative: assess the going concern and legal implications.$$,
   3,
   $$EQY.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D3', 'EQY',
   'D',
   $$For each reserve with movements during the period: (a) revaluation reserve — agree movements to PPE.D5 revaluation testing; verify the split between realised (depreciation on the revalued increment, disposals) and unrealised; deferred tax on the revaluation surplus verified with TAX.D2; (b) share premium — agree to share issue proceeds per EQY.D1; (c) capital redemption reserve — agree to share buyback/redemption per EQY.D1; (d) other reserves (merger relief, group reconstruction relief, hedging reserve, translation reserve): trace to the underlying transaction and verify the applicable relief section or standard; (e) own shares — trace to purchase/sale evidence per EQY.D4; (f) verify that each movement is disclosed in the statement of changes in equity or statement of income and retained earnings as applicable.$$,
   4,
   $$EQY.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D4', 'EQY',
   'D',
   $$Where the entity holds own shares: (a) verify the shares are deducted from equity, not presented as an asset (IAS 32.33 / FRS 102 s.22.16); (b) agree the number and cost to supporting evidence (purchase agreements, bank statements, EBT/ESOP trust accounts); (c) verify no gain or loss was recognised on the purchase, sale, issue or cancellation of own shares; (d) where shares were redeemed or purchased for cancellation: verify the capital redemption reserve was created (CA 2006 s.733) unless the purchase was from the proceeds of a fresh issue; (e) verify disclosure: number and nominal value of own shares held, including shares held by subsidiaries or trusts. This procedure is conditional — only performed where own shares are held.$$,
   5,
   $$EQY.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D5', 'EQY',
   'D',
   $$Where share-based payment arrangements exist: (a) obtain details of all schemes (EMI, unapproved options, SARs, restricted stock) — agree terms (grant date, vesting period, exercise price, vesting conditions) to scheme documents and board minutes; (b) equity-settled: verify fair value was measured at grant date using an appropriate model (Black-Scholes, binomial) or observable market price; test key inputs (expected volatility, risk-free rate, expected life, dividend yield); verify the charge is spread over the vesting period on a systematic basis; test the estimate of forfeitures (true-up at each reporting date for non-market vesting conditions); (c) cash-settled: verify fair value is remeasured at each reporting date with changes in profit or loss; (d) verify the deferred tax asset calculation (difference between cumulative charge and cumulative tax deduction — cross-reference TAX.D2); (e) verify disclosures: description of schemes, reconciliation of share options outstanding, measurement assumptions, expense recognised. Cross-reference: EST procedures for the estimation aspects.$$,
   6,
   $$EQY.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EQY.D6', 'EQY',
   'D',
   $$Against the applicable framework disclosure checklist: (a) share capital: allotted, called-up and paid-up for each class; rights attaching to each class (voting, dividend, capital distribution); reconciliation of number and nominal value of shares at the beginning and end of the period; (b) reserves: description of each reserve and its purpose; (c) dividends: amount per share, interim vs final, date of payment; dividends proposed after the reporting date; (d) own shares: as per EQY.D4 disclosures; (e) share-based payment: as per EQY.D5 disclosures; (f) distributable reserves: not a mandatory disclosure, but assess whether a note is advisable where reserves are marginal. For s.1A reporters: verify the reduced disclosure set is correct and complete.$$,
   7,
   $$EQY.R1, EQY.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- REV — Revenue
-- Risks: 7  |  Procedures: 10
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R1', 'REV',
   $$Revenue has not occurred — fictitious or prematurely recognised$$,
   $$Occurrence [IS]$$,
   $$Presumed fraud risk per ISA 240 (Revised) — revenue transactions recorded without corresponding performance obligations being satisfied, or fictitious sales created to inflate reported revenue. The revised standard removes the prior allowance to accept records as genuine unless reason to doubt, and strengthens the rebuttal threshold: rebuttal requires entity-specific analysis demonstrating no reasonable possibility of material misstatement due to fraud in revenue recognition, with documentation of the basis for the conclusion. Where the presumption is not rebutted, the fraud response framework requires specifically responsive procedures with an element of unpredictability. Document placement by revenue stream or rebuttal rationale. IFRS 15: revenue recognised before control transfers or before performance obligations are satisfied. FRS 102 s.23: revenue recognised before significant risks and rewards transfer.$$,
   true, 1,
   $$Susceptibility$$,
   'Higher',
   true)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R2', 'REV',
   $$Revenue transactions have not all been recorded$$,
   $$Completeness [IS]$$,
   $$Revenue understated through unrecorded cash sales, omitted side arrangements, or deliberate suppression to reduce tax liabilities. Elevated for cash-intensive businesses (retail, hospitality, trades) where the OMT has significant cash receipts that bypass electronic recording. The understatement direction is often the actual SME misstatement direction — contrasting with REV.R1's overstatement focus. IT dependency: where POS or till systems generate revenue records, completeness depends on the integrity of the till-to-ledger interface and Z-read reconciliation.$$,
   false, 2,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R3', 'REV',
   $$Revenue is recorded in the incorrect period$$,
   $$Cut-off [IS]$$,
   $$Sales near the period end recorded in the wrong period — accelerated to inflate current-period revenue or deferred to smooth earnings. Heightened where despatch and invoicing decouple (goods shipped before invoice raised, or invoice raised before goods shipped). For service entities: time-based recognition where services straddle the period end. IFRS 15: control transfer date determines cut-off. FRS 102 s.23: risks and rewards transfer date. Cross-reference: REC.R3 (receivables cut-off is the balance sheet mirror).$$,
   false, 3,
   $$Susceptibility, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R4', 'REV',
   $$Revenue is not accurately measured — discounts, rebates and variable consideration$$,
   $$Accuracy [IS]$$,
   $$Post-year-end credit notes, pricing overrides, volume discounts and rebates netting incorrectly against revenue. IFRS 15 variable consideration: the transaction price must include variable consideration estimated using the expected value or most likely amount method, constrained so that a significant reversal is not highly probable (IFRS 15.56-58). FRS 102 s.23: revenue measured at the fair value of consideration received or receivable, taking into account trade discounts and volume rebates. Includes: retrospective rebates not accrued; early settlement discounts not deducted; loyalty programmes and rights of return not provided for. Where the entity applies IFRS 15, also consider: principal vs agent determination affecting gross vs net presentation; bill-and-hold arrangements where revenue recognition timing depends on specific criteria (IFRS 15.B79-B82).$$,
   false, 4,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R5', 'REV',
   $$Revenue from long-term contracts is not valued at appropriate amounts$$,
   $$Occurrence [IS]; Accuracy [IS]; Valuation and allocation [BS]$$,
   $$Stage-of-completion estimates on long-term contracts (construction, consulting, software development) involve subjectivity in costs to complete, percentage completion calculations, and profit recognition timing. Bias risk: management incentive to accelerate revenue recognition to meet targets or covenants. IFRS 15: revenue recognised over time where criteria in para 35 are met, measured by input or output methods. FRS 102 s.23.17-20: percentage of completion method applied where the outcome can be estimated reliably. Valuation assertion applies to the work-in-progress balance on the balance sheet (contract assets). Cross-reference: EST procedures apply where estimation judgement is material. Usually significant where WIP is material — engagement team to assess.$$,
   false, 5,
   $$Subjectivity, Uncertainty, Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R6', 'REV',
   $$Revenue is not classified or presented correctly$$,
   $$Classification [IS]; Classification and understandability [P&D]$$,
   $$Revenue streams misclassified — operating vs non-operating income; disaggregation categories under IFRS 15.114-115 incomplete or misleading; FRS 102 turnover definition not consistently applied. Includes: government grants netted against revenue instead of separately presented; rental income classified as turnover for non-property entities; intercompany revenue not eliminated in consolidated accounts (cross-reference RPT). Disclosure: IFRS 15 requires disaggregation by nature, timing, amount and uncertainty of revenue; FRS 102 requires turnover analysis by class of business and geographical market where materially different activities exist.$$,
   false, 6,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('REV.R7', 'REV',
   $$Revenue recognition accounting policy is not appropriate for the entity's transactions$$,
   $$Accuracy [IS]; Classification and understandability [P&D]$$,
   $$The entity's revenue recognition policy does not reflect the nature of its performance obligations. Elevated where the entity has adopted IFRS 15 and the five-step model requires judgement on: identifying performance obligations in bundled arrangements; allocating the transaction price to multiple performance obligations using standalone selling prices; determining whether performance obligations are satisfied at a point in time or over time. Also elevated where the entity has changed its revenue model (new products, subscription models, licensing arrangements) creating first-year application judgements. FRS 102 s.23: the general principle is simpler but judgement remains for multi-element arrangements. Cross-reference: EST.R7 for estimation method changes.$$,
   false, 7,
   $$Complexity, Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.A1', 'REV',
   'A',
   $$Disaggregated monthly revenue analysis by stream, customer or product line versus prior year and expectation; investigate variances beyond PM-referenced threshold. For seasonal businesses, compare monthly pattern to prior year. For new revenue streams, evaluate against business case or budget. Corroborative for significant risks — not sufficient as the sole procedure for REV.R1 (ISA 330.21).$$,
   1,
   $$REV.R1, REV.R2, REV.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.A2', 'REV',
   'A',
   $$Gross margin analysis by product line, segment or contract versus history and industry benchmarks; investigate unexpected margin shifts. Where margins have improved without corresponding cost reductions or price increases, corroborate explanations with supporting evidence. Margin compression near year end without explanation may indicate cut-off manipulation or unrecorded credit notes. Corroborative only — not sufficient as the sole procedure for significant risks.$$,
   2,
   $$REV.R1, REV.R4, REV.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D1', 'REV',
   'D',
   $$Select a sample of revenue transactions (stratified by size, timing and risk characteristics) and trace to: (a) customer order or contract; (b) despatch evidence (GDN, proof of delivery, service completion certificate); (c) sales invoice; (d) cash receipt or receivable confirmation. Under the ISA 240 (Revised) fraud response framework, ensure: selection includes an element of unpredictability (vary sample timing, sources, locations); extend testing to transactions outside the normal course or with unusual terms; for journal entries posting to revenue, corroborate rationale beyond the preparer. This is the primary substantive response to the significant fraud risk REV.R1.$$,
   3,
   $$REV.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D2', 'REV',
   'D',
   $$Test in the completeness direction — trace from source documents to the sales ledger: (a) despatch records (GDNs, delivery logs) to corresponding invoices and ledger entries; (b) till Z-reads or POS summaries to daily cash/card postings; (c) job completion files or timesheets (service entities) to invoiced revenue. For cash-intensive OMTs, compare physical cash takings to recorded receipts where data is available. Scan for revenue recorded in the subsequent period that relates to pre-year-end despatches.$$,
   4,
   $$REV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D3', 'REV',
   'D',
   $$Test despatches either side of year end (typically last 5 and first 5 working days): agree GDN/service evidence date to invoice date and ledger posting date. Test last-numbered documents (invoices, GDNs, delivery notes) to verify sequence and period allocation. For service revenue: test time records straddling the period end to verify apportionment. Cross-reference: PAY.D3 and INV cut-off procedures for the purchases/inventory mirror.$$,
   5,
   $$REV.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D4', 'REV',
   'D',
   $$Inspect post-year-end credit notes for reversal of pre-year-end sales — assess whether provision was required at year end. Extend to: (a) volume rebates — agree to contracts and test accrual calculation against actual volumes; (b) early settlement discounts — test accrual against historical settlement patterns; (c) IFRS 15 variable consideration — test management's constraint assessment (expected value or most likely amount) against post-year-end actuals and historical variability. For entities with return rights, test returns provision against historical return rates and post-year-end actual returns.$$,
   6,
   $$REV.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D5', 'REV',
   'D',
   $$For entities with material long-term contracts: (a) recompute stage of completion from surveys, cost records or output measures; (b) test costs to complete against project budgets and post-year-end actuals; (c) challenge key assumptions — forecast completion dates, expected profit margins, claims and variations; (d) assess for management bias per ISA 540 (Revised) — retrospective comparison of prior estimates to actuals (cross-reference EST.D1); (e) for IFRS 15: verify the over-time recognition criteria in para 35 are met; for FRS 102: verify reliable estimation criteria in s.23.17. Conditional: select only where the entity has material long-term contracts with WIP at the reporting date.$$,
   7,
   $$REV.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D6', 'REV',
   'D',
   $$Evaluate the entity's revenue recognition policy against the applicable framework: (a) IFRS 15 — the five-step model (identify contract, identify performance obligations, determine transaction price, allocate to obligations, recognise on satisfaction); (b) FRS 102 s.23 — risks and rewards transfer for goods, stage of completion for services. For multi-element arrangements: test allocation of transaction price to separate performance obligations. For principal vs agent: evaluate whether the entity controls the good or service before transfer to the customer (IFRS 15.B34-B38). Verify disclosure of accounting policy is adequate and consistent with actual practice.$$,
   8,
   $$REV.R6, REV.R7$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.D7', 'REV',
   'D',
   $$Test disclosure requirements against the applicable framework checklist: IFRS 15.113-129 (disaggregation, contract balances, performance obligations, significant judgements, practical expedients); FRS 102 s.23.30 (accounting policy, turnover analysis by activity and geography where materially different). Verify contract assets and liabilities (IFRS 15) or accrued/deferred income are separately presented and described. Cross-reference: RPT.D4 for related party revenue disclosures.$$,
   9,
   $$REV.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('REV.P1', 'REV',
   'P',
   $$For small revenue populations: test all revenue transactions above CTT in full rather than sampling. This may be the most efficient approach for OMTs with a limited number of customers or contracts. The 100% test covers both occurrence (overstatement direction from invoice to evidence) and completeness (understatement direction from evidence to invoice) if performed in both directions. Even with 100% testing, the fraud response framework for REV.R1 requires the auditor to maintain professional scepticism and consider whether the transactions have genuine commercial substance.$$,
   10,
   $$REV.R1, REV.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- PUR — Purchases & cost of sales
-- Risks: 5  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PUR.R1', 'PUR',
   $$Purchase transactions have not occurred or are not valid business expenditure$$,
   $$Occurrence [IS]; Accuracy [IS]$$,
   $$Fictitious or personal expenditure recorded as business purchases; duplicate invoices processed; incorrect pricing or quantities versus purchase orders and delivery notes. Elevated in OMTs where the director controls purchasing end to end with no independent review. Includes: purchases from related parties at non-arm's-length prices (cross-reference RPT.R2, EXP.R4); expenses that should be capitalised treated as period costs (cross-reference PPE.R2). IT dependency: where purchase ledger automation processes invoices via scan-and-post or EDI, duplicate detection controls and three-way matching depend on IT processing integrity.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PUR.R2', 'PUR',
   $$Costs are not correctly classified between cost of sales and operating expenses$$,
   $$Classification [IS]$$,
   $$Costs misallocated between COGS and overheads affecting gross margin presentation; overhead absorption errors in manufacturing or contracting entities (incorrect absorption rates, inconsistent allocation bases, under/over-absorption not adjusted). Reclassification to capitalised costs (cross-reference PPE.R2 for revenue vs capital distinction). For entities presenting a cost of sales format P&L: incorrect allocation between direct and indirect costs. Framework: IAS 2 requires cost of inventories to include all costs of purchase, conversion and other costs to bring inventories to their present location and condition. FRS 102 s.13 similarly.$$,
   false, 2,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PUR.R3', 'PUR',
   $$Purchases are recorded in the incorrect period$$,
   $$Cut-off [IS]$$,
   $$Goods received before year end but invoices not recorded until after (understating costs and payables); conversely, pre-payments or advance orders treated as current-period costs when goods/services not yet received. Mirror test to PAY cut-off (PAY.D3) — PUR focuses on the income statement impact while PAY focuses on the balance sheet liability. Cross-reference: INV cut-off (INV.R4) for inventory receipts at year end.$$,
   false, 3,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PUR.R4', 'PUR',
   $$Purchases include fraudulent transactions — inflated invoices, shell suppliers or undisclosed kickbacks$$,
   $$Occurrence [IS]; Accuracy [IS]$$,
   $$Inflated invoices from complicit or fictitious suppliers; shell companies created to divert funds; undisclosed relationships between purchasing staff (or directors in OMTs) and suppliers resulting in kickback arrangements. Elevated where procurement is concentrated in one person with no independent review — common in OMTs. Under ISA 240 (Revised), where specific fraud risks are identified relating to purchases, the fraud response framework requires specifically responsive procedures. Includes: payments to dormant or newly registered suppliers; suppliers sharing addresses, bank details or directors with the entity or its management.$$,
   true, 4,
   $$Susceptibility$$,
   'Higher',
   true)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PUR.R5', 'PUR',
   $$Purchase returns, allowances and supplier credits are not completely recorded$$,
   $$Completeness [IS]; Accuracy [IS]$$,
   $$Goods returned to suppliers but credit notes not received or not recorded; supplier rebates or volume discounts earned but not accrued. Overstates cost of sales and understates receivables/reduces payables. For entities with significant supplier rebate arrangements: the accrued rebate calculation may involve estimation (cross-reference EST procedures). Cross-reference: PAY.R2 for the balance sheet impact of unreconciled supplier balances.$$,
   false, 5,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.A1', 'PUR',
   'A',
   $$Gross margin analysis by product line or segment versus prior year and budget; investigate significant margin shifts. Purchase days trend analysis against supplier terms. Monthly purchases trend for seasonality and unusual spikes near year end. Corroborative — not sufficient alone for significant risks.$$,
   1,
   $$PUR.R1, PUR.R2, PUR.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D1', 'PUR',
   'D',
   $$Select a sample of purchases above CTT and trace to: (a) supplier invoice; (b) purchase order or authorisation; (c) goods received note (GRN) or delivery evidence; (d) payment. Verify: business purpose, correct period (GRN date vs invoice date vs ledger posting date), correct GL coding, appropriate authorisation levels. For items near the period end, confirm cut-off is correct by reference to delivery date.$$,
   2,
   $$PUR.R1, PUR.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D2', 'PUR',
   'D',
   $$Reconcile cost of sales: opening inventory + purchases − closing inventory = COGS as reported. Agree each component to the GL and supporting schedules. Investigate reconciling differences. For manufacturing entities: test the overhead absorption rate calculation against underlying data (labour hours, machine hours, production volumes); assess consistency with prior year methodology; evaluate treatment of under/over-absorbed overhead. Cross-reference: INV.D3 for inventory reconciliation.$$,
   3,
   $$PUR.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D3', 'PUR',
   'D',
   $$For manufacturing or contracting entities: (a) test overhead absorption rate to underlying activity data; (b) verify allocation bases are consistent with prior year — where changed, assess justification; (c) test a sample of direct costs to job cards or production records; (d) evaluate treatment of idle capacity and abnormal wastage (IAS 2.16 — excluded from cost; FRS 102 s.13.8 similarly). Conditional: select only for entities with significant manufacturing, conversion or contract activity.$$,
   4,
   $$PUR.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D4', 'PUR',
   'D',
   $$Scan the supplier master file for indicators of fraud: (a) dormant suppliers reactivated near year end; (b) newly added suppliers with significant transaction volumes; (c) suppliers sharing addresses, bank details or directors with the entity, its employees or directors. For a sample of new or unusual suppliers, verify legitimacy through independent sources (Companies House, website, independent contact). Test a sample of payments to these suppliers to invoices and delivery evidence. Under ISA 240 (Revised) fraud response framework, include an element of unpredictability in supplier selection.$$,
   5,
   $$PUR.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D5', 'PUR',
   'D',
   $$Test completeness of purchase returns and supplier credits: (a) review post-year-end credit notes from suppliers for items relating to pre-year-end purchases; (b) for entities with volume rebate arrangements, test the accrued rebate against contractual terms and actual purchase volumes; (c) scan goods returned records (where maintained) against supplier credit notes received. Cross-reference: PAY.D1 supplier statement reconciliation for unmatched credits.$$,
   6,
   $$PUR.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.D6', 'PUR',
   'D',
   $$Test GRNs and delivery notes either side of year end against ledger entries and accruals: (a) last GRNs before year end — verify corresponding invoices recorded or accrued; (b) first GRNs after year end — verify not recorded as pre-year-end costs; (c) last-numbered purchase orders and GRNs for sequence completeness. Mirror to PAY.D3 (payables cut-off) — coordinate to avoid duplication and ensure no gaps. Cross-reference: INV cut-off for the inventory impact.$$,
   7,
   $$PUR.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PUR.P1', 'PUR',
   'P',
   $$For small purchase populations: test all purchase transactions above CTT in full rather than sampling. The 100% test covers occurrence, accuracy and period allocation. Even with full testing, maintain alertness to supplier fraud indicators (PUR.R4) — review for unusual suppliers, round-sum payments and transactions outside normal patterns.$$,
   8,
   $$PUR.R1, PUR.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- EXP — Other expenses & overheads
-- Risks: 5  |  Procedures: 7
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EXP.R1', 'EXP',
   $$Expenses recorded have not occurred or are not valid business expenditure$$,
   $$Occurrence [IS]$$,
   $$Personal or non-business expenditure charged to the entity; duplicate claims; cash payments without adequate support. Elevated in OMTs with limited segregation of duties where the director controls expenditure and authorisation with no independent review. Includes: credit card expenses without supporting receipts; petty cash disbursements without vouchers; inflated mileage or subsistence claims. The overstatement direction reduces taxable profit — a common OMT incentive. For entities with expense reimbursement systems, IT dependency: automated expense submission and approval workflows may lack segregation where the approver is also the submitter.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EXP.R2', 'EXP',
   $$Operating expenses and accruals are not completely recorded$$,
   $$Completeness [IS]$$,
   $$Recurring costs not accrued at year end — utilities, professional fees, rent, insurance; understatement of expenses to inflate profits. This risk owns the operating expense accruals completeness (PAY.R3 owns the payables/trade creditor accruals as a balance sheet liability). The distinction: EXP.R2 focuses on P&L completeness (are all costs of the period reflected?); PAY.R3 focuses on balance sheet completeness (are all liabilities recorded?). Practically, the same unrecorded invoice hits both — the testing (EXP.D2 and PAY.D4) is coordinated to avoid duplication.$$,
   false, 2,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EXP.R3', 'EXP',
   $$Expenses are not correctly classified or presented$$,
   $$Classification [IS]; Classification and understandability [P&D]$$,
   $$Revenue expenditure capitalised (cross-reference PPE.R2) or capital items expensed; misclassification between operating and exceptional/non-recurring items affecting presentation. Includes: restructuring costs not separately identified (IAS 37 / FRS 102 s.21); prior-year adjustments not correctly presented; operating lease costs reclassified under IFRS 16 (cross-reference LEA). For entities reporting under FRS 102: exceptional items disclosure under s.5.9A. For IFRS: separately disclosed material items under IAS 1.97.$$,
   false, 3,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EXP.R4', 'EXP',
   $$Management charges and related party expense transactions are not at appropriate amounts or are not properly disclosed$$,
   $$Accuracy [IS]; Classification and understandability [P&D]$$,
   $$Management charges, rent, service fees or other expenses from related parties at non-market rates — either overstated (transferring value out of the entity) or understated (subsidising the entity at the related party's expense, inflating reported profits). Disclosure sensitivity under IAS 24 / FRS 102 s.33 (related party transactions) and Schedule 1A of The Small Companies and Groups (Accounts and Directors' Report) Regulations 2008 (requires disclosure of transactions not at market value). Cross-reference: RPT.R2 (related party disclosure completeness) and RPT.D3 (arm's-length testing).$$,
   false, 4,
   $$Susceptibility, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EXP.R5', 'EXP',
   $$Unusual, one-off or non-recurring expenses are not identified for separate disclosure$$,
   $$Classification and understandability [P&D]; Completeness [P&D]$$,
   $$Items requiring separate disclosure or that distort comparability not identified — legal settlements, restructuring costs, one-off impairments, prior-year adjustments. The entity may have incentive to either bury unusual items in operating expenses (overstating recurring profitability) or to strip out recurring costs as "exceptional" (flattering adjusted earnings). Presentation assertion under both frameworks: FRS 102 s.5.9A (exceptional items); IAS 1.97 (material items).$$,
   false, 5,
   $$Subjectivity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.A1', 'EXP',
   'A',
   $$Line-by-line comparison of operating expenses to prior year and budget; investigate variances above CTT or PM. Proof-in-total where predictable (rent = monthly rate × 12; insurance = policy premium; depreciation = per PPE.A1). For non-predictable expenses, evaluate reasonableness against business activity. Corroborative only for the direction of risk — does not replace detailed testing.$$,
   1,
   $$EXP.R1, EXP.R2, EXP.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.D1', 'EXP',
   'D',
   $$Select a sample of expense items above CTT and trace to: (a) supplier invoice or receipt; (b) authorisation (approved by someone other than the submitter where possible); (c) GL coding — verify correct account and period; (d) business purpose — assess whether the expense is a genuine business cost. For director expenses in OMTs: apply heightened scepticism where the director approves their own expenses. For credit card expenses: agree to card statement and test supporting receipts.$$,
   2,
   $$EXP.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.D2', 'EXP',
   'D',
   $$Test recurring expense accruals at year end: (a) utilities — agree to post-year-end invoices or meter readings; (b) professional fees — agree to engagement letters and invoices received post-year-end; (c) rent — verify any pre-paid or accrued element; (d) insurance — verify prepayment/accrual calculation against policy dates and premiums; (e) other recurring items (subscriptions, maintenance contracts) — agree to contracts and payment schedules. Compare to PAY.D4 (accruals testing on the payables side) to coordinate and avoid duplication. The P&L completeness assertion is tested here; the balance sheet liability assertion is tested through PAY.$$,
   3,
   $$EXP.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.D3', 'EXP',
   'D',
   $$Scan the expense ledger for unusual or one-off items: (a) items above an individually material threshold; (b) expenses in accounts not used in the prior year; (c) prior-year adjustments; (d) items described as legal, restructuring, settlement, or one-off. Evaluate whether separate disclosure is required (FRS 102 s.5.9A exceptional items; IAS 1.97 material items). Assess whether items classified as exceptional are genuinely non-recurring. Assess whether recurring expenses have been misclassified as exceptional.$$,
   4,
   $$EXP.R3, EXP.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.D4', 'EXP',
   'D',
   $$For expenses with related parties: (a) agree management charges, rent and service fees to written agreements; (b) challenge commercial justification — is there an arm's-length basis? Compare to market rates or independent benchmarks where available; (c) verify disclosure in the financial statements against IAS 24 / FRS 102 s.33 requirements and Schedule 1A (non-market-value transactions); (d) where charges have changed significantly from the prior year, investigate the reason. Cross-reference: RPT.D3 (arm's-length testing) — coordinate to avoid duplication.$$,
   5,
   $$EXP.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.D5', 'EXP',
   'D',
   $$Scan expense accounts for items that may be capital in nature (e.g., items above the entity's capitalisation threshold, descriptions referencing assets, improvements or installations). For identified items: test whether the expenditure should be capitalised under IAS 16 / FRS 102 s.17 (tangible assets) or IAS 38 / FRS 102 s.18 (intangibles). Conversely, review additions to PPE for items that may be revenue in nature (repairs and maintenance). Cross-reference: PPE.D1 (capital nature assessment).$$,
   6,
   $$EXP.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EXP.P1', 'EXP',
   'P',
   $$For highly predictable expenses where the analytical expectation provides sufficient precision (ISA 520): (a) rent — monthly contractual rate × 12 months; (b) insurance — annual policy premium; (c) lease payments — per lease agreements (cross-reference LEA); (d) salaries — per PRL.A1 proof-in-total. Where the proof-in-total agrees within tolerable precision, this may be the primary substantive procedure for these line items. Investigate variances exceeding threshold. Pragmatic alternative to detailed vouching for predictable, low-risk expense categories.$$,
   7,
   $$EXP.R1, EXP.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- PRL — Payroll & employee costs
-- Risks: 5  |  Procedures: 7
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRL.R1', 'PRL',
   $$Payroll costs include payments to employees who do not exist or have left$$,
   $$Occurrence [IS]$$,
   $$Ghost employees or post-leaving payments where one person runs payroll end to end without independent review. Classic fraud scheme in OMTs with limited segregation of duties. Includes: fictitious employees added to the payroll; former employees not removed after leaving; overtime or bonus payments for work not performed. Where payroll fraud risk is specifically identified by the engagement team, this risk should be elevated to significant = true and fraud = true, with specifically responsive procedures under ISA 240 (Revised). IT dependency: where payroll is processed through cloud software (e.g. Sage Payroll, BrightPay, Xero Payroll), the access controls over the starters/leavers module and pay rate changes are relevant.$$,
   false, 1,
   $$Susceptibility$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRL.R2', 'PRL',
   $$Payroll-related accruals and employee benefits are not valued at appropriate amounts$$,
   $$Accuracy [IS]; Valuation and allocation [BS]; Completeness [IS]$$,
   $$Holiday pay, bonus, employer taxes (PAYE/NIC) and pension contributions mis-accrued at year end. Includes: holiday pay accrual calculated on incorrect entitlement, daily rate or carryover assumptions (cross-reference EST.P1 for simple recomputation); bonus accruals without supporting board approval or performance evidence; employer NIC on accrued bonuses not provided; auto-enrolment pension contributions not correctly accrued or disclosed. Framework: IAS 19 short-term employee benefits (s.19.11-15) recognised when employee renders service; FRS 102 s.28.3 similarly. For entities with defined benefit pension schemes (rare in OMTs): cross-reference EST procedures for the actuarial estimate.$$,
   false, 2,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRL.R3', 'PRL',
   $$Directors' remuneration and related disclosures are not accurate or complete$$,
   $$Accuracy [IS]; Completeness [P&D]; Classification and understandability [P&D]$$,
   $$Remuneration, benefits-in-kind, pension contributions and compensation for loss of office — disclosure sensitivity and related party linkage. CA 2006 s.412-413: disclosure of directors' advances, credit and guarantees. The Small Companies regime (SI 2008/409 Sch. 3) still requires disclosure of aggregate remuneration, pensions and compensation. For OMTs: the director is typically also the owner — dividends vs remuneration classification has tax implications (not an audit assertion but affects presentation and the director's financial interest). Cross-reference: RPT.D4 (related party disclosure) for directors as related parties; EQY.D2 for dividends.$$,
   false, 3,
   $$Susceptibility, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRL.R4', 'PRL',
   $$Payroll costs are not completely recorded or correctly classified$$,
   $$Completeness [IS]; Classification [IS]$$,
   $$Off-payroll workers treated as self-employed when they should be on payroll (IR35 / off-payroll working rules — applies to medium and large private sector employers from April 2021). Misclassification creates: unrecorded employer NIC liability; potential PAYE settlement agreements; incorrect expense classification (consultancy vs employment costs). Also: share-based payments (IFRS 2 / FRS 102 s.26) not recognised where options or shares are granted to employees — the fair value charge may be omitted in OMTs with informal arrangements. Auto-enrolment non-compliance creating unrecorded pension liabilities.$$,
   false, 4,
   $$Complexity, Change$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('PRL.R5', 'PRL',
   $$Payroll costs are recorded in the incorrect period$$,
   $$Cut-off [IS]$$,
   $$Payroll run dates straddling the year end — final pay run of the year may include or exclude days in the next period. Bonus accruals for work performed in the period but approved/paid after the reporting date — timing of recognition under IAS 19.11 (recognised when the employee has rendered the service). Month-end payroll accruals where pay dates do not align with the reporting date. Generally lower risk for monthly-paid employees but elevated for weekly-paid or hourly-paid workforces.$$,
   false, 5,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.A1', 'PRL',
   'A',
   $$Proof-in-total: headcount × average pay to total payroll charge; monthly trend versus starters and leavers. Where headcount data is reliable: build an independent expectation using joiners/leavers dates and contracted pay rates. Investigate variances above threshold. For employer costs: NIC and pension as a percentage of gross pay versus statutory rates. Corroborative — not sufficient as the sole procedure where payroll occurrence is a fraud risk.$$,
   1,
   $$PRL.R1, PRL.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D1', 'PRL',
   'D',
   $$Select a sample of employees (stratified by risk — include recent joiners, leavers, highest-paid, unusual payments) and test: (a) existence — agree to HR records, employment contract, NI number on RTI submission; (b) pay rates — agree to contracts or approved pay scales; (c) payment — trace to bank payment and confirm recipient account; (d) for leavers: verify final pay date corresponds to leaving date per HR records. Where payroll fraud risk is specifically identified: consider physical verification (independent confirmation of employee identity) and test for employees sharing bank accounts.$$,
   2,
   $$PRL.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D2', 'PRL',
   'D',
   $$Reconcile payroll system totals to GL postings for gross pay, employer NIC, employer pension and net pay; agree year-end PAYE/NIC creditor to the RTI submission (P35 equivalent / full payment submission). Investigate reconciling items. For multi-entity groups: verify correct allocation of payroll costs between entities.$$,
   3,
   $$PRL.R1, PRL.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D3', 'PRL',
   'D',
   $$Recompute payroll-related accruals: (a) holiday pay — entitlement × daily rate × accrued days (cross-reference EST.P1 for simple OMT estimates); (b) bonus — agree to board minutes/approval and performance criteria; recompute based on terms; (c) employer NIC on accrued bonuses — verify rate applied; (d) pension contributions — agree to scheme documentation and auto-enrolment requirements; (e) PAYE/NIC creditor — agree to January RTI filing. Where the reporting date is mid-week for weekly-paid employees, verify the wage accrual calculation.$$,
   4,
   $$PRL.R2, PRL.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D4', 'PRL',
   'D',
   $$For each director: (a) agree remuneration to contract/minutes; (b) agree benefits-in-kind to supporting documentation (car, accommodation, medical insurance — P11D data); (c) agree pension contributions to scheme and employer returns; (d) test compensation for loss of office to board approval; (e) complete the directors' remuneration disclosure schedule per CA 2006 / Small Companies regime requirements; (f) classify dividends vs remuneration correctly; (g) cross-reference LON.D3 for director loan balances and s.455 exposure. Where directors are also PSCs, verify consistency with PSC register.$$,
   5,
   $$PRL.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D5', 'PRL',
   'D',
   $$Review payments to self-employed individuals, consultants and personal service companies: (a) assess whether IR35 / off-payroll working rules apply (the entity's determination, or HMRC's CEST tool assessment); (b) where workers should be on payroll, assess the unrecorded NIC/PAYE liability; (c) test share-based payment charges where options or shares have been granted — verify the fair value computation (IFRS 2.10-13 / FRS 102 s.26.6-9) or confirm no such arrangements exist; (d) verify auto-enrolment compliance — eligible jobholders enrolled, employer contributions at minimum rates. Cross-reference: TAX.R1 for PAYE settlement exposure.$$,
   6,
   $$PRL.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('PRL.D6', 'PRL',
   'D',
   $$Test disclosure requirements: (a) average number of employees (CA 2006 s.411 — by category); (b) staff costs — wages, social security, pension (CA 2006 s.411); (c) directors' remuneration — aggregate and highest-paid, benefits and pensions (SI 2008/410 Sch. 5 for large; SI 2008/409 Sch. 3 for small); (d) key management personnel compensation (IAS 24.17 / FRS 102 s.33.7); (e) share-based payment disclosures where applicable (IFRS 2 / FRS 102 s.26). Verify consistency between the payroll testing results and the disclosures.$$,
   7,
   $$PRL.R3, PRL.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- TAX — Taxation
-- Risks: 4  |  Procedures: 7
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('TAX.R1', 'TAX',
   $$The current tax provision is not accurately computed$$,
   $$Accuracy [IS]; Valuation and allocation [BS]$$,
   $$Disallowable expenditure, capital allowances, losses brought forward, group relief and other adjustments miscomputed — resulting in an incorrect current tax charge and creditor/debtor. Includes: capital allowances claimed on items that are not qualifying expenditure; disallowable expenses omitted (entertaining, fines, depreciation); loss relief applied incorrectly (time limits, restrictions); small profits rate and marginal relief calculations (applicable for FY2023 onwards). Prior-year settlement: where the prior-year computation has been finalised with HMRC, verify the under/over-provision is correctly recognised. Self-review threat: where the audit firm also prepares the tax computation, the engagement team must comply with the Ethical Standard and document the safeguards applied — the testing must maintain independence and professional scepticism.$$,
   false, 1,
   $$Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('TAX.R2', 'TAX',
   $$Deferred tax assets and liabilities are not completely recognised or correctly measured$$,
   $$Completeness [BS]; Valuation and allocation [BS]$$,
   $$Timing differences (FRS 102) or temporary differences (IFRS) omitted or incorrectly measured; deferred tax asset recognition biased towards optimistic recoverability assumptions. Framework distinction: FRS 102 s.29 uses the **timing difference** approach (income statement method — differences between taxable and accounting profit that originate and reverse); IAS 12 uses the **temporary difference** approach (balance sheet method — differences between the carrying amount and tax base of assets and liabilities). Key areas where the two frameworks diverge: revaluation surpluses (IAS 12 requires deferred tax; FRS 102 s.29.12A permits non-recognition for investment property measured at fair value); goodwill (IFRS prohibits deferred tax on initial recognition; FRS 102 s.29.12 recognises on amortisable goodwill). Deferred tax asset recognition: IAS 12.24 requires probability of future taxable profits; FRS 102 s.29.7 requires recoverability to be "probable" — in both cases management must provide supportable forecasts (cross-reference EST.D4 for challenge of assumptions).$$,
   false, 2,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('TAX.R3', 'TAX',
   $$Uncertain tax positions are not recognised or disclosed$$,
   $$Completeness [BS]; Valuation and allocation [BS]; Completeness [P&D]$$,
   $$Open HMRC enquiries, disputed positions, aggressive planning arrangements or uncertain tax treatments not provided for or not disclosed. IFRIC 23 (IFRS): measure uncertain tax positions at the most likely amount or expected value, whichever better predicts the resolution. FRS 102: measure provisions for uncertain tax at the best estimate (IAS 37-based approach via s.21). Includes: transfer pricing adjustments (for entities within groups — cross-reference RPT); R&D tax credit claims under HMRC scrutiny; PAYE settlement agreements for employment tax disputes; appeals against assessments. Disclosure: the entity must disclose contingent liabilities (possible tax exposures where outflow is not probable but not remote) and estimation uncertainty (where the tax position involves significant judgement about amounts).$$,
   false, 3,
   $$Uncertainty, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('TAX.R4', 'TAX',
   $$Tax-related disclosures are not complete or understandable$$,
   $$Completeness [P&D]; Classification and understandability [P&D]; Accuracy and valuation [P&D]$$,
   $$Tax disclosures omit required information: current tax charge split, deferred tax movement analysis, tax rate reconciliation (IFRS / large entities), and explanation of the relationship between the charge and the accounting profit. For entities reporting under IAS 12: requires detailed reconciliation of effective rate to statutory rate (IAS 12.81(c)). For FRS 102: disclosure of current and deferred tax charge, and explanation of significant components. Deferred tax balance disclosures: nature of temporary/timing differences; unused tax losses; unrecognised deferred tax assets. Cross-reference: TAX.R3 for uncertain position disclosures.$$,
   false, 4,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.A1', 'TAX',
   'A',
   $$Effective rate reconciliation: compare the actual tax charge (current + deferred) as a percentage of accounting profit to the statutory rate; identify and explain each reconciling item (disallowable expenses, capital allowances, losses, rate changes, prior-year adjustments, deferred tax movements). This is both an analytical procedure and, for entities reporting under IAS 12 or as large companies, a required disclosure. For small entities under FRS 102 s.29: the reconciliation is an audit technique rather than a disclosure requirement, but serves the same purpose. Investigate unexpected reconciling items.$$,
   1,
   $$TAX.R1, TAX.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.D1', 'TAX',
   'D',
   $$Test the current tax provision against the computation: (a) agree accounting profit to the financial statements; (b) test adjustments — disallowable expenditure agreed to detailed analysis, capital allowances to fixed asset records and capital allowances computation, losses to prior-year returns and HMRC correspondence; (c) verify the tax rate applied (substantively enacted at the reporting date); (d) compare prior-year provision to the filed return and actual settlement — recognise the under/over-provision; (e) verify PAYE/NIC creditor agrees to the latest RTI submission. Where the firm prepares the computation: document the safeguards for the self-review threat per the Ethical Standard; the reviewer must assess the computation with the same rigour as a third-party computation.$$,
   2,
   $$TAX.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.D2', 'TAX',
   'D',
   $$Recompute the deferred tax balance: (a) identify all timing differences (FRS 102) or temporary differences (IFRS) — accelerated capital allowances, revaluation surpluses, losses carried forward, short-term timing differences on accruals, share-based payments; (b) measure at the tax rate enacted or substantively enacted at the reporting date (IAS 12.47 / FRS 102 s.29.12 — "enacted or substantively enacted", not merely "enacted"); (c) for deferred tax assets on losses: challenge management's forecast of future taxable profits — test against business plans and post-year-end actuals (cross-reference EST.D4 for assumption challenge); (d) verify deferred tax asset/liability classification as non-current (IAS 1.56 / FRS 102 s.4.4A); (e) test the deferred tax movement reconciliation.$$,
   3,
   $$TAX.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.D3', 'TAX',
   'D',
   $$Review uncertain tax positions: (a) inspect HMRC correspondence for open enquiries, information notices, assessments, appeals; (b) inquire of management and the tax advisers about uncertain treatments, aggressive positions, R&D claims under review, transfer pricing exposures; (c) for each identified uncertain position, evaluate: probability of outflow (provision threshold), measurement method (most likely amount or expected value under IFRIC 23; best estimate under FRS 102 s.21); (d) where provision is made, test the calculation; (e) where provision is not made, evaluate whether disclosure as a contingent liability is required; (f) obtain written representation on completeness of tax disputes and uncertain positions.$$,
   4,
   $$TAX.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.D4', 'TAX',
   'D',
   $$Test tax disclosures against the applicable framework: (a) current tax charge — verify split between UK and overseas (where applicable); (b) deferred tax charge — verify components (origination/reversal of timing/temporary differences); (c) prior-year adjustments — verify separately disclosed; (d) rate reconciliation (IAS 12.81(c) / large company requirement) — verify completeness and accuracy of reconciling items; (e) deferred tax balance — nature of differences, losses, unrecognised assets; (f) uncertain positions — verify contingent liability disclosures per TAX.D3 findings. Cross-reference: EXP.D3 for exceptional tax items requiring separate disclosure.$$,
   5,
   $$TAX.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.D5', 'TAX',
   'D',
   $$Test the prior-year tax settlement: (a) agree the filed CT600 return to the prior-year computation in the audit file; (b) verify payment matches the filed liability (less payments on account); (c) calculate and verify the under/over-provision (prior-year provision less actual liability per filed return); (d) verify correct recognition in the current year (prior-year adjustment in the tax charge). Where HMRC has opened an enquiry into a prior period, assess the status and provision implications (cross-reference TAX.D3).$$,
   6,
   $$TAX.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('TAX.P1', 'TAX',
   'P',
   $$For simple OMTs where the tax computation is straightforward (single entity, UK-only, no losses, no uncertain positions): combine current and deferred tax testing into a single recomputation workpaper. (a) Recompute current tax from the financial statements through to the liability; (b) identify all timing differences (typically: accelerated capital allowances, short-term timing differences on accruals) and compute deferred tax at the substantively enacted rate; (c) reconcile to the accounts and investigate differences. This pragmatic approach is more efficient than separate TAX.D1 and TAX.D2 workpapers for simple cases. Document the basis for concluding the entity is "simple" (no overseas, no group, no uncertainties).$$,
   7,
   $$TAX.R1, TAX.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- GCN — Going concern
-- Risks: 4  |  Procedures: 9
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('GCN.R1', 'GCN',
   $$Management's going concern assessment is inadequate in scope, method or period$$,
   $$n/a (pervasive)$$,
   $$Management's assessment of going concern does not cover the required period — at least 12 months from the expected date of approval of the financial statements (ISA 570 (Revised 2024)). Assessment inadequacies include: failure to identify events and conditions on a gross basis before considering management's mitigating actions; insufficient evaluation of the method, assumptions and data underlying the assessment; period assessed from the reporting date rather than the expected approval date; management relying on informal or verbal assessment rather than documented analysis. For OMTs, the assessment may default to a brief paragraph in the directors' report without supporting cash flow analysis. Where management's assessment period falls short, the auditor must request extension (ISA 570.14).$$,
   false, 1,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('GCN.R2', 'GCN',
   $$Going concern forecasts are based on unreasonable assumptions or unsupported financial commitments$$,
   $$n/a (pervasive)$$,
   $$Significant assumptions underlying management's going concern assessment are unreasonable when assessed against available evidence: revenue growth inconsistent with market trends or post-year-end actuals; cost assumptions that ignore known cost increases; working capital assumptions that ignore historical patterns; support letters from related parties or owners without evidenced capacity to provide the stated support; reliance on uncommitted refinancing or asset disposals that have not progressed. ISA 570.16 requires the auditor to evaluate the assumptions and to consider whether management has considered all relevant information. Elevated where the entity is loss-making, has net current liabilities, or is dependent on a single revenue source or customer.$$,
   false, 2,
   $$Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('GCN.R3', 'GCN',
   $$Going concern disclosures are incomplete or misleading$$,
   $$n/a (pervasive)$$,
   $$Going concern disclosures do not adequately describe the basis of preparation, events and conditions creating uncertainty, or the period of management's assessment. FRS 102 s.3.9 requires disclosure of material uncertainties related to events or conditions that cast significant doubt on going concern. IAS 1.25 requires disclosure when material uncertainties exist. ISA 570 (Revised 2024) introduced a mandatory Going Concern section in every auditor's report — the entity's own disclosures must be sufficient to support this section. Close-call situations — where significant management judgement concludes no material uncertainty despite concerning indicators — require particular disclosure attention, including description of the events and conditions and how they were resolved. Where material uncertainty exists, the MURGC section replaces the standard GC section.$$,
   false, 3,
   $$Complexity, Change$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('GCN.R4', 'GCN',
   $$Events after the reporting date materially affect the going concern assessment but are not reflected$$,
   $$n/a (pervasive)$$,
   $$Events occurring between the reporting date and the date the financial statements are authorised for issue may fundamentally alter the going concern assessment: loss of a major customer or contract; breach of lending covenants; withdrawal of financial support; significant legal judgement; deterioration in trading; regulatory action. ISA 560 requires the auditor to consider the effect of subsequent events on going concern. Where events create a material uncertainty not reflected in the financial statements, the auditor considers the impact on the audit opinion. Cross-reference: LON.R4 (covenant compliance) — a post-year-end covenant breach has direct GCN implications.$$,
   false, 4,
   $$Change, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.A1', 'GCN',
   'A',
   $$Perform a high-level cash flow headroom analysis: (a) compare forecast cash balances against committed facility limits month by month over the assessment period; (b) identify the month of minimum headroom and calculate the margin; (c) stress-test the minimum headroom month under a reasonable downside scenario (e.g. revenue −10–15%, delayed receipts +30 days); (d) assess whether the entity has sufficient liquidity throughout the assessment period. For OMTs without detailed cash flow forecasts, construct a simplified model from management accounts, bank statements and known commitments. This provides an independent analytical framework before detailed procedure testing. Corroborative — not sufficient alone where indicators of concern exist.$$,
   1,
   $$GCN.R1, GCN.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D1', 'GCN',
   'D',
   $$Obtain and evaluate management's going concern assessment (ISA 570 (Revised 2024)): (a) confirm the assessment covers at least 12 months from the expected date of approval of the financial statements; (b) evaluate the method — formal cash flow model, profit forecast, or narrative assessment — against the complexity of the entity; (c) verify events and conditions have been identified on a gross basis before considering management's mitigating actions; (d) evaluate the data underlying the assessment — opening position agrees to the management accounts, pipeline data to contracts, cost base to recent history; (e) where management's assessment is informal or verbal, document what was discussed and assess whether a formal assessment should have been prepared. For entities with no indicators of concern and simple operations, a brief documented assessment may be adequate.$$,
   2,
   $$GCN.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D2', 'GCN',
   'D',
   $$Test management's forecasts: (a) verify arithmetic accuracy of cash flow or profit projections; (b) compare key assumptions to post-year-end actuals (revenue run rate, cost trends, cash collection) — where actuals diverge materially from forecast, challenge management's explanation; (c) test sensitivity to key variables — apply plausible downside scenarios to revenue, margins and working capital; (d) assess facility headroom at the forecast trough point; (e) where the entity is covenant-dependent, recompute forecast covenant compliance at each test date. Cross-reference: EST.D4 (assumption challenge for estimates); LON.D2 (covenant recomputation).$$,
   3,
   $$GCN.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D3', 'GCN',
   'D',
   $$Where going concern depends on financial support: (a) obtain signed letters of support — verify the supporter has the financial capacity to honour the commitment by reviewing their financial statements, bank confirmations or other evidence of resources; (b) for bank facilities — confirm renewal or extension in writing, review terms and conditions including covenants; (c) for asset disposal plans — test progress (marketing, offers received, completion timelines); (d) for cost reduction plans — verify implementation evidence, assess whether savings are achievable in the timeframe; (e) evaluate whether support is legally enforceable or merely a statement of intent, and document the distinction. For OMTs, owner-director support letters are common — verify the director's personal financial capacity where the entity's survival depends on it.$$,
   4,
   $$GCN.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D4', 'GCN',
   'D',
   $$Review events after the reporting date for going concern implications (ISA 560 linkage): (a) read post-year-end management accounts and bank statements through to the date of the auditor's report; (b) inquire of management about any events that individually or collectively may cast significant doubt; (c) review board minutes for decisions or discussions affecting continuity; (d) review correspondence with lenders, landlords, regulators, and major customers for adverse developments; (e) where post-year-end events create or remove a material uncertainty, evaluate whether financial statement adjustments or disclosure modifications are needed. This procedure runs up to the date of the auditor's report — not just fieldwork completion.$$,
   5,
   $$GCN.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D5', 'GCN',
   'D',
   $$Document two distinct conclusions required by ISA 570 (Revised 2024): (1) **Basis appropriateness** — conclude whether management's use of the going concern basis of accounting is appropriate, based on the evidence obtained; (2) **MURGC determination** — conclude whether a material uncertainty related to going concern has been identified, defined as an uncertainty arising from events or conditions that, individually or collectively, may cast significant doubt on the entity's ability to continue as a going concern. Document close-call rationale where significant judgement is exercised — this must explain which events or conditions were identified, why they do or do not constitute a material uncertainty, and what evidence supports the conclusion. Both conclusions are required regardless of outcome.$$,
   6,
   $$GCN.R1, GCN.R2, GCN.R3, GCN.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D6', 'GCN',
   'D',
   $$Prepare the mandatory Going Concern section for the auditor's report (ISA 570 (Revised 2024) paras 34–36): (a) **No MURGC** — the GC section states the basis of the conclusion, references management's assessment, and describes how the auditor evaluated it; for close-call situations, it must reference the related disclosures and describe the auditor's evaluation; (b) **MURGC identified** — a Material Uncertainty Related to Going Concern section replaces the standard GC section, draws attention to the entity's disclosures, and states that these conditions indicate a material uncertainty; (c) for listed entities — include aspects of the auditor's response most relevant to the events or conditions identified. The GC section is now mandatory in every auditor's report — omission is a reporting deficiency. Consider KAM status where applicable (ISA 701 entities).$$,
   7,
   $$GCN.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D7', 'GCN',
   'D',
   $$Communicate with TCWG on going concern matters (ISA 570 (Revised 2024) enhanced requirement): (a) the identified events and conditions; (b) management's assessment and the auditor's evaluation of it; (c) the auditor's two conclusions (basis appropriateness and MURGC determination); (d) implications for the auditor's report, including any planned emphasis of matter or modification; (e) any additional disclosures the auditor considers necessary. Communicate promptly — do not delay until the completion stage. For OMTs where TCWG is the owner-manager, the communication may be less formal but must still be documented. Cross-reference: MOJ.D5 (fraud stand-back) — the completion sequencing is: fraud stand-back → GC conclusions → report drafting.$$,
   8,
   $$GCN.R1, GCN.R2, GCN.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('GCN.D8', 'GCN',
   'D',
   $$Before forming the opinion, stand back over all GCN evidence (ISA 315R stand-back adapted for GCN): (a) has contradictory evidence been adequately addressed? (b) are the two conclusions supported by the cumulative audit evidence? (c) have post-year-end events been considered through to the date of the auditor's report? (d) are disclosures consistent with the conclusions reached? (e) are written representations on going concern consistent with the evidence? This is the GCN element of the broader ISA 315R risk assessment stand-back (distinct from the MOJ.D5 fraud stand-back and the EST.D11 estimates stand-back). The three stand-backs at completion: MOJ.D5 (fraud) → GCN.D8 (going concern) → ISA 315R (overall risk assessment via copilot check).$$,
   9,
   $$GCN.R1, GCN.R2, GCN.R3, GCN.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- MOJ — Management override of controls & journal testing
-- Risks: 1  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('MOJ.R1', 'MOJ',
   $$Financial statements are materially misstated through management override of controls$$,
   $$All (pervasive)$$,
   $$Non-rebuttable presumed significant fraud risk per ISA 240 (Revised). Management is in a unique position to override controls that otherwise appear to operate effectively. Override can be perpetrated through: (a) recording fictitious journal entries, particularly close to the end of the reporting period; (b) applying inappropriate assumptions and judgements in accounting estimates to manipulate reported results; (c) entering into, or structuring, significant transactions outside the normal course of business, including related party transactions designed to misrepresent the economic substance. The fraud risk is presumed regardless of the entity's size, complexity or control environment. This risk cannot be rebutted — the auditor must perform the prescribed procedures in every audit. Cross-reference: EST.R5 captures the inherent bias dimension of estimates; MOJ addresses the fraud dimension. RPT.R3 captures the fraud dimension of structured related party transactions; MOJ.D4 addresses the override component.$$,
   true, 1,
   $$Susceptibility$$,
   'Higher',
   true)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D1', 'MOJ',
   'D',
   $$Establish the completeness of the journal entry population: (a) reconcile the total of journal entries tested to the trial balance movement (opening to closing); (b) where the entity uses multiple journals (sales, purchases, cash, nominal), reconcile all sub-journals to the general ledger; (c) identify journal entry sources — manual entries, system-generated, automated interfaces — and confirm the population includes all sources; (d) where consolidation journals exist, include in the population. This is a gateway procedure — completeness of the population must be established before risk-based selection in MOJ.D2.$$,
   1,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D2', 'MOJ',
   'D',
   $$Select journal entries for testing based on risk criteria responsive to override (ISA 240 (Revised)): (a) entries made at or near the end of the reporting period; (b) top-side or post-closing entries not processed through the normal journal entry system; (c) entries to seldom-used accounts (suspense, intercompany, provisions, reserves); (d) entries with round-sum amounts or repeated patterns; (e) entries posted by senior management, the owner-director, or individuals who do not ordinarily make journal entries; (f) entries with unusual account combinations (e.g. revenue to cash, expense to balance sheet). For selected entries: corroborate the business rationale with evidence beyond the preparer's explanation — supporting documentation, third-party evidence, or independent inquiry. The testing must include an element of unpredictability — vary the selection criteria, sample size or timing from year to year so the approach is not predictable. Under the ISA 240 (Revised) fraud response framework, ensure journal testing is specifically responsive to identified fraud risks.$$,
   2,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D3', 'MOJ',
   'D',
   $$Evaluate accounting estimates for indicators of management bias through the fraud lens (ISA 240.32(b)): (a) review the retrospective analysis from EST.D1 for systematic over- or under-estimation indicating intentional manipulation; (b) assess whether changes in estimation methods coincide with changes that benefit management (bonus thresholds, covenant compliance, tax positions); (c) evaluate whether the aggregate of estimate differences is one-directional; (d) consider whether management has selected assumptions at the extreme ends of reasonable ranges to achieve a desired outcome. Where bias indicators suggest fraud, escalate: reconsider the overall fraud risk assessment, consider whether additional procedures are needed, and evaluate the effect on the audit opinion. Cross-reference: EST.D9 addresses bias from the inherent risk perspective; MOJ.D3 addresses it from the fraud perspective. Both apply — they are complementary, not duplicative.$$,
   3,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D4', 'MOJ',
   'D',
   $$Evaluate significant transactions outside the normal course of business: (a) assess the business rationale — does the transaction have a legitimate commercial purpose, or does it appear designed to achieve a particular accounting outcome? (b) examine related party involvement — are parties to the transaction connected to management? (c) verify authorisation — was the transaction approved at the appropriate level (board, shareholders)? (d) assess the accounting treatment — does it reflect economic substance or merely legal form? (e) for structuring through related parties or special purpose entities, consider whether the arrangement is designed to misrepresent or conceal (ISA 550.18 linkage). Communicate significant unusual transactions promptly with management and TCWG per ISA 240 (Revised) enhanced communication requirements. For listed entities, consider whether the transaction warrants reporting as a KAM (ISA 701).$$,
   4,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D5', 'MOJ',
   'D',
   $$Stand-back evaluation required by ISA 240 (Revised) — before concluding on the audit: (a) revisit the initial fraud risk assessment in light of all evidence obtained during the audit, across all areas — have journal testing, estimate evaluation, RPT findings or other procedures revealed indicators not anticipated at planning? (b) evaluate whether the cumulative findings alter the initial fraud risk conclusions; (c) assess whether the audit responses to identified fraud risks were sufficient; (d) consider analytical relationships that remain unexplained; (e) consider written representations about fraud in light of other evidence. If the stand-back reveals indicators of previously unidentified fraud, perform additional procedures and reconsider the audit opinion. Document the stand-back evaluation and its outcome. Completion sequencing: MOJ.D5 (fraud stand-back) → GCN.D8 (going concern stand-back) → ISA 315R stand-back (overall risk assessment via copilot check).$$,
   5,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D6', 'MOJ',
   'D',
   $$Understand the entity's fraud reporting channels (ISA 240 (Revised)): (a) inquire of management and TCWG about the existence, design and operation of any whistleblower, tip-off or fraud reporting program; (b) for entities with such programs, consider the implications of any complaints or tips received — have they been investigated and resolved? (c) for entities without formal programs (common in OMTs with 5–10 employees), consider this in the fraud risk assessment context — the absence of a reporting channel is not itself a deficiency for small entities, but it removes a potential detection mechanism; (d) consider whether to communicate to TCWG the benefits of establishing a reporting mechanism, particularly where the entity is growing. For OMTs where TCWG is the owner-manager, this inquiry is directed to management and documented as such — the distinction between management and TCWG may be minimal.$$,
   6,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D7', 'MOJ',
   'D',
   $$Consider the use of technology and data analytics in fraud risk procedures (ISA 240 (Revised)): (a) evaluate whether automated tools or data analytics would enhance the identification of unusual transactions, journal entry patterns, or revenue anomalies — examples include: Benford's Law analysis of journal amounts, duplicate payment detection, unusual posting time analysis, account combination frequency analysis; (b) document the rationale where technology is or is not used; (c) where specialist tools are unavailable (common in SMPs), a spreadsheet analysis of the full journal population may satisfy the requirement — pivot tables filtering by user, date, amount, account combination; (d) consider the entity's own use of technology that could be exploited for override — automated journal interfaces, ERP system access controls, spreadsheet-based consolidation models. Cross-reference: REV procedures for revenue pattern analysis. The requirement is to consider technology, not to mandate it — proportionate application is key for OMTs.$$,
   7,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('MOJ.D8', 'MOJ',
   'D',
   $$Obtain written representations from management and TCWG (ISA 240.39): (a) management acknowledges its responsibility for the design, implementation and maintenance of internal controls to prevent and detect fraud; (b) management has disclosed to the auditor the results of its assessment of the risk that the financial statements may be materially misstated as a result of fraud; (c) management has disclosed all known instances of fraud or suspected fraud affecting the entity; (d) management has disclosed all known allegations of fraud or suspected fraud communicated by employees, former employees, analysts, regulators or others. Evaluate the representations for consistency with other evidence obtained. Where representations are inconsistent with findings, consider the implications for the reliability of other representations and the audit as a whole.$$,
   8,
   $$MOJ.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- RPT — Related parties
-- Risks: 5  |  Procedures: 8
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('RPT.R1', 'RPT',
   $$Related party relationships and transactions have not been completely identified or disclosed to the auditor$$,
   $$Completeness [BS]; Completeness [IS]; Completeness [P&D]$$,
   $$Related party relationships and transactions are not disclosed to the auditor — either because management is unaware of them (complexity of group structures, indirect relationships) or because management deliberately withholds information (susceptibility). ISA 550.11 requires the auditor to obtain an understanding of related party relationships and transactions, and ISA 550.13 requires the auditor to remain alert throughout the audit for information indicating previously unidentified related party relationships or transactions. Elevated in owner-managed entities where the distinction between personal and business transactions is blurred, directorships are held across multiple entities, and family members may have undisclosed business interests. Includes: relationships that ceased during the period but had transactions; key management personnel and their close family members (IAS 24.9 / FRS 102 s.33.2 definition); entities under common control.$$,
   false, 1,
   $$Susceptibility, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('RPT.R2', 'RPT',
   $$Related party transactions are disclosed incompletely, inaccurately or misleadingly$$,
   $$Completeness [P&D]; Classification and understandability [P&D]; Accuracy and valuation [P&D]$$,
   $$Related party disclosures do not comply with the applicable framework: IAS 24 requires disclosure of the nature of the relationship, transaction amounts, outstanding balances, terms, provisions for doubtful debts, and expense recognised for bad/doubtful debts; FRS 102 s.33.9 requires similar disclosures; small companies applying s.1A Regulations must disclose material transactions not at market value with controlling parties, directors and entities under common control. Common omissions: terms and conditions of balances (interest, security, settlement); transactions with key management personnel (compensation disclosure under IAS 24.17 / FRS 102 s.33.7); guarantees and commitments; arm's-length assertions without supporting evidence. Where the entity claims an arm's-length basis for a transaction, that claim must be supported (ISA 550.25–26).$$,
   false, 2,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('RPT.R3', 'RPT',
   $$Loans, balances and guarantees with related parties are misstated or incompletely disclosed$$,
   $$Completeness [BS]; Accuracy [BS]; Valuation and allocation [BS]; Presentation [P&D]$$,
   $$Director loan accounts, intercompany balances, and guarantees with related parties are misstated or inadequately disclosed. Includes: director loan accounts with incorrect balances (repayments not recorded, benefits in kind not captured); s.455 CTA 2010 tax exposure on overdrawn director loan accounts at year end; intercompany balances not reconciled or confirmed between group entities; guarantees and indemnities given by the entity to related parties (or received from them) not disclosed; impairment of amounts owed by related parties not assessed. Cross-reference: LON.R3 (director and intercompany funding); EQY.R2 (distributions from non-distributable reserves via director accounts). This risk is distinct from RPT.R1 (which addresses identification) and RPT.R2 (which addresses general disclosure).$$,
   false, 3,
   $$Susceptibility, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('RPT.R4', 'RPT',
   $$Transactions routed through related parties to misrepresent the economic substance of business events$$,
   $$All [BS/IS/P&D]$$,
   $$Significant transactions outside the normal course of business are routed through related parties to misrepresent or conceal their economic substance. ISA 550.18 requires the auditor to evaluate whether identified related party transactions outside normal business are indicative of fraud. Schemes include: revenue inflation through circular transactions between connected entities; asset transfers at off-market values to manipulate reported results; cost absorption or allocation between group entities to shift profits or losses; transactions designed to circumvent regulatory requirements, covenant tests, or tax obligations; use of special purpose entities controlled by management. Fraud-flagged because the purpose of the structure is to deceive — the economic substance of the transaction is different from its legal form. Cross-reference: MOJ.R1 (management override — structuring transactions is an override mechanism); MOJ.D4 (significant unusual transactions).$$,
   true, 4,
   $$Susceptibility$$,
   'Higher',
   true)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('RPT.R5', 'RPT',
   $$Key management personnel compensation is misstated or incompletely disclosed$$,
   $$Accuracy [IS]; Completeness [P&D]; Classification and understandability [P&D]$$,
   $$Compensation paid to key management personnel (as defined in IAS 24.9 / FRS 102 s.33.6) is not completely or accurately disclosed. IAS 24.17 requires disclosure of total compensation by category (short-term benefits, post-employment benefits, other long-term benefits, termination benefits, share-based payments). FRS 102 s.33.7 requires disclosure of compensation in total. Companies Act 2006 s.412–413 requires disclosure of directors' remuneration, including aggregate amounts and highest-paid director. For OMTs, the key management personnel are typically the directors — the risk is that benefits in kind, pension contributions, or payments to connected persons are not captured in the disclosed amount. Cross-reference: PRL.R3 (directors' remuneration and disclosure).$$,
   false, 5,
   $$Susceptibility, Subjectivity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.A1', 'RPT',
   'A',
   $$Analyse related party balances and transaction volumes year-on-year: (a) compare director loan account balances and movements to prior year — investigate significant changes in borrowing or repayment patterns; (b) compare intercompany balances to prior year — investigate new entities or unusual movements; (c) compare related party transaction volumes by category to prior year — identify new transaction types or significant increases; (d) for OMTs, reconcile director drawings and loan movements to dividends declared and assess whether the pattern suggests undeclared drawings. Corroborative — not sufficient as the sole procedure for RPT.R4 (fraud risk).$$,
   1,
   $$RPT.R1, RPT.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D1', 'RPT',
   'D',
   $$Independently identify related party relationships beyond management's representations (ISA 550.17): (a) cross-search Companies House for directorships and PSC (Persons with Significant Control) status of all directors, company secretary and significant shareholders — identify common directorships and shareholdings; (b) review the entity's register of directors' interests; (c) review board minutes for declarations of interest and approvals of related party transactions; (d) inspect correspondence files for references to connected entities; (e) review bank statements for payments to or from parties not in the sales/purchase ledger; (f) inquire of management and TCWG about related party relationships, including family members' business interests; (g) remain alert throughout the audit for indicators of previously unidentified relationships (ISA 550.13) — document any identified during fieldwork and reassess.$$,
   2,
   $$RPT.R1$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D2', 'RPT',
   'D',
   $$Test related party balances: (a) reconcile intercompany balances between group entities — investigate and clear reconciling items; where possible, obtain direct confirmation from the counterparty; (b) agree director loan accounts to the directors' own records or to supporting documentation (bank transfers, expense receipts, benefits in kind computations); (c) identify whether director loan accounts were overdrawn at any point during the year — if so, calculate s.455 CTA 2010 tax exposure and verify it is provided or disclosed; (d) test impairment of amounts owed by related parties — assess recoverability with reference to the debtor's financial position; (e) verify that guarantees given by the entity or received from related parties are completely disclosed, including amounts and terms.$$,
   3,
   $$RPT.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D3', 'RPT',
   'D',
   $$For each significant related party transaction: (a) inspect the underlying agreement or contract — verify the stated terms; (b) where management asserts arm's-length terms, obtain evidence to support the assertion — comparable market data, independent valuations, benchmarking to similar third-party transactions (ISA 550.25–26); (c) where terms are not at arm's length, verify the disclosure captures the nature and extent of the departure; (d) evaluate whether the transaction has a legitimate business rationale or whether the terms and structure suggest it may have been designed to achieve a particular accounting outcome; (e) for property transactions between the entity and directors — obtain independent valuation evidence; (f) for management charges — verify the basis of calculation to underlying costs and assess reasonableness against the services provided.$$,
   4,
   $$RPT.R2, RPT.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D4', 'RPT',
   'D',
   $$Test completeness and accuracy of related party disclosures against the applicable framework: (a) IAS 24 entities — verify disclosure of: relationship name and nature, transaction amounts by category, outstanding balances (including commitments), terms and conditions, provisions for doubtful debts, expense for bad/doubtful debts, key management personnel compensation by category; (b) FRS 102 s.33 entities — verify disclosure of: relationship description, transaction amounts, balances, terms and security, provisions, write-offs; (c) small companies (s.1A Regulations) — verify disclosure of material transactions with controlling parties not at market value; (d) Companies Act — verify directors' advances, credit and guarantees disclosed per s.413; (e) cross-reference to PRL.D4 (directors' remuneration disclosure). Disclosure should be compared to the population of transactions and balances tested in RPT.D2 and RPT.D3.$$,
   5,
   $$RPT.R2, RPT.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D5', 'RPT',
   'D',
   $$For related party transactions outside the normal course of business, perform specifically responsive fraud procedures (ISA 330.21 — RPT.R4 is a significant fraud risk): (a) evaluate whether the transaction has a legitimate business rationale — consider whether the stated purpose is consistent with the entity's operations and strategy; (b) assess whether the terms and structure of the transaction suggest it may have been designed to misrepresent or conceal (ISA 550.18); (c) investigate the counterparty — where the transaction is with a newly established entity, an entity controlled by management, or an entity with no independent operations, heighten professional scepticism; (d) trace the substance of the transaction beyond legal form — identify cash flows, asset movements and economic effects; (e) consider whether the transaction, taken together with other related party transactions, constitutes a pattern of override. Communicate findings to MOJ.D4 (unusual transactions) and MOJ.D5 (fraud stand-back). Where indicators suggest fraud, escalate immediately per ISA 240.$$,
   6,
   $$RPT.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.D6', 'RPT',
   'D',
   $$Make specific inquiries of management and TCWG regarding related parties (ISA 550.17–19): (a) the identity of related parties and any changes from the prior period, including parties that ceased to be related during the year; (b) the nature and purpose of all significant related party transactions; (c) whether any new related party transactions have been entered into and, if so, the type and purpose; (d) whether any transactions were entered into with related parties outside the normal course of business and the rationale; (e) whether the entity has controls over related party transactions, including authorisation and approval policies; (f) whether TCWG is aware of any related party transactions not brought to management's attention. For OMTs, the inquiry may be directed primarily to the owner-manager — document the inquiry and responses.$$,
   7,
   $$RPT.R1, RPT.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('RPT.P1', 'RPT',
   'P',
   $$For OMTs with a small number of related party transactions: test all transactions above CTT individually rather than sampling. Agree each to underlying documentation — contracts, invoices, bank transfers — and verify disclosure completeness by reference to the full population. This is often the most efficient approach for small entities where the number of related party transactions is limited but individually material.$$,
   8,
   $$RPT.R2, RPT.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ----------------------------------------------------------------------------
-- EST — Accounting estimates
-- Risks: 8  |  Procedures: 13
-- ----------------------------------------------------------------------------

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R1', 'EST',
   $$Estimates are not valued at appropriate amounts — inappropriate method$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$The estimation method or model selected by management is inappropriate for the nature of the item being estimated, is inconsistently applied, or does not comply with the applicable financial reporting framework. Includes: depreciation methods that do not reflect the pattern of economic benefit consumption; expected credit loss models with inappropriate probability weightings or staging criteria; fair value techniques that do not maximise observable inputs (IFRS 13 hierarchy); provision measurement that does not reflect a best estimate of the expenditure required to settle the obligation (IAS 37 / FRS 102 s.21). The risk is elevated where estimates require specialist valuation techniques or where the framework permits alternative methods (e.g., cost model vs revaluation model for PPE).$$,
   false, 1,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R2', 'EST',
   $$Estimates are not valued at appropriate amounts — unreasonable assumptions$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Significant assumptions underlying accounting estimates are unreasonable when assessed against available external evidence, contradicted by internal evidence, or internally inconsistent. Includes: discount rates unsupported by market data or the entity's incremental borrowing rate; useful lives that do not reflect actual asset usage patterns or technological obsolescence; provision assumptions based on optimistic outcomes without adequate basis; forecast assumptions in going concern assessments that contradict post-year-end actuals. ISA 540.22 requires the auditor to evaluate whether the assumptions are reasonable in the circumstances, individually and taken together.$$,
   false, 2,
   $$Subjectivity, Uncertainty$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R3', 'EST',
   $$Required accounting estimates have not been recognised$$,
   $$Completeness [BS]; Completeness [IS]$$,
   $$Estimates required by the applicable financial reporting framework are not recognised. Includes: obligations that meet IAS 37 / FRS 102 s.21 provision recognition criteria but are not provided for; impairment indicators under IAS 36 / FRS 102 s.27 that have not been assessed; deferred tax on timing differences (FRS 102 s.29) or temporary differences (IAS 12) not computed; expected credit losses under IFRS 9 not measured; holiday pay accruals omitted. The risk is elevated where the entity has undergone change — new activities, new standards, restructuring — that introduces estimation requirements management may not have identified. Cross-reference: area-specific completeness risks in PRV, TAX, PRL, REC.$$,
   false, 3,
   $$Complexity, Change$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R4', 'EST',
   $$Data underlying accounting estimates is inaccurate or incomplete$$,
   $$Accuracy [IS]; Valuation and allocation [BS]$$,
   $$The data feeding into the estimation process — source records, historical data used for projections, third-party information, or internally generated data — contains errors, is incomplete, or has been inappropriately processed. Includes: aged receivables listings with coding errors feeding ECL calculations; asset registers with incorrect acquisition dates or cost bases feeding depreciation; lease data with missing payment terms feeding IFRS 16 calculations; inventory cost records that do not capture all production overheads for NRV assessment. ISA 540.23 requires the auditor to obtain audit evidence about the source data used in making the estimate. IT dependency: where estimates are computed by accounting software (e.g., auto-depreciation modules, system-generated aged debt reports), data integrity depends on the IT environment — master data accuracy, processing controls, and interface completeness.$$,
   false, 4,
   $$Complexity$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R5', 'EST',
   $$Accounting estimates are biased towards a desired outcome$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Individually reasonable estimates are directionally consistent — collectively indicating a pattern of management bias. Bias indicators per ISA 540.32 include: changes in estimation methods or assumptions that coincide with changes in the entity's circumstances in a way that results in a desired outcome (e.g., increased profit, improved covenant compliance); selection of a point estimate from a range that is consistently at the optimistic or aggressive end; asymmetric recognition of gains versus losses in similar circumstances; use of management's own assumptions when observable market data is available. The fraud dimension of estimate manipulation is covered by MOJ.R1 / MOJ.D3 — this risk captures the inherent susceptibility to bias within the ISA 540 framework. Significant because bias sits at the upper end of the inherent risk spectrum: Susceptibility drives the classification.$$,
   false, 5,
   $$Susceptibility, Subjectivity$$,
   'Higher',
   true)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R6', 'EST',
   $$Estimation uncertainty and sensitivity are not properly disclosed$$,
   $$Classification and understandability [P&D]; Accuracy and valuation [P&D]; Completeness [P&D]$$,
   $$Disclosures about accounting estimates do not adequately describe the estimation methods, significant assumptions, sources and degree of estimation uncertainty, or the sensitivity of recognised amounts to changes in key assumptions. FRS 102 s.8.7 requires disclosure of key assumptions about the future and other key sources of estimation uncertainty that have a significant risk of causing a material adjustment within the next financial year. IAS 1.125-133 requires disclosure of assumptions and estimation uncertainty that have a significant risk of causing material adjustment. ISA 540.26(b) and 540.29(b) require the auditor to obtain sufficient appropriate audit evidence about whether the disclosures related to accounting estimates are reasonable in the context of the applicable framework.$$,
   false, 6,
   $$Subjectivity, Complexity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R7', 'EST',
   $$Changes in estimation methods or significant assumptions are not appropriate or not disclosed$$,
   $$Valuation and allocation [BS]; Classification and understandability [P&D]$$,
   $$The entity has changed an estimation method, model, or significant assumptions from the prior period without adequate justification or without appropriate disclosure. Changes may be driven by legitimate business reasons (changed circumstances, improved data, new framework requirements) or by an intent to achieve a desired outcome. ISA 540.21 requires the auditor to evaluate the appropriateness of changes and whether the reasons are supported. Where a change in method constitutes a change in accounting policy, the disclosure and transition requirements of IAS 8 / FRS 102 s.10 apply.$$,
   false, 7,
   $$Change, Susceptibility$$,
   'Lower',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_risks
  (id, area_code, title, assertions, body, fraud_flag, sort,
   inherent_risk_factors, risk_classification, significant)
VALUES
  ('EST.R8', 'EST',
   $$Estimates produced using a management's expert are not reliable$$,
   $$Valuation and allocation [BS]; Accuracy [IS]$$,
   $$Where management uses a specialist (a management's expert per ISA 500.5(d)) to produce an estimate — e.g., a property valuer, an actuary, a tax specialist — the expert's competence, capabilities, or objectivity may be insufficient; the data provided to the expert may be incomplete or inaccurate; or the expert's methods and assumptions may be inappropriate for the entity's circumstances. ISA 540 application material (A44-A48) and ISA 500.8 require the auditor to evaluate the work of management's expert. The risk is elevated in OMTs where the entity may engage a less specialised professional or where the auditor has limited access to the expert's working papers. Cross-reference: ISA 620 applies where the auditor uses an auditor's expert.$$,
   false, 8,
   $$Complexity, Subjectivity$$,
   'Higher',
   false)
ON CONFLICT (id) DO UPDATE SET
  title                = EXCLUDED.title,
  assertions           = EXCLUDED.assertions,
  body                 = EXCLUDED.body,
  fraud_flag           = EXCLUDED.fraud_flag,
  sort                 = EXCLUDED.sort,
  inherent_risk_factors = EXCLUDED.inherent_risk_factors,
  risk_classification  = EXCLUDED.risk_classification,
  significant          = EXCLUDED.significant;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D1', 'EST',
   'D',
   $$Perform a retrospective review of the outcome of accounting estimates included in the prior period's financial statements, or their subsequent re-estimation for the purpose of the current period (ISA 540.14). For each material estimate: (a) compare the prior-year estimate to the actual outcome or the current-year re-estimate; (b) identify any systematic over- or under-estimation that may indicate bias; (c) evaluate whether the estimation methods and assumptions used in the prior period remain appropriate. The retrospective review is not intended to call into question prior-period judgements based on information available at the time. Where outcomes differ materially from estimates, assess whether this indicates a deficiency in the estimation process or a change in circumstances. Document findings and carry forward any bias indicators to EST.D9.$$,
   1,
   $$EST.R1, EST.R2, EST.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D2', 'EST',
   'D',
   $$Obtain from management a schedule of all accounting estimates in the financial statements, including the nature of the estimate, the balance or charge, the method used, and the degree of estimation uncertainty. Test completeness by: (a) comparing the schedule to the applicable framework's requirements (FRS 102 / IFRS) for each account balance in scope; (b) reviewing for items that inherently involve estimation — provisions, impairment, fair values, deferred tax, revenue recognition over time, ECL, depreciation, holiday pay accruals; (c) scanning post-year-end events for items that reveal unrecognised estimates at the reporting date; (d) inquiring of management and those charged with governance about new activities, transactions, or circumstances that may give rise to new estimates. This procedure also establishes the population for the remaining EST procedures and identifies which estimates require area-specific testing (cross-reference to the relevant area's procedures).$$,
   2,
   $$EST.R3$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D3', 'EST',
   'D',
   $$For each material estimate, evaluate: (a) whether the estimation method is appropriate for the item being measured in the context of the applicable framework; (b) whether the method has been consistently applied from the prior period — where it has changed, evaluate whether the change is justified by changed circumstances, improved data, or a new framework requirement (ISA 540.21); (c) whether the method is appropriate for the degree of estimation uncertainty. Where the method has changed, verify that the change is disclosed as required (IAS 8 / FRS 102 s.10 for policy changes; note disclosure for changes in estimates).$$,
   3,
   $$EST.R1, EST.R7$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D4', 'EST',
   'D',
   $$For each material estimate, identify the significant assumptions and evaluate whether they are reasonable (ISA 540.22). Specifically: (a) test assumptions against external data where available; (b) evaluate internal consistency; (c) evaluate sensitivity — for estimates with high estimation uncertainty, determine the range of reasonable outcomes by varying key assumptions within plausible bounds; (d) challenge optimistic assumptions with professional scepticism. For significant risks (EST.R5 bias), extend assumption testing to include comparison of management's assumptions against independently developed alternatives.$$,
   4,
   $$EST.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D5', 'EST',
   'D',
   $$For each material estimate, obtain audit evidence about the completeness and accuracy of the data used (ISA 540.23): (a) agree source data to underlying records; (b) where data is generated by the entity's information system, evaluate the reliability of that system; (c) where external data is used, verify to independent sources; (d) where historical data is used for projections, evaluate its relevance.$$,
   5,
   $$EST.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D6', 'EST',
   'D',
   $$Where the auditor concludes that testing management's estimate is insufficient, develop an independent point estimate or range (ISA 540.18(b)): (a) select an appropriate method and assumptions independently of management; (b) where developing a range, ensure it includes only amounts supported by sufficient appropriate audit evidence; (c) compare the auditor's point estimate or range to management's recorded amount. For simple OMT estimates, direct recomputation by the auditor is often the most efficient approach.$$,
   6,
   $$EST.R1, EST.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D7', 'EST',
   'D',
   $$Where management's recorded estimate differs from the auditor's point estimate or falls outside the auditor's range: (a) evaluate whether the difference constitutes a misstatement; (b) classify the misstatement as judgemental (per ISA 450); (c) propose the adjustment on the schedule of unadjusted differences; (d) evaluate the aggregate effect of unadjusted estimate differences — a pattern of one-directional differences is a bias indicator (carry to EST.D9).$$,
   7,
   $$EST.R1, EST.R2, EST.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D8', 'EST',
   'D',
   $$Where management has used a specialist to produce an estimate (management's expert per ISA 500.5(d)): (a) evaluate the expert's competence, capabilities, and objectivity; (b) obtain an understanding of the expert's work; (c) evaluate whether the expert's work is adequate for audit purposes; (d) where the auditor uses an auditor's expert (ISA 620), the same evaluation applies but the auditor retains responsibility for the conclusion.$$,
   8,
   $$EST.R8$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D9', 'EST',
   'D',
   $$Evaluate indicators of possible management bias in accounting estimates (ISA 540.32): (a) review the retrospective analysis (EST.D1) for systematic patterns; (b) assess whether changes in estimation methods or assumptions coincide with desired outcomes; (c) evaluate the aggregate effect of estimate differences (EST.D7); (d) consider the entity's incentive structure. If indicators of bias are identified, evaluate whether the bias constitutes a misstatement and whether it may indicate a fraud risk — if so, communicate to MOJ procedures (MOJ.D3, MOJ.D5). This is a significant risk procedure: it must include substantive testing responsive to the assessed risk of bias (ISA 330.21).$$,
   9,
   $$EST.R5$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D10', 'EST',
   'D',
   $$Evaluate whether the financial statement disclosures related to accounting estimates are reasonable in the context of the applicable framework (ISA 540.26(b), 540.29(b)): (a) FRS 102 s.8.7 key assumptions disclosure; (b) IAS 1.125-133 estimation uncertainty disclosure; (c) for each significant estimate, assess whether the disclosure of the degree of estimation uncertainty is sufficient; (d) consider whether the disclosures are consistent with the auditor's understanding of the estimate obtained during testing.$$,
   10,
   $$EST.R6$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.D11', 'EST',
   'D',
   $$Before forming the audit opinion, stand back and evaluate whether the audit evidence obtained about accounting estimates, taken as a whole, is consistent (ISA 540.34): (a) evaluate whether each accounting estimate and related disclosure is reasonable, or is misstated; (b) consider all audit evidence — both corroborative and contradictory; (c) consider whether additional audit procedures are necessary; (d) evaluate whether the overall presentation of estimates achieves fair presentation; (e) consider whether the written representations from management are consistent with the audit evidence. This is the ISA 540 stand-back (distinct from the ISA 240R fraud stand-back in MOJ.D5 and the ISA 315R risk assessment stand-back). Communicate with TCWG about significant qualitative aspects of the entity's accounting practices relating to estimates (ISA 540.38, ISA 260).$$,
   11,
   $$EST.R1, EST.R2, EST.R3, EST.R4, EST.R5, EST.R6, EST.R7, EST.R8$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.A1', 'EST',
   'A',
   $$For estimates where independent benchmark data is available, perform a reasonableness assessment using external or cross-entity comparisons: (a) compare depreciation rates to industry norms; (b) compare bad debt provision percentages to sector averages or historical write-off rates; (c) compare discount rates to published reference rates; (d) compare property valuations to publicly available market data; (e) proof-in-total of aggregate estimate charges against expectations derived from the balance sheet composition. This analytical procedure provides corroborative evidence alongside the detailed procedures above. It is NOT sufficient as the sole procedure for any significant risk (ISA 330.21).$$,
   12,
   $$EST.R1, EST.R2$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;

INSERT INTO library_procedures
  (id, area_code, ptype, body, sort, responds_to)
VALUES
  ('EST.P1', 'EST',
   'P',
   $$For simple, non-complex estimates in OMT engagements where the method is straightforward and the data is verifiable, the most efficient approach is direct recomputation by the auditor (ISA 540.18(b)): (a) Holiday pay accrual: recompute from payroll records x accrued days x daily rate; (b) Straight-line depreciation: recompute from the asset register; (c) Basic bad debt provision: recompute from aged debt analysis; (d) Accruals for known liabilities: recompute from contracts or invoices. Where the auditor's recomputation agrees to management's amount (within tolerable precision), the estimate is corroborated. Where it differs, treat per EST.D7. This procedure combines method, data, and assumption testing in a single step — appropriate only where the estimate is genuinely simple.$$,
   13,
   $$EST.R1, EST.R2, EST.R4$$)
ON CONFLICT (id) DO UPDATE SET
  ptype       = EXCLUDED.ptype,
  body        = EXCLUDED.body,
  sort        = EXCLUDED.sort,
  responds_to = EXCLUDED.responds_to;


-- ===========================================================================
-- PART 2B: ISA 540 OVERLAY SEED DATA (moved after risk inserts)
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Seed the overlay with the cross-area estimate mappings
-- Estimate categories and triggered procedures based on the restructured
-- content and ISA 540 requirements
-- ---------------------------------------------------------------------------

-- REC — Receivables
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('REC.R2', 'Expected credit loss', 'Standard',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D7',
   $$Bad debt provision / ECL model — requires evaluation of method, assumptions (aging buckets, historical loss rates, forward-looking adjustments per IFRS 9), and source data integrity.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- INV — Inventory
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('INV.R2', 'Provision', 'Standard',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D7, EST.P1',
   $$NRV write-down — requires comparison of cost to estimated selling price less costs to complete and sell. For simple entities, direct auditor recomputation (EST.P1) is often sufficient.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- PPE — Property, plant and equipment
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('PPE.R3', 'Depreciation/amortisation', 'Simple',
   'EST.D3, EST.D5, EST.P1',
   $$Useful lives and depreciation method — typically a simple estimate suitable for direct recomputation. Evaluate whether lives reflect actual usage patterns.$$),
  ('PPE.R4', 'Impairment', 'Complex',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D6, EST.D7, EST.D8',
   $$IAS 36 impairment — may require VIU calculations with discount rates, or fair value less costs of disposal via expert valuation. Complex where CGU allocation and forecast assumptions are involved.$$),
  ('PPE.R5', 'Fair value', 'Complex',
   'EST.D3, EST.D4, EST.D5, EST.D8, EST.D10',
   $$Revaluation model — requires management's expert (valuer). Evaluate expert competence, valuation method, significant assumptions, and estimation uncertainty disclosures.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- PAY — Payables
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('PAY.R3', 'Provision', 'Simple',
   'EST.D2, EST.D5, EST.P1',
   $$Accrued liabilities — typically simple estimates (utility accruals, service charges). Direct recomputation from contracts/invoices per EST.P1 usually sufficient.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- LON — Loans and borrowings
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('LON.R2', 'Fair value', 'Standard',
   'EST.D3, EST.D4, EST.D5, EST.D7',
   $$Amortised cost measurement using effective interest rate method, or fair value measurement for instruments at FVTPL. Evaluate discount rate and cash flow assumptions.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- PRV — Provisions and contingencies
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('PRV.R1', 'Provision', 'Standard',
   'EST.D2, EST.D3, EST.D4, EST.D7',
   $$Recognition assessment — IAS 37 criteria: present obligation, probable outflow, reliable measurement. Evaluate whether recognition thresholds are met.$$),
  ('PRV.R2', 'Provision', 'Complex',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D6, EST.D7, EST.D8, EST.D10',
   $$Provision measurement — best estimate under IAS 37, potentially involving discount rates, probability-weighted outcomes, and expert input. Full ISA 540 programme required for material provisions.$$),
  ('PRV.R3', 'Provision', 'Standard',
   'EST.D2, EST.D4, EST.D10',
   $$Contingent liability disclosure — evaluate whether disclosure of estimation uncertainty is adequate per IAS 37.86.$$),
  ('PRV.R4', 'Provision', 'Complex',
   'EST.D3, EST.D4, EST.D5, EST.D8, EST.D10',
   $$Dilapidation provisions — require expert estimation of reinstatement costs, discount rate selection (risk-free vs incremental borrowing), and time horizon assumptions.$$),
  ('PRV.R5', 'Provision', 'Standard',
   'EST.D3, EST.D4, EST.D7',
   $$Onerous contract provisions — assess unavoidable costs vs expected economic benefits. IFRS 16 interactions for lease-related contracts.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- LEA — Leases
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('LEA.R3', 'Lease measurement', 'Standard',
   'EST.D3, EST.D4, EST.D5, EST.D7, EST.P1',
   $$ROU asset and lease liability measurement — discount rate selection (IBR when implicit rate unavailable), lease term assessment (extension/termination options), and variable payment estimates.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- EQY — Equity
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('EQY.R5', 'Share-based payment', 'Complex',
   'EST.D3, EST.D4, EST.D5, EST.D6, EST.D8, EST.D10',
   $$IFRS 2 / FRS 102 s.26 — fair value of equity instruments at grant date, often requiring option pricing models (Black-Scholes, Monte Carlo). Management's expert typically involved.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- REV — Revenue
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('REV.R4', 'Revenue measurement', 'Standard',
   'EST.D1, EST.D3, EST.D4, EST.D7',
   $$Variable consideration — discounts, rebates, returns, performance bonuses. Requires estimation of expected value or most likely amount per IFRS 15.$$),
  ('REV.R5', 'Revenue measurement', 'Complex',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D6, EST.D7',
   $$Long-term contract revenue — percentage of completion / input-output methods. Requires estimation of total contract costs, stage of completion, and variable consideration. Full ISA 540 programme for material contracts.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- PRL — Payroll
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('PRL.R2', 'Employee benefits', 'Simple',
   'EST.D5, EST.P1',
   $$Holiday pay accrual, bonus accruals — typically simple estimates suitable for direct recomputation from payroll records.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- TAX — Taxation
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('TAX.R1', 'Tax computation', 'Standard',
   'EST.D3, EST.D5, EST.P1',
   $$Current tax provision — computation from adjusted profits. For simple entities, direct recomputation is sufficient; complex where multiple jurisdictions or reliefs apply.$$),
  ('TAX.R2', 'Tax computation', 'Standard',
   'EST.D1, EST.D3, EST.D4, EST.D5, EST.D7',
   $$Deferred tax — temporary/timing differences, rate selection, recoverability assessment for DTA. Evaluate whether assumptions about future taxable profits are reasonable.$$),
  ('TAX.R3', 'Provision', 'Complex',
   'EST.D3, EST.D4, EST.D6, EST.D7, EST.D8, EST.D10',
   $$Uncertain tax positions — IFRIC 23 / FRS 102 judgement on probable outcomes, expected value vs most likely amount. May require tax specialist as management's expert.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- GCN — Going concern
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('GCN.R1', 'Going concern forecast', 'Complex',
   'EST.D2, EST.D3, EST.D4, EST.D5, EST.D6, EST.D10',
   $$Going concern assessment scope and method — ISA 570 and ISA 540 intersect: management's forecasts are accounting estimates. Evaluate forecast period, model, and whether the assessment covers all material uncertainties.$$),
  ('GCN.R2', 'Going concern forecast', 'Complex',
   'EST.D1, EST.D4, EST.D5, EST.D6, EST.D7, EST.D9',
   $$Going concern forecast assumptions — revenue growth, cost trajectories, facility renewals, cash conversion. High susceptibility to management bias (EST.D9). Full ISA 540 assumption challenge required.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- RPT — Related parties
INSERT INTO isa540_overlay (risk_id, estimate_category, estimation_complexity, triggered_est_procedures, overlay_note)
VALUES
  ('RPT.R3', 'Impairment', 'Standard',
   'EST.D3, EST.D4, EST.D5, EST.D7',
   $$Impairment of related party receivables and investments — recoverability assessment, particularly inter-company balances in group situations.$$)
ON CONFLICT (risk_id) DO UPDATE SET
  estimate_category = EXCLUDED.estimate_category,
  estimation_complexity = EXCLUDED.estimation_complexity,
  triggered_est_procedures = EXCLUDED.triggered_est_procedures,
  overlay_note = EXCLUDED.overlay_note;

-- ============================================================================
-- PART 3: COVERAGE VERIFICATION VIEWS
-- ============================================================================

-- View: Risk coverage matrix — which procedures respond to which risks
CREATE OR REPLACE VIEW v_risk_coverage AS
SELECT
  r.id                    AS risk_id,
  r.area_code,
  r.title                 AS risk_title,
  r.risk_classification,
  r.significant,
  r.fraud_flag,
  r.inherent_risk_factors,
  p.id                    AS procedure_id,
  p.ptype                 AS procedure_type
FROM library_risks r
LEFT JOIN library_procedures p
  ON r.area_code = p.area_code
 AND p.responds_to LIKE '%' || r.id || '%'
ORDER BY r.area_code, r.sort, p.sort;

-- View: Uncovered risks — risks with no responsive procedure
CREATE OR REPLACE VIEW v_uncovered_risks AS
SELECT
  r.id,
  r.area_code,
  r.title,
  r.risk_classification,
  r.significant,
  r.fraud_flag
FROM library_risks r
WHERE NOT EXISTS (
  SELECT 1
  FROM library_procedures p
  WHERE p.area_code = r.area_code
    AND p.responds_to LIKE '%' || r.id || '%'
);

-- View: Significant risks without D-type procedures (ISA 330.21 violation)
CREATE OR REPLACE VIEW v_significant_risk_gaps AS
SELECT
  r.id,
  r.area_code,
  r.title,
  r.inherent_risk_factors
FROM library_risks r
WHERE r.significant = true
  AND NOT EXISTS (
    SELECT 1
    FROM library_procedures p
    WHERE p.area_code = r.area_code
      AND p.responds_to LIKE '%' || r.id || '%'
      AND p.ptype = 'D'
  );

-- View: Orphan procedures — procedures not responding to any risk
CREATE OR REPLACE VIEW v_orphan_procedures AS
SELECT
  p.id,
  p.area_code,
  p.ptype,
  p.responds_to
FROM library_procedures p
WHERE p.responds_to IS NULL
   OR p.responds_to = '';

-- View: Area summary statistics
CREATE OR REPLACE VIEW v_area_summary AS
SELECT
  a.code                            AS area_code,
  a.name                            AS area_name,
  COUNT(DISTINCT r.id)              AS risk_count,
  COUNT(DISTINCT p.id)              AS procedure_count,
  COUNT(DISTINCT CASE WHEN r.significant THEN r.id END) AS significant_risks,
  COUNT(DISTINCT CASE WHEN r.fraud_flag  THEN r.id END) AS fraud_flagged_risks,
  COUNT(DISTINCT CASE WHEN r.risk_classification = 'Higher' THEN r.id END) AS higher_risks,
  COUNT(DISTINCT CASE WHEN r.risk_classification = 'Lower'  THEN r.id END) AS lower_risks,
  COUNT(DISTINCT CASE WHEN p.ptype = 'A' THEN p.id END) AS analytical_procs,
  COUNT(DISTINCT CASE WHEN p.ptype = 'D' THEN p.id END) AS substantive_procs,
  COUNT(DISTINCT CASE WHEN p.ptype = 'P' THEN p.id END) AS pragmatic_procs
FROM library_areas a
LEFT JOIN library_risks r      ON r.area_code = a.code
LEFT JOIN library_procedures p ON p.area_code = a.code
GROUP BY a.code, a.name
ORDER BY a.code;

-- View: Effective risk classification — merges library defaults with
-- engagement-level overrides (COALESCE pattern: override wins if present)
CREATE OR REPLACE VIEW v_effective_risk_classification AS
SELECT
  r.id                    AS risk_id,
  r.area_code,
  r.title                 AS risk_title,
  r.inherent_risk_factors,
  r.fraud_flag,

  -- Library defaults
  r.risk_classification   AS library_classification,
  r.significant           AS library_significant,

  -- Engagement override (NULL when no override exists)
  ero.engagement_id,
  ero.override_classification,
  ero.override_significant,
  ero.rationale,
  ero.overridden_by,
  ero.overridden_at,

  -- Effective values: override if present, otherwise library default
  COALESCE(ero.override_classification, r.risk_classification)
                          AS effective_classification,
  COALESCE(ero.override_significant,    r.significant)
                          AS effective_significant
FROM library_risks r
LEFT JOIN engagement_risk_overrides ero
  ON ero.risk_id = r.id
ORDER BY r.area_code, r.sort;

-- View: Engagement risk register — the complete set of active risks for an
-- engagement, combining library risks (minus exclusions) with custom risks
CREATE OR REPLACE VIEW v_engagement_risk_register AS
SELECT
  r.id                    AS risk_id,
  r.area_code,
  r.title,
  r.assertions,
  r.inherent_risk_factors,
  COALESCE(ero.override_classification, r.risk_classification)
                          AS effective_classification,
  COALESCE(ero.override_significant,    r.significant)
                          AS effective_significant,
  r.fraud_flag,
  'library'               AS source,
  ero.rationale           AS override_rationale,
  ero.engagement_id
FROM library_risks r
LEFT JOIN engagement_risk_overrides ero
  ON ero.risk_id = r.id
WHERE NOT EXISTS (
  SELECT 1 FROM engagement_exclusions ex
  WHERE ex.engagement_id = ero.engagement_id
    AND ex.item_type = 'risk'
    AND ex.item_id = r.id
)

UNION ALL

SELECT
  ecr.custom_risk_id      AS risk_id,
  ecr.area_code,
  ecr.title,
  ecr.assertions,
  ecr.inherent_risk_factors,
  ecr.risk_classification AS effective_classification,
  ecr.significant         AS effective_significant,
  ecr.fraud_flag,
  'custom'                AS source,
  ecr.rationale           AS override_rationale,
  ecr.engagement_id
FROM engagement_custom_risks ecr;

-- View: Engagement procedure register — library procedures (minus exclusions)
-- plus custom procedures for the engagement
CREATE OR REPLACE VIEW v_engagement_procedure_register AS
SELECT
  p.id                    AS procedure_id,
  p.area_code,
  p.ptype,
  p.responds_to,
  p.body,
  'library'               AS source,
  NULL::INTEGER           AS engagement_id
FROM library_procedures p

UNION ALL

SELECT
  ecp.custom_procedure_id AS procedure_id,
  ecp.area_code,
  ecp.ptype,
  ecp.responds_to,
  ecp.body,
  'custom'                AS source,
  ecp.engagement_id
FROM engagement_custom_procedures ecp;

-- View: Engagement exclusion summary — what was deselected and why
CREATE OR REPLACE VIEW v_engagement_exclusions AS
SELECT
  ex.engagement_id,
  ex.item_type,
  ex.item_id,
  CASE
    WHEN ex.item_type = 'risk'      THEN r.title
    WHEN ex.item_type = 'procedure' THEN LEFT(p.body, 80) || '...'
  END                     AS item_description,
  CASE
    WHEN ex.item_type = 'risk'      THEN r.area_code
    WHEN ex.item_type = 'procedure' THEN p.area_code
  END                     AS area_code,
  ex.rationale,
  ex.excluded_by,
  ex.excluded_at
FROM engagement_exclusions ex
LEFT JOIN library_risks r      ON ex.item_type = 'risk'      AND ex.item_id = r.id
LEFT JOIN library_procedures p ON ex.item_type = 'procedure' AND ex.item_id = p.id
ORDER BY ex.engagement_id, ex.item_type, ex.item_id;

-- ============================================================================
-- PART 4: PROMPT VERSION UPDATE
-- ============================================================================

INSERT INTO prompt_versions (route, version, prompt_text)
VALUES (
  'library_migration',
  3,
  $$015 assertion-driven migration applied. Schema: inherent_risk_factors, risk_classification, significant added to library_risks; responds_to added to library_procedures. Engagement-level tables: engagement_risk_overrides (classification changes), engagement_exclusions (deselections), engagement_custom_risks and engagement_custom_procedures (practitioner additions). ISA 540 overlay: isa540_overlay maps 23 estimate-related risks across 13 areas to triggered EST procedures with complexity classification. All 18 areas migrated to ISA 315R-compliant format.$$
)
ON CONFLICT (route) DO UPDATE SET
  version     = EXCLUDED.version,
  prompt_text = EXCLUDED.prompt_text;

-- ============================================================================
-- PART 5: POST-MIGRATION VERIFICATION
-- ============================================================================

-- Count totals — expected: 18 areas, ~94 risks, ~146 procedures
SELECT 'Areas' AS entity,  COUNT(*) AS total FROM library_areas
UNION ALL
SELECT 'Risks',            COUNT(*)           FROM library_risks
UNION ALL
SELECT 'Procedures',       COUNT(*)           FROM library_procedures;

-- Check for uncovered risks (should return 0 rows)
SELECT 'UNCOVERED RISK' AS issue, id, area_code, title
FROM v_uncovered_risks;

-- Check ISA 330.21 compliance — significant risks without D-type (should return 0 rows)
SELECT 'ISA 330.21 GAP' AS issue, id, area_code, title
FROM v_significant_risk_gaps;

-- Check for orphan procedures (should return 0 rows)
SELECT 'ORPHAN PROCEDURE' AS issue, id, area_code, ptype
FROM v_orphan_procedures;

-- Area summary
SELECT * FROM v_area_summary;

-- ISA 540 overlay summary — estimate-related risks by area
SELECT * FROM v_isa540_area_summary;

-- EST procedure demand — which EST procedures are most frequently triggered
SELECT * FROM v_isa540_est_procedure_demand;

COMMIT;
-- ============================================================================
-- 016_engagement_planning.sql
-- Lirva: Engagement Planning & Project Management Module
-- Author: Adegoke Ayoola ACA · December 2026
-- Source: Audit Project Management Portal whiteboard design
--
-- Purpose: Add the engagement planning layer that sits above the methodology
--          library. This turns Lirva from a risk/procedure library into a
--          full engagement management platform with:
--            - Client entities and stakeholder registers
--            - Engagement records linked to audit templates
--            - Backward scheduling from the report date
--            - Review sprints with calendar integration hooks
--            - Phase gates that enforce audit workflow discipline
--            - Review points that block sprint closure
--            - An immutable audit log for regulatory inspections
--            - Portfolio dashboard views
--
-- Relationship to 015: The existing engagement_risk_overrides,
--   engagement_exclusions, engagement_custom_risks and
--   engagement_custom_procedures tables reference engagement_id INTEGER.
--   This migration creates the engagements table and adds foreign keys
--   to connect them.
--
-- Convention: Dollar-quoting ($$...$$) for longer text, UPSERT-safe
--             seed data, consistent with 015.
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: CORE TABLES
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1.1 Entities (clients)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS entities (
  id                SERIAL PRIMARY KEY,
  name              TEXT NOT NULL,
  entity_type       TEXT NOT NULL CHECK (entity_type IN (
    'Company', 'LLP', 'Partnership', 'Sole trader',
    'Fund', 'LP', 'Trust', 'Charity', 'Other'
  )),
  jurisdiction      TEXT,                    -- e.g. 'Jersey', 'England & Wales'
  regulator         TEXT,                    -- e.g. 'JFSC', 'FCA', 'Charity Commission'
  year_end_month    INTEGER CHECK (year_end_month BETWEEN 1 AND 12),
  year_end_day      INTEGER CHECK (year_end_day BETWEEN 1 AND 31),
  group_parent_id   INTEGER REFERENCES entities (id),
  notes             TEXT,
  created_by        TEXT NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE entities IS
  'Client entities. Each entity may have multiple engagements across years.';

-- ---------------------------------------------------------------------------
-- 1.2 Stakeholders
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stakeholders (
  id                SERIAL PRIMARY KEY,
  name              TEXT NOT NULL,
  email             TEXT,                    -- Microsoft 365 email for calendar sync
  role              TEXT NOT NULL CHECK (role IN (
    'Partner', 'Director', 'Manager', 'Senior', 'Staff',
    'EQCR', 'Client contact', 'Other'
  )),
  side              TEXT NOT NULL DEFAULT 'Firm' CHECK (side IN ('Firm', 'Client')),
  active            BOOLEAN NOT NULL DEFAULT true,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE stakeholders IS
  'People involved in engagements — firm-side audit team and client contacts.';

-- ---------------------------------------------------------------------------
-- 1.3 Audit templates
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS audit_templates (
  id                SERIAL PRIMARY KEY,
  name              TEXT NOT NULL UNIQUE,
  audit_type        TEXT NOT NULL CHECK (audit_type IN (
    'Statutory', 'PE fund', 'Group', 'AUP', 'Review', 'Other'
  )),
  description       TEXT,
  default_sprint_pattern TEXT,
  created_by        TEXT NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE audit_templates IS
  'Engagement templates. Each defines locked phases and date rules '
  'for a type of audit engagement.';

-- ---------------------------------------------------------------------------
-- 1.4 Date rules (per template)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS date_rules (
  id                SERIAL PRIMARY KEY,
  template_id       INTEGER NOT NULL REFERENCES audit_templates (id),
  milestone         TEXT NOT NULL,
  working_days_before_report INTEGER,
  source            TEXT NOT NULL DEFAULT 'calculated' CHECK (source IN (
    'calculated', 'form'
  )),
  enforcement       TEXT NOT NULL DEFAULT 'warn' CHECK (enforcement IN (
    'warn', 'block'
  )),
  min_days_before_report INTEGER,
  sort              INTEGER NOT NULL DEFAULT 0,
  UNIQUE (template_id, milestone)
);

COMMENT ON TABLE date_rules IS
  'Backward scheduling rules. Each milestone is expressed as working days '
  'before the report date.';

-- ---------------------------------------------------------------------------
-- 1.5 Engagements
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagements (
  id                SERIAL PRIMARY KEY,
  entity_id         INTEGER NOT NULL REFERENCES entities (id),
  template_id       INTEGER NOT NULL REFERENCES audit_templates (id),
  name              TEXT NOT NULL,
  period_end        DATE NOT NULL,

  start_date        DATE,
  clearance_date    DATE,
  report_date       DATE NOT NULL,

  status            TEXT NOT NULL DEFAULT 'Setup' CHECK (status IN (
    'Setup', 'Planning', 'Fieldwork', 'Review', 'Completion', 'Signed off', 'Archived'
  )),

  created_by        TEXT NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_engagements_entity
  ON engagements (entity_id);

CREATE INDEX IF NOT EXISTS idx_engagements_status
  ON engagements (status);

COMMENT ON TABLE engagements IS
  'Audit engagements. Each represents one audit of one entity for one period.';

-- ---------------------------------------------------------------------------
-- 1.6 Engagement stakeholders (many-to-many)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_stakeholders (
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  stakeholder_id    INTEGER NOT NULL REFERENCES stakeholders (id),
  engagement_role   TEXT NOT NULL CHECK (engagement_role IN (
    'Engagement partner', 'Engagement manager', 'Senior',
    'Staff', 'EQCR', 'Client contact', 'Other'
  )),
  PRIMARY KEY (engagement_id, stakeholder_id)
);

-- ---------------------------------------------------------------------------
-- 1.7 Phases (per engagement)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS phases (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  name              TEXT NOT NULL,
  planned_start     DATE,
  planned_end       DATE,
  actual_start      DATE,
  actual_end        DATE,
  gate_condition    TEXT,
  is_core           BOOLEAN NOT NULL DEFAULT true,
  sort              INTEGER NOT NULL DEFAULT 0,
  status            TEXT NOT NULL DEFAULT 'Not started' CHECK (status IN (
    'Not started', 'In progress', 'Blocked', 'Closed'
  )),
  UNIQUE (engagement_id, name)
);

CREATE INDEX IF NOT EXISTS idx_phases_engagement
  ON phases (engagement_id);

COMMENT ON TABLE phases IS
  'Engagement phases. Core phases come from the template and cannot be removed.';

-- ---------------------------------------------------------------------------
-- 1.8 Review sprints
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS review_sprints (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  phase_id          INTEGER REFERENCES phases (id),
  sprint_name       TEXT NOT NULL,
  start_date        DATE NOT NULL,
  end_date          DATE NOT NULL,
  status            TEXT NOT NULL DEFAULT 'Open' CHECK (status IN (
    'Open', 'In progress', 'Closed'
  )),

  outlook_event_id  TEXT,
  ics_generated     BOOLEAN NOT NULL DEFAULT false,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (end_date >= start_date)
);

CREATE INDEX IF NOT EXISTS idx_sprints_engagement
  ON review_sprints (engagement_id);

COMMENT ON TABLE review_sprints IS
  'Review sprints that block reviewer time.';

-- ---------------------------------------------------------------------------
-- 1.9 Sprint reviewers (many-to-many)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sprint_reviewers (
  sprint_id         INTEGER NOT NULL REFERENCES review_sprints (id),
  stakeholder_id    INTEGER NOT NULL REFERENCES stakeholders (id),
  PRIMARY KEY (sprint_id, stakeholder_id)
);

-- ---------------------------------------------------------------------------
-- 1.10 Audit areas / workpapers (engagement-level)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_areas (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,
  phase_id          INTEGER REFERENCES phases (id),
  risk_level        TEXT CHECK (risk_level IN ('Higher', 'Lower', 'Not assessed')),
  preparer_id       INTEGER REFERENCES stakeholders (id),
  reviewer_id       INTEGER REFERENCES stakeholders (id),
  status            TEXT NOT NULL DEFAULT 'Not started' CHECK (status IN (
    'Not started', 'In progress', 'Prepared', 'Under review',
    'Review points raised', 'Cleared', 'Signed off'
  )),
  due_date          DATE,
  preparer_sign_off TIMESTAMPTZ,
  reviewer_sign_off TIMESTAMPTZ,
  notes             TEXT,
  UNIQUE (engagement_id, area_code)
);

CREATE INDEX IF NOT EXISTS idx_enga_engagement
  ON engagement_areas (engagement_id);

COMMENT ON TABLE engagement_areas IS
  'Per-engagement audit area assignments.';

-- ---------------------------------------------------------------------------
-- 1.11 Review points
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS review_points (
  id                SERIAL PRIMARY KEY,
  sprint_id         INTEGER REFERENCES review_sprints (id),
  engagement_area_id INTEGER REFERENCES engagement_areas (id),
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  description       TEXT NOT NULL,
  raised_by         INTEGER REFERENCES stakeholders (id),
  raised_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  cleared_by        INTEGER REFERENCES stakeholders (id),
  cleared_at        TIMESTAMPTZ,
  status            TEXT NOT NULL DEFAULT 'Open' CHECK (status IN (
    'Open', 'Cleared'
  )),
  priority          TEXT DEFAULT 'Normal' CHECK (priority IN (
    'Low', 'Normal', 'High', 'Critical'
  ))
);

CREATE INDEX IF NOT EXISTS idx_rp_sprint
  ON review_points (sprint_id);

CREATE INDEX IF NOT EXISTS idx_rp_engagement
  ON review_points (engagement_id);

COMMENT ON TABLE review_points IS
  'Review points raised during review sprints.';


-- ============================================================================
-- PART 2: IMMUTABLE AUDIT LOG
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_log (
  id                BIGSERIAL PRIMARY KEY,
  table_name        TEXT NOT NULL,
  record_id         TEXT NOT NULL,
  action            TEXT NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
  changed_by        TEXT,
  changed_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  old_values        JSONB,
  new_values        JSONB
);

CREATE INDEX IF NOT EXISTS idx_audit_log_table
  ON audit_log (table_name, record_id);

CREATE INDEX IF NOT EXISTS idx_audit_log_time
  ON audit_log (changed_at);

COMMENT ON TABLE audit_log IS
  'Immutable audit trail.';

-- Prevent any modification of audit log records
CREATE OR REPLACE FUNCTION fn_audit_log_immutable()
RETURNS TRIGGER AS $$
BEGIN
  RAISE EXCEPTION 'Audit log records cannot be modified or deleted';
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_audit_log_immutable ON audit_log;
CREATE TRIGGER trg_audit_log_immutable
  BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW
  EXECUTE FUNCTION fn_audit_log_immutable();

-- Generic audit logging function
CREATE OR REPLACE FUNCTION fn_log_change()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO audit_log (table_name, record_id, action, changed_by, new_values)
    VALUES (TG_TABLE_NAME, NEW.id::TEXT,
            'INSERT',
            COALESCE(current_setting('app.current_user', true), 'system'),
            to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO audit_log (table_name, record_id, action, changed_by, old_values, new_values)
    VALUES (TG_TABLE_NAME, NEW.id::TEXT,
            'UPDATE',
            COALESCE(current_setting('app.current_user', true), 'system'),
            to_jsonb(OLD), to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO audit_log (table_name, record_id, action, changed_by, old_values)
    VALUES (TG_TABLE_NAME, OLD.id::TEXT,
            'DELETE',
            COALESCE(current_setting('app.current_user', true), 'system'),
            to_jsonb(OLD));
    RETURN OLD;
  END IF;
END;
$$ LANGUAGE plpgsql;

-- Attach audit triggers to all key tables
DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'entities', 'engagements', 'phases', 'review_sprints',
    'review_points', 'engagement_areas', 'engagement_stakeholders',
    'engagement_risk_overrides', 'engagement_exclusions',
    'engagement_custom_risks', 'engagement_custom_procedures'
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
-- PART 3: GATE ENFORCEMENT FUNCTIONS
-- ============================================================================

CREATE OR REPLACE FUNCTION fn_sprint_close_gate()
RETURNS TRIGGER AS $$
DECLARE
  open_count INTEGER;
BEGIN
  IF NEW.status = 'Closed' AND (OLD.status IS NULL OR OLD.status != 'Closed') THEN
    SELECT COUNT(*) INTO open_count
    FROM review_points
    WHERE sprint_id = NEW.id AND status = 'Open';

    IF open_count > 0 THEN
      RAISE EXCEPTION 'Cannot close sprint % — % open review point(s) remain',
        NEW.sprint_name, open_count;
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_sprint_close_gate ON review_sprints;
CREATE TRIGGER trg_sprint_close_gate
  BEFORE UPDATE ON review_sprints
  FOR EACH ROW
  EXECUTE FUNCTION fn_sprint_close_gate();

CREATE OR REPLACE FUNCTION fn_completion_gate()
RETURNS TRIGGER AS $$
DECLARE
  eqcr_status TEXT;
BEGIN
  IF NEW.status = 'Signed off' AND (OLD.status IS NULL OR OLD.status != 'Signed off') THEN
    SELECT p.status INTO eqcr_status
    FROM phases p
    WHERE p.engagement_id = NEW.id AND LOWER(p.name) LIKE '%eqcr%'
    LIMIT 1;

    IF eqcr_status IS NOT NULL AND eqcr_status != 'Closed' THEN
      RAISE EXCEPTION 'Cannot sign off engagement % — EQCR phase is not closed', NEW.name;
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_completion_gate ON engagements;
CREATE TRIGGER trg_completion_gate
  BEFORE UPDATE ON engagements
  FOR EACH ROW
  EXECUTE FUNCTION fn_completion_gate();

CREATE OR REPLACE FUNCTION fn_core_phase_protection()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'DELETE' AND OLD.is_core THEN
    RAISE EXCEPTION 'Cannot delete core phase "%" — it is locked by the template', OLD.name;
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.is_core AND NEW.name != OLD.name THEN
    RAISE EXCEPTION 'Cannot rename core phase "%" — it is locked by the template', OLD.name;
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_core_phase_protection ON phases;
CREATE TRIGGER trg_core_phase_protection
  BEFORE UPDATE OR DELETE ON phases
  FOR EACH ROW
  EXECUTE FUNCTION fn_core_phase_protection();


-- ============================================================================
-- PART 4: BACKWARD SCHEDULING — DATE ENGINE
-- ============================================================================

CREATE OR REPLACE FUNCTION fn_subtract_working_days(
  p_from DATE,
  p_days INTEGER
)
RETURNS DATE AS $$
DECLARE
  result DATE := p_from;
  remaining INTEGER := p_days;
BEGIN
  WHILE remaining > 0 LOOP
    result := result - INTERVAL '1 day';
    IF EXTRACT(DOW FROM result) NOT IN (0, 6) THEN
      remaining := remaining - 1;
    END IF;
  END LOOP;
  RETURN result;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

CREATE OR REPLACE FUNCTION fn_calculate_milestones(
  p_engagement_id INTEGER
)
RETURNS TABLE (
  milestone         TEXT,
  calculated_date   DATE,
  source            TEXT,
  enforcement       TEXT,
  min_gap_met       BOOLEAN
) AS $$
DECLARE
  v_report_date     DATE;
  v_start_date      DATE;
  v_clearance_date  DATE;
  v_template_id     INTEGER;
BEGIN
  SELECT e.report_date, e.start_date, e.clearance_date, e.template_id
  INTO v_report_date, v_start_date, v_clearance_date, v_template_id
  FROM engagements e
  WHERE e.id = p_engagement_id;

  IF v_report_date IS NULL THEN
    RAISE EXCEPTION 'Engagement % not found or has no report date', p_engagement_id;
  END IF;

  RETURN QUERY
  SELECT
    dr.milestone,
    CASE
      WHEN dr.source = 'form' AND LOWER(dr.milestone) LIKE '%start%' THEN v_start_date
      WHEN dr.source = 'form' AND LOWER(dr.milestone) LIKE '%clearance%' THEN v_clearance_date
      WHEN dr.working_days_before_report IS NOT NULL THEN
        fn_subtract_working_days(v_report_date, dr.working_days_before_report)
      ELSE NULL
    END AS calculated_date,
    dr.source,
    dr.enforcement,
    CASE
      WHEN dr.min_days_before_report IS NOT NULL THEN
        CASE
          WHEN dr.source = 'form' AND LOWER(dr.milestone) LIKE '%clearance%' THEN
            (v_report_date - v_clearance_date) >= dr.min_days_before_report
          ELSE true
        END
      ELSE true
    END AS min_gap_met
  FROM date_rules dr
  WHERE dr.template_id = v_template_id
  ORDER BY dr.sort;
END;
$$ LANGUAGE plpgsql STABLE;

CREATE OR REPLACE FUNCTION fn_populate_phases(
  p_engagement_id INTEGER
)
RETURNS INTEGER AS $$
DECLARE
  v_template_id INTEGER;
  v_count INTEGER := 0;
  v_milestones RECORD;
  v_prev_date DATE;
  v_phase_names TEXT[] := ARRAY[
    'Planning', 'Interim fieldwork', 'Final fieldwork',
    'Review sprints', 'Manager review', 'EQCR', 'Completion'
  ];
  v_phase TEXT;
  v_sort INTEGER := 0;
BEGIN
  SELECT template_id INTO v_template_id
  FROM engagements WHERE id = p_engagement_id;

  FOREACH v_phase IN ARRAY v_phase_names LOOP
    v_sort := v_sort + 10;
    INSERT INTO phases (engagement_id, name, is_core, sort, status)
    VALUES (p_engagement_id, v_phase, true, v_sort, 'Not started')
    ON CONFLICT (engagement_id, name) DO NOTHING;
    GET DIAGNOSTICS v_count = ROW_COUNT;
  END LOOP;

  UPDATE phases SET
    planned_start = m.calculated_date,
    planned_end = (
      SELECT calculated_date FROM fn_calculate_milestones(p_engagement_id)
      WHERE LOWER(milestone) LIKE '%planning%'
      LIMIT 1
    )
  FROM fn_calculate_milestones(p_engagement_id) m
  WHERE phases.engagement_id = p_engagement_id
    AND phases.name = 'Planning'
    AND LOWER(m.milestone) LIKE '%start%';

  UPDATE phases SET
    planned_start = (
      SELECT calculated_date FROM fn_calculate_milestones(p_engagement_id)
      WHERE LOWER(milestone) LIKE '%start%'
      LIMIT 1
    ),
    planned_end = m.calculated_date
  FROM fn_calculate_milestones(p_engagement_id) m
  WHERE phases.engagement_id = p_engagement_id
    AND phases.name = 'Final fieldwork'
    AND LOWER(m.milestone) LIKE '%fieldwork end%';

  UPDATE phases SET
    planned_end = m.calculated_date
  FROM fn_calculate_milestones(p_engagement_id) m
  WHERE phases.engagement_id = p_engagement_id
    AND phases.name = 'Manager review'
    AND LOWER(m.milestone) LIKE '%manager%';

  UPDATE phases SET
    planned_end = m.calculated_date
  FROM fn_calculate_milestones(p_engagement_id) m
  WHERE phases.engagement_id = p_engagement_id
    AND phases.name = 'EQCR'
    AND LOWER(m.milestone) LIKE '%eqcr%';

  UPDATE phases SET
    planned_start = (
      SELECT calculated_date FROM fn_calculate_milestones(p_engagement_id)
      WHERE LOWER(milestone) LIKE '%clearance%'
      LIMIT 1
    ),
    planned_end = (SELECT report_date FROM engagements WHERE id = p_engagement_id)
  WHERE phases.engagement_id = p_engagement_id
    AND phases.name = 'Completion';

  RETURN v_sort / 10;
END;
$$ LANGUAGE plpgsql;


-- ============================================================================
-- PART 5: SEED DATA — STATUTORY AUDIT TEMPLATE
-- ============================================================================

INSERT INTO audit_templates (name, audit_type, description, default_sprint_pattern, created_by)
VALUES
  ('Statutory audit', 'Statutory',
   'Standard statutory audit template with seven core phases. '
   'All dates calculated backward from the report date.',
   'end_of_phase,weekly_fieldwork', 'system'),
  ('PE fund audit', 'PE fund',
   'Private equity fund audit template. Includes NAV testing phase.',
   'end_of_phase,weekly_fieldwork', 'system'),
  ('Group audit', 'Group',
   'Group audit template with component instructions phase.',
   'end_of_phase,weekly_fieldwork', 'system'),
  ('Agreed-upon procedures', 'AUP',
   'AUP engagement template — simplified phases, no EQCR by default.',
   'end_of_phase', 'system')
ON CONFLICT (name) DO UPDATE SET
  audit_type = EXCLUDED.audit_type,
  description = EXCLUDED.description,
  default_sprint_pattern = EXCLUDED.default_sprint_pattern;

INSERT INTO date_rules (template_id, milestone, working_days_before_report, source, enforcement, min_days_before_report, sort)
SELECT
  t.id, v.milestone, v.wd, v.src, v.enf, v.min_gap, v.srt
FROM audit_templates t
CROSS JOIN (VALUES
  ('Planning complete',    45,   'calculated', 'warn',  NULL, 10),
  ('Fieldwork start',      NULL, 'form',       'warn',  NULL, 20),
  ('Fieldwork end',        20,   'calculated', 'warn',  NULL, 30),
  ('Manager review done',  12,   'calculated', 'warn',  NULL, 40),
  ('EQCR done',            5,    'calculated', 'warn',  NULL, 50),
  ('Clearance',            NULL, 'form',       'block', 2,    60),
  ('Report date',          0,    'calculated', 'block', NULL, 70)
) AS v(milestone, wd, src, enf, min_gap, srt)
WHERE t.name = 'Statutory audit'
ON CONFLICT (template_id, milestone) DO UPDATE SET
  working_days_before_report = EXCLUDED.working_days_before_report,
  source = EXCLUDED.source,
  enforcement = EXCLUDED.enforcement,
  min_days_before_report = EXCLUDED.min_days_before_report,
  sort = EXCLUDED.sort;


-- ============================================================================
-- PART 6: CONNECT TO 015 — ADD FOREIGN KEYS
-- ============================================================================

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints
    WHERE constraint_name = 'fk_ero_engagement'
  ) THEN
    ALTER TABLE engagement_risk_overrides
      ADD CONSTRAINT fk_ero_engagement
      FOREIGN KEY (engagement_id) REFERENCES engagements (id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints
    WHERE constraint_name = 'fk_exc_engagement'
  ) THEN
    ALTER TABLE engagement_exclusions
      ADD CONSTRAINT fk_exc_engagement
      FOREIGN KEY (engagement_id) REFERENCES engagements (id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints
    WHERE constraint_name = 'fk_ecr_engagement'
  ) THEN
    ALTER TABLE engagement_custom_risks
      ADD CONSTRAINT fk_ecr_engagement
      FOREIGN KEY (engagement_id) REFERENCES engagements (id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.table_constraints
    WHERE constraint_name = 'fk_ecp_engagement'
  ) THEN
    ALTER TABLE engagement_custom_procedures
      ADD CONSTRAINT fk_ecp_engagement
      FOREIGN KEY (engagement_id) REFERENCES engagements (id);
  END IF;
END;
$$;


-- ============================================================================
-- PART 7: PORTFOLIO & DASHBOARD VIEWS
-- ============================================================================

CREATE OR REPLACE VIEW v_engagement_timeline AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  ent.name AS entity_name,
  e.status,
  e.report_date,
  m.*
FROM engagements e
JOIN entities ent ON ent.id = e.entity_id
CROSS JOIN LATERAL fn_calculate_milestones(e.id) m
ORDER BY e.report_date, m.calculated_date;

CREATE OR REPLACE VIEW v_days_to_report AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  ent.name AS entity_name,
  e.status,
  e.report_date,
  e.report_date - CURRENT_DATE AS calendar_days_remaining,
  (e.report_date - CURRENT_DATE)
    - 2 * ((e.report_date - CURRENT_DATE) / 7)
    AS approx_working_days_remaining
FROM engagements e
JOIN entities ent ON ent.id = e.entity_id
WHERE e.status NOT IN ('Signed off', 'Archived')
ORDER BY e.report_date;

CREATE OR REPLACE VIEW v_review_backlog AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  COUNT(rp.id) FILTER (WHERE rp.status = 'Open') AS open_points,
  COUNT(rp.id) FILTER (WHERE rp.status = 'Cleared') AS cleared_points,
  COUNT(rp.id) AS total_points,
  COUNT(DISTINCT rs.id) FILTER (WHERE rs.status = 'Open') AS open_sprints
FROM engagements e
LEFT JOIN review_sprints rs ON rs.engagement_id = e.id
LEFT JOIN review_points rp ON rp.sprint_id = rs.id
WHERE e.status NOT IN ('Signed off', 'Archived')
GROUP BY e.id, e.name
ORDER BY open_points DESC;

CREATE OR REPLACE VIEW v_workload AS
SELECT
  s.id AS stakeholder_id,
  s.name AS stakeholder_name,
  s.role,
  COUNT(DISTINCT ea.engagement_id) AS active_engagements,
  COUNT(ea.id) FILTER (WHERE ea.status NOT IN ('Signed off', 'Cleared')) AS open_areas,
  COUNT(rp.id) FILTER (WHERE rp.status = 'Open' AND rp.raised_by = s.id) AS points_raised,
  COUNT(sr.sprint_id) FILTER (WHERE rs.status = 'Open') AS upcoming_sprints
FROM stakeholders s
LEFT JOIN engagement_areas ea ON ea.preparer_id = s.id OR ea.reviewer_id = s.id
LEFT JOIN engagements eng ON eng.id = ea.engagement_id
  AND eng.status NOT IN ('Signed off', 'Archived')
LEFT JOIN review_points rp ON rp.raised_by = s.id
LEFT JOIN sprint_reviewers sr ON sr.stakeholder_id = s.id
LEFT JOIN review_sprints rs ON rs.id = sr.sprint_id
  AND rs.status = 'Open'
WHERE s.active = true AND s.side = 'Firm'
GROUP BY s.id, s.name, s.role
ORDER BY open_areas DESC;

CREATE OR REPLACE VIEW v_engagement_progress AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  e.status AS engagement_status,
  e.report_date,
  COUNT(ea.id) AS total_areas,
  COUNT(ea.id) FILTER (WHERE ea.status = 'Signed off') AS signed_off_areas,
  COUNT(ea.id) FILTER (WHERE ea.status IN ('Not started')) AS not_started_areas,
  ROUND(
    100.0 * COUNT(ea.id) FILTER (WHERE ea.status = 'Signed off')
    / NULLIF(COUNT(ea.id), 0), 1
  ) AS completion_pct
FROM engagements e
LEFT JOIN engagement_areas ea ON ea.engagement_id = e.id
WHERE e.status NOT IN ('Archived')
GROUP BY e.id, e.name, e.status, e.report_date
ORDER BY e.report_date;


-- ============================================================================
-- PART 8: .ICS CALENDAR FILE GENERATION
-- ============================================================================

CREATE OR REPLACE FUNCTION fn_generate_ics(
  p_sprint_id INTEGER
)
RETURNS TEXT AS $$
DECLARE
  v_sprint RECORD;
  v_reviewers TEXT;
  v_uid TEXT;
BEGIN
  SELECT rs.*, e.name AS engagement_name
  INTO v_sprint
  FROM review_sprints rs
  JOIN engagements e ON e.id = rs.engagement_id
  WHERE rs.id = p_sprint_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sprint % not found', p_sprint_id;
  END IF;

  SELECT string_agg(s.name || ' <' || COALESCE(s.email, 'no-email') || '>', ', ')
  INTO v_reviewers
  FROM sprint_reviewers sr
  JOIN stakeholders s ON s.id = sr.stakeholder_id
  WHERE sr.sprint_id = p_sprint_id;

  v_uid := 'lirva-sprint-' || p_sprint_id || '@lirva.io';

  RETURN
    'BEGIN:VCALENDAR' || E'\r\n' ||
    'VERSION:2.0' || E'\r\n' ||
    'PRODID:-//Lirva//Audit Sprint//EN' || E'\r\n' ||
    'BEGIN:VEVENT' || E'\r\n' ||
    'UID:' || v_uid || E'\r\n' ||
    'DTSTART;VALUE=DATE:' || TO_CHAR(v_sprint.start_date, 'YYYYMMDD') || E'\r\n' ||
    'DTEND;VALUE=DATE:' || TO_CHAR(v_sprint.end_date + 1, 'YYYYMMDD') || E'\r\n' ||
    'SUMMARY:' || v_sprint.sprint_name || ' — ' || v_sprint.engagement_name || E'\r\n' ||
    'DESCRIPTION:Review sprint for ' || v_sprint.engagement_name ||
      COALESCE(E'\nReviewers: ' || v_reviewers, '') || E'\r\n' ||
    'STATUS:CONFIRMED' || E'\r\n' ||
    'TRANSP:OPAQUE' || E'\r\n' ||
    'END:VEVENT' || E'\r\n' ||
    'END:VCALENDAR';
END;
$$ LANGUAGE plpgsql STABLE;


-- ============================================================================
-- PART 9: PROMPT VERSION
-- ============================================================================

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'prompt_versions') THEN
    INSERT INTO prompt_versions (route, version, prompt_text)
    VALUES (
      '016_engagement_planning',
      16,
      'Engagement planning module: entities, stakeholders, audit templates, '
      'engagements, backward scheduling date engine, phases with gate enforcement, '
      'review sprints with .ics generation, review points, audit areas, '
      'immutable audit log, and portfolio dashboard views.'
    )
    ON CONFLICT (route) DO NOTHING;
  END IF;
END;
$$;


-- ============================================================================
-- PART 10: VERIFICATION
-- ============================================================================

SELECT 'entities' AS table_name, COUNT(*) AS rows FROM entities
UNION ALL SELECT 'stakeholders', COUNT(*) FROM stakeholders
UNION ALL SELECT 'audit_templates', COUNT(*) FROM audit_templates
UNION ALL SELECT 'date_rules', COUNT(*) FROM date_rules
UNION ALL SELECT 'engagements', COUNT(*) FROM engagements
UNION ALL SELECT 'phases', COUNT(*) FROM phases
UNION ALL SELECT 'review_sprints', COUNT(*) FROM review_sprints
UNION ALL SELECT 'review_points', COUNT(*) FROM review_points
UNION ALL SELECT 'engagement_areas', COUNT(*) FROM engagement_areas
UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log
ORDER BY table_name;

SELECT proname AS function_name
FROM pg_proc
WHERE proname IN (
  'fn_sprint_close_gate', 'fn_completion_gate', 'fn_core_phase_protection',
  'fn_subtract_working_days', 'fn_calculate_milestones',
  'fn_populate_phases', 'fn_generate_ics',
  'fn_log_change', 'fn_audit_log_immutable'
)
ORDER BY proname;

SELECT tgname AS trigger_name, relname AS table_name
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
WHERE tgname LIKE 'trg_%'
ORDER BY relname, tgname;

SELECT tc.constraint_name, tc.table_name, kcu.column_name,
       ccu.table_name AS references_table
FROM information_schema.table_constraints tc
JOIN information_schema.key_column_usage kcu
  ON kcu.constraint_name = tc.constraint_name
JOIN information_schema.constraint_column_usage ccu
  ON ccu.constraint_name = tc.constraint_name
WHERE tc.constraint_type = 'FOREIGN KEY'
  AND ccu.table_name = 'engagements'
ORDER BY tc.table_name;

COMMIT;
-- ============================================================================
-- 017_rls_policies.sql
-- Lirva: Row-Level Security Policies for Supabase
-- Author: Adegoke Ayoola ACA · December 2026
--
-- Purpose: Enable RLS on all 016 tables and define policies that restrict
--          access based on Supabase Auth user IDs. Firm members (authenticated
--          users) can read/write engagement data for their firm. The audit_log
--          is append-only for triggers and read-only for users.
--
-- Auth model:
--   - Supabase Auth provides auth.uid() as the user's UUID
--   - A firm_members table maps auth UUIDs to stakeholder IDs
--   - Policies check firm membership via firm_members
--   - Service role (triggers) bypasses RLS for audit logging
--
-- Run this AFTER 016_engagement_planning.sql in the Supabase SQL editor.
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: FIRM MEMBERSHIP TABLE
-- Maps Supabase Auth users to firm-level access
-- ============================================================================

CREATE TABLE IF NOT EXISTS firm_members (
  id              SERIAL PRIMARY KEY,
  user_id         UUID NOT NULL UNIQUE REFERENCES auth.users (id) ON DELETE CASCADE,
  stakeholder_id  INTEGER REFERENCES stakeholders (id),
  firm_role       TEXT NOT NULL DEFAULT 'member' CHECK (firm_role IN (
    'admin', 'partner', 'manager', 'member'
  )),
  active          BOOLEAN NOT NULL DEFAULT true,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_firm_members_user ON firm_members (user_id);

COMMENT ON TABLE firm_members IS
  'Maps Supabase Auth user UUIDs to firm stakeholders and roles. '
  'RLS policies use this to scope access.';

-- Helper function: check if current user is an active firm member
CREATE OR REPLACE FUNCTION is_firm_member()
RETURNS BOOLEAN AS $$
  SELECT EXISTS (
    SELECT 1 FROM firm_members
    WHERE user_id = auth.uid() AND active = true
  );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Helper function: get current user's firm role
CREATE OR REPLACE FUNCTION current_firm_role()
RETURNS TEXT AS $$
  SELECT firm_role FROM firm_members
  WHERE user_id = auth.uid() AND active = true
  LIMIT 1;
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Helper function: get current user's stakeholder_id
CREATE OR REPLACE FUNCTION current_stakeholder_id()
RETURNS INTEGER AS $$
  SELECT stakeholder_id FROM firm_members
  WHERE user_id = auth.uid() AND active = true
  LIMIT 1;
$$ LANGUAGE sql SECURITY DEFINER STABLE;


-- ============================================================================
-- PART 2: ENABLE RLS ON ALL TABLES
-- ============================================================================

ALTER TABLE entities                    ENABLE ROW LEVEL SECURITY;
ALTER TABLE stakeholders                ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_templates             ENABLE ROW LEVEL SECURITY;
ALTER TABLE date_rules                  ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagements                 ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_stakeholders     ENABLE ROW LEVEL SECURITY;
ALTER TABLE phases                      ENABLE ROW LEVEL SECURITY;
ALTER TABLE review_sprints              ENABLE ROW LEVEL SECURITY;
ALTER TABLE sprint_reviewers            ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_areas            ENABLE ROW LEVEL SECURITY;
ALTER TABLE review_points               ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log                   ENABLE ROW LEVEL SECURITY;
ALTER TABLE firm_members                ENABLE ROW LEVEL SECURITY;

-- Also the 015 tables
ALTER TABLE engagement_risk_overrides   ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_exclusions       ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_custom_risks     ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_custom_procedures ENABLE ROW LEVEL SECURITY;


-- ============================================================================
-- PART 3: RLS POLICIES
-- Pattern: authenticated firm members get full CRUD on engagement data.
-- Admin/partner roles get additional management capabilities.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 3.1 firm_members — only admins can manage, everyone reads their own
-- ---------------------------------------------------------------------------
CREATE POLICY "Users can read own firm membership"
  ON firm_members FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

CREATE POLICY "Admins can manage firm members"
  ON firm_members FOR ALL
  TO authenticated
  USING (current_firm_role() = 'admin')
  WITH CHECK (current_firm_role() = 'admin');

-- ---------------------------------------------------------------------------
-- 3.2 entities — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read entities"
  ON entities FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can create entities"
  ON entities FOR INSERT
  TO authenticated
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can update entities"
  ON entities FOR UPDATE
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- Only admins/partners can delete entities
CREATE POLICY "Partners can delete entities"
  ON entities FOR DELETE
  TO authenticated
  USING (current_firm_role() IN ('admin', 'partner'));

-- ---------------------------------------------------------------------------
-- 3.3 stakeholders — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read stakeholders"
  ON stakeholders FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can create stakeholders"
  ON stakeholders FOR INSERT
  TO authenticated
  WITH CHECK (is_firm_member());

CREATE POLICY "Managers+ can update stakeholders"
  ON stakeholders FOR UPDATE
  TO authenticated
  USING (current_firm_role() IN ('admin', 'partner', 'manager'))
  WITH CHECK (current_firm_role() IN ('admin', 'partner', 'manager'));

-- ---------------------------------------------------------------------------
-- 3.4 audit_templates — everyone reads, admins/partners manage
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read templates"
  ON audit_templates FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Partners can manage templates"
  ON audit_templates FOR ALL
  TO authenticated
  USING (current_firm_role() IN ('admin', 'partner'))
  WITH CHECK (current_firm_role() IN ('admin', 'partner'));

-- ---------------------------------------------------------------------------
-- 3.5 date_rules — everyone reads, admins/partners manage
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read date rules"
  ON date_rules FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Partners can manage date rules"
  ON date_rules FOR ALL
  TO authenticated
  USING (current_firm_role() IN ('admin', 'partner'))
  WITH CHECK (current_firm_role() IN ('admin', 'partner'));

-- ---------------------------------------------------------------------------
-- 3.6 engagements — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read engagements"
  ON engagements FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can create engagements"
  ON engagements FOR INSERT
  TO authenticated
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can update engagements"
  ON engagements FOR UPDATE
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

CREATE POLICY "Partners can delete engagements"
  ON engagements FOR DELETE
  TO authenticated
  USING (current_firm_role() IN ('admin', 'partner'));

-- ---------------------------------------------------------------------------
-- 3.7 engagement_stakeholders — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read engagement stakeholders"
  ON engagement_stakeholders FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage engagement stakeholders"
  ON engagement_stakeholders FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.8 phases — firm members: full CRUD
-- (Core phase protection is handled by the trigger, not RLS)
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read phases"
  ON phases FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage phases"
  ON phases FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.9 review_sprints — firm members: full CRUD
-- (Sprint close gate is handled by the trigger)
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read sprints"
  ON review_sprints FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage sprints"
  ON review_sprints FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.10 sprint_reviewers — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read sprint reviewers"
  ON sprint_reviewers FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage sprint reviewers"
  ON sprint_reviewers FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.11 engagement_areas — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read engagement areas"
  ON engagement_areas FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage engagement areas"
  ON engagement_areas FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.12 review_points — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read review points"
  ON review_points FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage review points"
  ON review_points FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- ---------------------------------------------------------------------------
-- 3.13 audit_log — read-only for firm members
-- Writes come from triggers running as the service role (bypasses RLS)
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read audit log"
  ON audit_log FOR SELECT
  TO authenticated
  USING (is_firm_member());

-- No INSERT/UPDATE/DELETE policies for authenticated users.
-- The immutable trigger already blocks UPDATE/DELETE.
-- INSERTs come from fn_log_change() running via service role.

-- ---------------------------------------------------------------------------
-- 3.14 015 tables — firm members: full CRUD
-- ---------------------------------------------------------------------------
CREATE POLICY "Firm members can read risk overrides"
  ON engagement_risk_overrides FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage risk overrides"
  ON engagement_risk_overrides FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can read exclusions"
  ON engagement_exclusions FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage exclusions"
  ON engagement_exclusions FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can read custom risks"
  ON engagement_custom_risks FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage custom risks"
  ON engagement_custom_risks FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can read custom procedures"
  ON engagement_custom_procedures FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage custom procedures"
  ON engagement_custom_procedures FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 4: LIBRARY TABLES — PUBLIC READ FOR METHODOLOGY
-- (These are reference data, not engagement-specific)
-- ============================================================================

-- If the library tables from 015 (library_risks, library_procedures) exist,
-- make them readable by all firm members
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'library_risks') THEN
    EXECUTE 'ALTER TABLE library_risks ENABLE ROW LEVEL SECURITY';
    EXECUTE 'CREATE POLICY "Firm members can read library risks" ON library_risks FOR SELECT TO authenticated USING (is_firm_member())';
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'library_procedures') THEN
    EXECUTE 'ALTER TABLE library_procedures ENABLE ROW LEVEL SECURITY';
    EXECUTE 'CREATE POLICY "Firm members can read library procedures" ON library_procedures FOR SELECT TO authenticated USING (is_firm_member())';
  END IF;

  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'isa540_overlay') THEN
    EXECUTE 'ALTER TABLE isa540_overlay ENABLE ROW LEVEL SECURITY';
    EXECUTE 'CREATE POLICY "Firm members can read ISA 540 overlay" ON isa540_overlay FOR SELECT TO authenticated USING (is_firm_member())';
  END IF;
END;
$$;


-- ============================================================================
-- PART 5: SET app.current_user FOR AUDIT LOG
-- This function sets the session variable used by fn_log_change()
-- Call it from the Supabase client on every request
-- ============================================================================

CREATE OR REPLACE FUNCTION set_current_user_context()
RETURNS VOID AS $$
DECLARE
  v_name TEXT;
BEGIN
  SELECT s.name INTO v_name
  FROM stakeholders s
  JOIN firm_members fm ON fm.stakeholder_id = s.id
  WHERE fm.user_id = auth.uid()
  LIMIT 1;

  PERFORM set_config('app.current_user', COALESCE(v_name, auth.uid()::TEXT), true);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;


-- ============================================================================
-- PART 6: VERIFICATION
-- ============================================================================

-- Check RLS is enabled
SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename IN (
    'entities', 'stakeholders', 'audit_templates', 'date_rules',
    'engagements', 'engagement_stakeholders', 'phases', 'review_sprints',
    'sprint_reviewers', 'engagement_areas', 'review_points', 'audit_log',
    'firm_members'
  )
ORDER BY tablename;

-- List all policies
SELECT schemaname, tablename, policyname, cmd, roles
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, policyname;

COMMIT;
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
      'CREATE POLICY %I ON %I FOR SELECT TO authenticated USING (is_firm_member())',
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
      'CREATE POLICY %I ON %I FOR SELECT TO authenticated USING (is_firm_member())',
      'pol_' || t || '_select', t
    );
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR INSERT TO authenticated WITH CHECK (is_firm_member())',
      'pol_' || t || '_insert', t
    );
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR UPDATE TO authenticated USING (is_firm_member())',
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
      'CREATE POLICY %I ON %I FOR INSERT TO authenticated WITH CHECK (current_firm_role() IN (''admin'', ''partner''))',
      'pol_' || t || '_insert', t
    );
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR UPDATE TO authenticated USING (current_firm_role() IN (''admin'', ''partner''))',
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
    INSERT INTO prompt_versions (route, version, prompt_text)
    VALUES (
      '018_planning_completion',
      18,
      'Planning documentation & completion module: materiality (ISA 320), '
      'acceptance & continuance with gate (ISA 220), planning memo (ISA 300), '
      'preliminary analytics (ISA 520), misstatement schedule with summary view '
      '(ISA 450), TCWG communications (ISA 260), completion checklist with '
      'strengthened sign-off gate (ISA 700), and custom workspaces for '
      'practitioner-created working papers. 14 acceptance seed items, '
      '20 completion seed items. RLS and audit logging on all new tables.'
    )
    ON CONFLICT (route) DO NOTHING;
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
-- ============================================================================
-- 019_testing_engine.sql
-- Lirva: Sampling, Controls Testing, Substantive Testing & Results Engine
-- Author: Adegoke Ayoola ACA · December 2026
-- Builds on: 015 → 016 → 017 → 018
--
-- Purpose: Adds the audit execution layer — the engine that links risk
--          assessment to test design, sample selection, fieldwork results,
--          and area-level conclusions.
--
--   ISA coverage:
--     - Sampling engine      (ISA 530)
--     - Controls testing     (ISA 315R / ISA 330)
--     - Substantive testing  (ISA 330 / ISA 500)
--     - Results & conclusions (ISA 330.25 / ISA 450)
--
-- Convention: Dollar-quoting, UPSERT-safe, consistent with 015–018.
-- Migration: ALTER/CREATE IF NOT EXISTS — safe to re-run.
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: ENGAGEMENT RISKS (ISA 315R)
-- The linking entity — everything flows from the identified risks.
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_risks (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,               -- links to engagement_areas.area_code

  -- What the risk is
  assertion         TEXT NOT NULL CHECK (assertion IN (
    'Existence', 'Completeness', 'Accuracy', 'Valuation',
    'Rights & obligations', 'Presentation', 'Cut-off', 'Occurrence'
  )),
  risk_description  TEXT NOT NULL,
  fraud_risk        BOOLEAN NOT NULL DEFAULT false, -- ISA 240 presumed/identified fraud risk

  -- Risk assessment
  inherent_risk     TEXT NOT NULL DEFAULT 'Higher' CHECK (inherent_risk IN (
    'Higher', 'Lower', 'Significant'
  )),
  control_risk      TEXT NOT NULL DEFAULT 'Higher' CHECK (control_risk IN (
    'Higher', 'Lower', 'Maximum'
  )),

  -- Planned response (ISA 330)
  planned_response  TEXT NOT NULL DEFAULT 'Combined' CHECK (planned_response IN (
    'Controls reliance', 'Substantive only', 'Combined'
  )),

  status            TEXT NOT NULL DEFAULT 'Identified' CHECK (status IN (
    'Identified', 'Controls designed', 'Testing planned', 'Concluded'
  )),

  created_by        INTEGER REFERENCES stakeholders (id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id, area_code, assertion, risk_description)
);

CREATE INDEX IF NOT EXISTS idx_risks_engagement
  ON engagement_risks (engagement_id);

CREATE INDEX IF NOT EXISTS idx_risks_area
  ON engagement_risks (engagement_id, area_code);

COMMENT ON TABLE engagement_risks IS
  'ISA 315R risk register. Each row is one risk at assertion level for an '
  'audit area. The planned_response drives whether controls testing, '
  'substantive testing, or both are required.';


-- ============================================================================
-- PART 2: SAMPLING ENGINE (ISA 530)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 2.1 Sample definitions
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_samples (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,
  risk_id           INTEGER REFERENCES engagement_risks (id),

  -- Population
  population_description TEXT NOT NULL,           -- e.g. 'Sales invoices > £500'
  population_size   INTEGER NOT NULL,
  population_value  NUMERIC,                     -- total monetary value (for MUS)

  -- Method
  sampling_method   TEXT NOT NULL CHECK (sampling_method IN (
    'Random', 'Monetary unit', 'Stratified', 'Targeted', 'Haphazard'
  )),

  -- Parameters
  confidence_level  NUMERIC DEFAULT 95,          -- e.g. 95 for 95%
  expected_error_rate NUMERIC DEFAULT 0,          -- for attribute sampling
  tolerable_misstatement NUMERIC,                -- for variables/MUS sampling
  tolerable_deviation_rate NUMERIC,              -- for controls sampling

  -- Results
  calculated_sample_size INTEGER NOT NULL,
  actual_sample_size INTEGER,                    -- may differ if items unavailable
  seed              INTEGER,                     -- for reproducible random selection

  -- Documentation
  rationale         TEXT,                         -- why this method & parameters
  purpose           TEXT NOT NULL DEFAULT 'Substantive' CHECK (purpose IN (
    'Substantive', 'Controls', 'Dual purpose'
  )),

  status            TEXT NOT NULL DEFAULT 'Draft' CHECK (status IN (
    'Draft', 'Selected', 'In progress', 'Completed'
  )),

  created_by        INTEGER REFERENCES stakeholders (id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_samples_engagement
  ON engagement_samples (engagement_id);

COMMENT ON TABLE engagement_samples IS
  'ISA 530 sample definitions. Stores population, method, parameters and '
  'calculated sample size. Items are stored in sample_items.';

-- ---------------------------------------------------------------------------
-- 2.2 Sample items
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sample_items (
  id                SERIAL PRIMARY KEY,
  sample_id         INTEGER NOT NULL REFERENCES engagement_samples (id) ON DELETE CASCADE,
  sequence          INTEGER NOT NULL,            -- selection order
  item_reference    TEXT NOT NULL,               -- e.g. invoice number, transaction ref
  item_description  TEXT,
  item_value        NUMERIC,                     -- monetary value
  stratum           TEXT,                        -- for stratified sampling

  -- Testing result per item
  tested            BOOLEAN NOT NULL DEFAULT false,
  result            TEXT CHECK (result IN (
    'No exception', 'Exception - misstatement',
    'Exception - deviation', 'Unable to test', NULL
  )),
  exception_detail  TEXT,
  misstatement_amount NUMERIC,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sample_items_sample
  ON sample_items (sample_id);

COMMENT ON TABLE sample_items IS
  'Individual items selected for a sample. Each item can record its test '
  'result and any exception found.';

-- ---------------------------------------------------------------------------
-- 2.3 MUS sample size function
-- Formula: n = Book Value × Confidence Factor / Tolerable Misstatement
-- Confidence factors: 90% = 2.31, 95% = 3.00, 99% = 4.61
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_mus_sample_size(
  p_population_value NUMERIC,
  p_tolerable_misstatement NUMERIC,
  p_confidence_level NUMERIC DEFAULT 95,
  p_expected_errors NUMERIC DEFAULT 0
)
RETURNS INTEGER AS $$
DECLARE
  v_confidence_factor NUMERIC;
  v_expansion_factor NUMERIC;
  v_sample_size NUMERIC;
BEGIN
  -- Confidence factors (from AICPA tables)
  v_confidence_factor := CASE
    WHEN p_confidence_level >= 99 THEN 4.61
    WHEN p_confidence_level >= 95 THEN 3.00
    WHEN p_confidence_level >= 90 THEN 2.31
    WHEN p_confidence_level >= 80 THEN 1.61
    ELSE 1.21  -- 75%
  END;

  -- Expansion factor for expected errors
  v_expansion_factor := CASE
    WHEN p_expected_errors = 0 THEN 1.0
    WHEN p_expected_errors <= p_tolerable_misstatement * 0.1 THEN 1.5
    WHEN p_expected_errors <= p_tolerable_misstatement * 0.2 THEN 1.6
    ELSE 1.7
  END;

  v_sample_size := (p_population_value * v_confidence_factor * v_expansion_factor)
    / (p_tolerable_misstatement - p_expected_errors);

  RETURN GREATEST(CEIL(v_sample_size), 1);
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- ---------------------------------------------------------------------------
-- 2.4 Attribute sample size function (controls testing)
-- Based on ISA 530 Appendix 4 approximation
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_attribute_sample_size(
  p_confidence_level NUMERIC DEFAULT 95,
  p_tolerable_deviation NUMERIC DEFAULT 5,       -- percent
  p_expected_deviation NUMERIC DEFAULT 0          -- percent
)
RETURNS INTEGER AS $$
DECLARE
  v_z NUMERIC;
  v_p NUMERIC;
  v_e NUMERIC;
  v_n NUMERIC;
BEGIN
  -- Z-scores
  v_z := CASE
    WHEN p_confidence_level >= 99 THEN 2.576
    WHEN p_confidence_level >= 95 THEN 1.960
    WHEN p_confidence_level >= 90 THEN 1.645
    ELSE 1.282  -- 80%
  END;

  v_p := p_expected_deviation / 100.0;
  v_e := (p_tolerable_deviation - p_expected_deviation) / 100.0;

  IF v_e <= 0 THEN
    RETURN 999;  -- signal: expected ≥ tolerable, cannot rely on controls
  END IF;

  v_n := (v_z * v_z * v_p * (1.0 - v_p)) / (v_e * v_e);

  -- Minimum sample sizes from ISA 530 tables
  IF p_expected_deviation = 0 THEN
    v_n := GREATEST(v_n, CASE
      WHEN p_tolerable_deviation <= 2 THEN 149
      WHEN p_tolerable_deviation <= 3 THEN 99
      WHEN p_tolerable_deviation <= 5 THEN 59
      WHEN p_tolerable_deviation <= 7 THEN 42
      WHEN p_tolerable_deviation <= 10 THEN 29
      WHEN p_tolerable_deviation <= 15 THEN 19
      WHEN p_tolerable_deviation <= 20 THEN 14
      ELSE 10
    END);
  END IF;

  RETURN GREATEST(CEIL(v_n), 1);
END;
$$ LANGUAGE plpgsql IMMUTABLE;


-- ============================================================================
-- PART 3: CONTROLS TESTING (ISA 315R / ISA 330)
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 3.1 Controls identified per engagement area
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS engagement_controls (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,
  risk_id           INTEGER REFERENCES engagement_risks (id),

  -- Control description
  control_ref       TEXT,                        -- e.g. 'REV-C1', 'PAY-C3'
  control_description TEXT NOT NULL,
  control_objective TEXT,                        -- what it prevents or detects
  control_type      TEXT NOT NULL DEFAULT 'Preventive' CHECK (control_type IN (
    'Preventive', 'Detective'
  )),
  nature            TEXT NOT NULL DEFAULT 'Manual' CHECK (nature IN (
    'Manual', 'Automated', 'IT-dependent manual'
  )),
  frequency         TEXT NOT NULL DEFAULT 'Monthly' CHECK (frequency IN (
    'Continuous', 'Daily', 'Weekly', 'Monthly', 'Quarterly',
    'Semi-annually', 'Annually', 'Ad hoc'
  )),
  relevant_assertions TEXT[],                    -- array of assertions this control addresses

  -- Design & implementation assessment
  design_effective  TEXT NOT NULL DEFAULT 'Not assessed' CHECK (design_effective IN (
    'Effective', 'Ineffective', 'Not assessed'
  )),
  implementation_effective TEXT NOT NULL DEFAULT 'Not assessed' CHECK (implementation_effective IN (
    'Effective', 'Ineffective', 'Not assessed'
  )),

  notes             TEXT,
  created_by        INTEGER REFERENCES stakeholders (id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_controls_engagement
  ON engagement_controls (engagement_id);

COMMENT ON TABLE engagement_controls IS
  'ISA 315R controls register. Each control is linked to an audit area and '
  'risk, with design and implementation assessments.';

-- ---------------------------------------------------------------------------
-- 3.2 Control operating effectiveness tests
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS control_tests (
  id                SERIAL PRIMARY KEY,
  control_id        INTEGER NOT NULL REFERENCES engagement_controls (id),
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- Test plan
  test_procedure    TEXT NOT NULL CHECK (test_procedure IN (
    'Inquiry', 'Observation', 'Inspection', 'Reperformance',
    'Recalculation', 'Walkthrough', 'Other'
  )),
  test_description  TEXT NOT NULL,                -- what exactly is being tested
  planned_sample_size INTEGER,
  sample_id         INTEGER REFERENCES engagement_samples (id),  -- link to sample

  -- Results
  tested_by         INTEGER REFERENCES stakeholders (id),
  tested_at         TIMESTAMPTZ,
  items_tested      INTEGER,
  deviations_found  INTEGER DEFAULT 0,
  deviation_rate    NUMERIC,                     -- calculated: deviations / items_tested
  tolerable_deviation_rate NUMERIC DEFAULT 5,    -- firm default

  conclusion        TEXT CHECK (conclusion IN (
    'Effective', 'Ineffective - deviation', 'Not tested', NULL
  )),
  conclusion_rationale TEXT,

  status            TEXT NOT NULL DEFAULT 'Planned' CHECK (status IN (
    'Planned', 'In progress', 'Completed', 'N/A'
  )),

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_control_tests_control
  ON control_tests (control_id);

COMMENT ON TABLE control_tests IS
  'ISA 330 controls operating effectiveness tests. Each test is linked to '
  'a control and optionally to a sample.';


-- ============================================================================
-- PART 4: SUBSTANTIVE TESTING (ISA 330 / ISA 500)
-- ============================================================================

CREATE TABLE IF NOT EXISTS substantive_tests (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,
  risk_id           INTEGER REFERENCES engagement_risks (id),

  -- Test plan
  test_type         TEXT NOT NULL CHECK (test_type IN (
    'Test of details', 'Substantive analytical procedure'
  )),
  objective         TEXT NOT NULL,                -- e.g. 'Verify completeness of revenue'
  procedure_description TEXT NOT NULL,            -- the detailed procedure
  assertions_covered TEXT[],                     -- assertions this test addresses
  sample_id         INTEGER REFERENCES engagement_samples (id),  -- link to sample

  -- Results
  tested_by         INTEGER REFERENCES stakeholders (id),
  tested_at         TIMESTAMPTZ,
  items_tested      INTEGER,
  exceptions_found  INTEGER DEFAULT 0,
  exception_details TEXT,
  misstatement_amount NUMERIC DEFAULT 0,
  linked_misstatement_id INTEGER REFERENCES engagement_misstatements (id),

  conclusion        TEXT CHECK (conclusion IN (
    'Satisfactory', 'Unsatisfactory', 'Further work required', NULL
  )),
  conclusion_rationale TEXT,

  status            TEXT NOT NULL DEFAULT 'Planned' CHECK (status IN (
    'Planned', 'In progress', 'Completed', 'N/A'
  )),

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_substantive_tests_engagement
  ON substantive_tests (engagement_id);

CREATE INDEX IF NOT EXISTS idx_substantive_tests_risk
  ON substantive_tests (risk_id);

COMMENT ON TABLE substantive_tests IS
  'ISA 330 substantive test plans and results. Each test links to a risk '
  'and optionally to a sample. Exceptions link to the misstatement schedule.';


-- ============================================================================
-- PART 5: AREA CONCLUSIONS (ISA 330.25)
-- ============================================================================

CREATE TABLE IF NOT EXISTS area_conclusions (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),
  area_code         TEXT NOT NULL,

  -- Conclusions
  controls_reliance_conclusion TEXT,              -- narrative on whether controls reliance held
  substantive_conclusion TEXT,                    -- narrative on substantive testing results
  unadjusted_misstatements NUMERIC DEFAULT 0,    -- total unadjusted in this area
  tolerable_misstatement NUMERIC,                -- area-level tolerance

  -- ISA 330.25 — sufficient appropriate audit evidence
  sufficient_evidence BOOLEAN,                   -- auditor's judgement
  overall_conclusion TEXT CHECK (overall_conclusion IN (
    'Satisfactory', 'Satisfactory with reservations',
    'Unsatisfactory', 'Further work required', NULL
  )),

  -- Sign-off
  concluded_by      INTEGER REFERENCES stakeholders (id),
  concluded_at      TIMESTAMPTZ,
  reviewed_by       INTEGER REFERENCES stakeholders (id),
  reviewer_sign_off TIMESTAMPTZ,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (engagement_id, area_code)
);

CREATE INDEX IF NOT EXISTS idx_area_conclusions_engagement
  ON area_conclusions (engagement_id);

COMMENT ON TABLE area_conclusions IS
  'ISA 330.25 area-level conclusions. Evaluates whether sufficient '
  'appropriate audit evidence has been obtained for each area, linking '
  'controls testing results, substantive testing results, and misstatements '
  'back to the assessed risks.';


-- ============================================================================
-- PART 6: RLS POLICIES
-- ============================================================================

ALTER TABLE engagement_risks ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_samples ENABLE ROW LEVEL SECURITY;
ALTER TABLE sample_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE engagement_controls ENABLE ROW LEVEL SECURITY;
ALTER TABLE control_tests ENABLE ROW LEVEL SECURITY;
ALTER TABLE substantive_tests ENABLE ROW LEVEL SECURITY;
ALTER TABLE area_conclusions ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'engagement_risks', 'engagement_samples', 'sample_items',
    'engagement_controls', 'control_tests',
    'substantive_tests', 'area_conclusions'
  ]) LOOP
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR SELECT TO authenticated USING (is_firm_member())',
      'pol_' || t || '_select', t
    );
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR INSERT TO authenticated WITH CHECK (is_firm_member())',
      'pol_' || t || '_insert', t
    );
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR UPDATE TO authenticated USING (is_firm_member())',
      'pol_' || t || '_update', t
    );
  END LOOP;
END;
$$;


-- ============================================================================
-- PART 7: AUDIT LOG TRIGGERS
-- ============================================================================

DO $$
DECLARE
  t TEXT;
BEGIN
  FOR t IN SELECT unnest(ARRAY[
    'engagement_risks', 'engagement_samples', 'sample_items',
    'engagement_controls', 'control_tests',
    'substantive_tests', 'area_conclusions'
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
-- PART 8: PROMPT VERSION
-- ============================================================================

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'prompt_versions') THEN
    INSERT INTO prompt_versions (route, version, prompt_text)
    VALUES (
      '019_testing_engine',
      19,
      'Testing engine: engagement risks (ISA 315R), sampling engine with MUS '
      'and attribute sample-size functions (ISA 530), controls identification '
      'and operating-effectiveness tests (ISA 330), substantive test plans and '
      'results (ISA 330/500), area-level conclusions (ISA 330.25). '
      'RLS and audit logging on all 7 new tables.'
    )
    ON CONFLICT (route) DO NOTHING;
  END IF;
END;
$$;


-- ============================================================================
-- PART 9: VERIFICATION
-- ============================================================================

SELECT 'engagement_risks' AS table_name, COUNT(*) AS rows FROM engagement_risks
UNION ALL SELECT 'engagement_samples', COUNT(*) FROM engagement_samples
UNION ALL SELECT 'sample_items', COUNT(*) FROM sample_items
UNION ALL SELECT 'engagement_controls', COUNT(*) FROM engagement_controls
UNION ALL SELECT 'control_tests', COUNT(*) FROM control_tests
UNION ALL SELECT 'substantive_tests', COUNT(*) FROM substantive_tests
UNION ALL SELECT 'area_conclusions', COUNT(*) FROM area_conclusions
ORDER BY table_name;

SELECT proname AS function_name
FROM pg_proc
WHERE proname IN ('fn_mus_sample_size', 'fn_attribute_sample_size')
ORDER BY proname;

SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename IN (
    'engagement_risks', 'engagement_samples', 'sample_items',
    'engagement_controls', 'control_tests',
    'substantive_tests', 'area_conclusions'
  )
ORDER BY tablename;

COMMIT;
