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
