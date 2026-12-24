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
