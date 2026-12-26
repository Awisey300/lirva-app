-- ============================================================================
-- Migration 036: Independence, Conflicts & Enhanced Acceptance Module
-- ============================================================================
-- Adds:
--   1. Team-member independence declarations (ISA 220 / FRC Ethical Standard)
--   2. Threat & safeguard register (IESBA Code Section 600)
--   3. Firm-wide client register for conflict checking
--   4. Conflict check records per engagement
--   5. Risk scoring for acceptance decisions
--   6. Continuance assessment (annual re-evaluation)
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: ENGAGEMENT TEAM MEMBERS
-- ============================================================================
-- Track who is on each engagement team (needed for independence declarations)
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_team_members (
  id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id   BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  user_id         UUID   REFERENCES auth.users(id),
  member_name     TEXT   NOT NULL,
  role            TEXT   NOT NULL CHECK (role IN (
    'Engagement Partner', 'Engagement Quality Reviewer',
    'Audit Manager', 'Audit Senior', 'Audit Assistant',
    'Tax Specialist', 'IT Specialist', 'Valuation Specialist',
    'Other Specialist', 'Other'
  )),
  start_date      DATE,
  end_date        DATE,
  is_active       BOOLEAN NOT NULL DEFAULT true,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (engagement_id, member_name, role)
);

COMMENT ON TABLE engagement_team_members IS
  'Engagement team composition per ISA 220. Required for independence declarations '
  'and resource planning.';

ALTER TABLE engagement_team_members ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage team" ON engagement_team_members
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 2: INDEPENDENCE DECLARATIONS
-- ============================================================================
-- Per-team-member independence confirmation per engagement
-- FRC Ethical Standard / IESBA Code Section 540-600
-- ============================================================================

CREATE TABLE IF NOT EXISTS independence_declarations (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id     BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  team_member_id    BIGINT NOT NULL REFERENCES engagement_team_members(id) ON DELETE CASCADE,

  -- Declaration details
  declaration_type  TEXT NOT NULL CHECK (declaration_type IN (
    'Initial',           -- at engagement acceptance
    'Annual',            -- annual confirmation
    'Change of circumstance'  -- triggered by a change
  )),
  period_covered    TEXT,                -- e.g. 'YE 31 Dec 2026'

  -- The actual declarations (Yes = no threat / compliant)
  no_financial_interest     BOOLEAN,    -- no shares, loans, etc. in client or related entities
  no_business_relationship  BOOLEAN,    -- no business relationship with client
  no_family_connection      BOOLEAN,    -- no close family in key management roles
  no_employment_relationship BOOLEAN,   -- not recently employed by client
  no_fee_dependency         BOOLEAN,    -- fees not excessive proportion of firm revenue
  no_non_audit_conflict     BOOLEAN,    -- no conflicting non-audit services provided
  no_gifts_hospitality      BOOLEAN,    -- no undue gifts/hospitality from client
  no_other_threats          BOOLEAN,    -- no other threats to independence

  -- Overall
  status            TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN (
    'Pending', 'Confirmed', 'Threats Identified', 'Breach'
  )),
  declaration_date  DATE,
  comments          TEXT,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (engagement_id, team_member_id, declaration_type, period_covered)
);

COMMENT ON TABLE independence_declarations IS
  'Per-team-member independence declarations under ISA 220 / FRC Ethical Standard. '
  'Each team member must confirm independence before fieldwork begins.';

ALTER TABLE independence_declarations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage declarations" ON independence_declarations
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 3: THREAT & SAFEGUARD REGISTER
-- ============================================================================
-- When a threat is identified, document the threat type, severity,
-- safeguards applied, and partner conclusion.
-- IESBA Code Section 120 / FRC Ethical Standard Section 1
-- ============================================================================

CREATE TABLE IF NOT EXISTS independence_threats (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id     BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  declaration_id    BIGINT REFERENCES independence_declarations(id) ON DELETE SET NULL,

  -- Threat classification (IESBA Code 120.6 A3)
  threat_type       TEXT NOT NULL CHECK (threat_type IN (
    'Self-interest',
    'Self-review',
    'Advocacy',
    'Familiarity',
    'Intimidation'
  )),
  threat_description TEXT NOT NULL,
  severity          TEXT NOT NULL CHECK (severity IN ('Low', 'Moderate', 'High', 'Critical')),

  -- Safeguards
  safeguard_applied TEXT,              -- description of safeguard
  safeguard_effective BOOLEAN,          -- partner's conclusion

  -- Resolution
  resolution        TEXT CHECK (resolution IN (
    'Safeguard adequate',
    'Resigned from engagement',
    'Removed team member',
    'Ceased non-audit service',
    'Disposed financial interest',
    'Referred to ethics partner',
    'Other'
  )),
  resolution_detail TEXT,
  resolved_by       TEXT,              -- partner name
  resolved_date     DATE,

  status            TEXT NOT NULL DEFAULT 'Open' CHECK (status IN (
    'Open', 'Mitigated', 'Escalated', 'Breach reported'
  )),

  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE independence_threats IS
  'Threat and safeguard register per IESBA Code 120.6 A3. '
  'Documents identified threats, safeguards applied, and partner conclusions.';

ALTER TABLE independence_threats ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage threats" ON independence_threats
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 4: FIRM CLIENT REGISTER (for conflict checking)
-- ============================================================================
-- Firm-wide register of all clients (audit and non-audit) for
-- cross-referencing during acceptance conflict checks.
-- ============================================================================

CREATE TABLE IF NOT EXISTS firm_client_register (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  client_name       TEXT NOT NULL,
  trading_name      TEXT,                -- alternative names
  registration_no   TEXT,                -- company registration number
  jurisdiction      TEXT,                -- e.g. 'Jersey', 'England & Wales'
  client_type       TEXT CHECK (client_type IN (
    'Audit', 'Non-audit assurance', 'Tax', 'Advisory',
    'Accounting', 'Company secretarial', 'Other'
  )),
  industry_sector   TEXT,
  is_listed         BOOLEAN DEFAULT false,  -- listed entity = public interest
  is_pep            BOOLEAN DEFAULT false,  -- politically exposed person
  related_entities  TEXT,                -- comma-separated related entity names
  engagement_partner TEXT,
  status            TEXT NOT NULL DEFAULT 'Active' CHECK (status IN (
    'Active', 'Prospective', 'Resigned', 'Removed', 'Dormant'
  )),
  aml_risk_rating   TEXT CHECK (aml_risk_rating IN ('Low', 'Medium', 'High')),
  onboarded_date    DATE,
  notes             TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE firm_client_register IS
  'Firm-wide client register used for conflict checking during acceptance. '
  'Covers audit and non-audit clients.';

ALTER TABLE firm_client_register ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage clients" ON firm_client_register
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 5: CONFLICT CHECK RECORDS
-- ============================================================================
-- Per-engagement conflict check: search results and resolution
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_conflict_checks (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id     BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,

  -- What was searched
  search_entity     TEXT NOT NULL,       -- entity name searched
  search_date       DATE NOT NULL DEFAULT CURRENT_DATE,
  searched_by       TEXT,

  -- Results
  conflicts_found   BOOLEAN NOT NULL DEFAULT false,
  conflicting_client_id BIGINT REFERENCES firm_client_register(id),
  conflict_type     TEXT CHECK (conflict_type IN (
    'Related party of existing audit client',
    'Non-audit service to audit client/related party',
    'Competing interest',
    'Previous employment',
    'Financial interest',
    'Litigation',
    'Other'
  )),
  conflict_detail   TEXT,

  -- Resolution
  resolution        TEXT CHECK (resolution IN (
    'No conflict', 'Conflict cleared', 'Safeguard applied',
    'Engagement declined', 'Referred to ethics partner'
  )),
  resolution_detail TEXT,
  approved_by       TEXT,                -- partner who approved
  approved_date     DATE,

  status            TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN (
    'Pending', 'Cleared', 'Conflict identified', 'Resolved', 'Declined'
  )),

  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE engagement_conflict_checks IS
  'Per-engagement conflict check records. Documents what was searched, '
  'any conflicts found, and how they were resolved.';

ALTER TABLE engagement_conflict_checks ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage conflicts" ON engagement_conflict_checks
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 6: ACCEPTANCE RISK SCORING
-- ============================================================================
-- Weighted risk scoring for client acceptance/continuance decisions.
-- Each factor gets a weight and score; total drives recommendation.
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_risk_scores (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id     BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  assessment_type   TEXT NOT NULL CHECK (assessment_type IN ('Acceptance', 'Continuance')),

  -- Risk factors (each scored 1-5 where 1=Low risk, 5=High risk)
  client_integrity        INT CHECK (client_integrity BETWEEN 1 AND 5),
  management_competence   INT CHECK (management_competence BETWEEN 1 AND 5),
  financial_stability     INT CHECK (financial_stability BETWEEN 1 AND 5),
  complexity              INT CHECK (complexity BETWEEN 1 AND 5),
  regulatory_environment  INT CHECK (regulatory_environment BETWEEN 1 AND 5),
  fee_adequacy            INT CHECK (fee_adequacy BETWEEN 1 AND 5),
  aml_risk                INT CHECK (aml_risk BETWEEN 1 AND 5),
  fraud_risk              INT CHECK (fraud_risk BETWEEN 1 AND 5),
  going_concern_risk      INT CHECK (going_concern_risk BETWEEN 1 AND 5),
  reputational_risk       INT CHECK (reputational_risk BETWEEN 1 AND 5),

  -- Computed total and recommendation
  total_score       INT,                 -- sum of all factors
  max_possible      INT DEFAULT 50,      -- 10 factors × 5
  risk_rating       TEXT CHECK (risk_rating IN ('Low', 'Medium', 'High', 'Very High')),
  recommendation    TEXT CHECK (recommendation IN (
    'Accept', 'Accept with conditions', 'Refer to partner', 'Decline'
  )),

  -- Override
  override_decision TEXT,
  override_rationale TEXT,
  overridden_by     TEXT,

  assessed_by       TEXT,
  assessed_date     DATE DEFAULT CURRENT_DATE,
  comments          TEXT,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (engagement_id, assessment_type)
);

COMMENT ON TABLE engagement_risk_scores IS
  'Risk scoring for acceptance and continuance decisions. '
  'Ten weighted factors scored 1-5. Total drives recommendation threshold.';

ALTER TABLE engagement_risk_scores ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage risk scores" ON engagement_risk_scores
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 7: CONTINUANCE ASSESSMENT
-- ============================================================================
-- Annual re-evaluation of whether to continue the engagement
-- ISA 220.22-23 / ISQM 1.30-31
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_continuance (
  id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id     BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  period            TEXT NOT NULL,        -- e.g. 'YE 31 Dec 2027'

  -- Change-in-circumstances triggers
  management_changes       BOOLEAN DEFAULT false,
  going_concern_issues     BOOLEAN DEFAULT false,
  scope_limitations        BOOLEAN DEFAULT false,
  fee_disputes             BOOLEAN DEFAULT false,
  regulatory_actions       BOOLEAN DEFAULT false,
  fraud_indicators         BOOLEAN DEFAULT false,
  disagreements_with_mgmt  BOOLEAN DEFAULT false,
  staff_availability       BOOLEAN DEFAULT false,
  other_trigger            BOOLEAN DEFAULT false,
  other_trigger_detail     TEXT,

  -- Assessment
  changes_summary   TEXT,                -- narrative of changes since last year
  risk_score_id     BIGINT REFERENCES engagement_risk_scores(id),  -- link to updated risk score
  independence_confirmed BOOLEAN DEFAULT false,
  resources_confirmed    BOOLEAN DEFAULT false,
  competence_confirmed   BOOLEAN DEFAULT false,

  -- Decision
  decision          TEXT NOT NULL DEFAULT 'Pending' CHECK (decision IN (
    'Pending', 'Continue', 'Continue with conditions', 'Resign', 'Referred'
  )),
  decision_rationale TEXT,
  decided_by        TEXT,
  decided_date      DATE,

  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (engagement_id, period)
);

COMMENT ON TABLE engagement_continuance IS
  'Annual continuance assessment per ISA 220 / ISQM 1. '
  'Re-evaluates whether to continue the engagement based on change triggers.';

ALTER TABLE engagement_continuance ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Firm members manage continuance" ON engagement_continuance
  FOR ALL USING (is_firm_member()) WITH CHECK (is_firm_member());


-- ============================================================================
-- PART 8: VIEWS FOR COMPLIANCE DASHBOARD
-- ============================================================================

-- View: Independence status per engagement
CREATE OR REPLACE VIEW v_independence_status AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  COUNT(etm.id) AS team_size,
  COUNT(id2.id) AS declarations_made,
  COUNT(CASE WHEN id2.status = 'Confirmed' THEN 1 END) AS confirmed,
  COUNT(CASE WHEN id2.status = 'Threats Identified' THEN 1 END) AS with_threats,
  COUNT(CASE WHEN id2.status = 'Breach' THEN 1 END) AS breaches,
  COUNT(CASE WHEN id2.status = 'Pending' OR id2.id IS NULL THEN 1 END) AS outstanding,
  CASE
    WHEN COUNT(CASE WHEN id2.status = 'Breach' THEN 1 END) > 0 THEN 'Breach'
    WHEN COUNT(CASE WHEN id2.status = 'Pending' OR id2.id IS NULL THEN 1 END) > 0 THEN 'Incomplete'
    WHEN COUNT(CASE WHEN id2.status = 'Threats Identified' THEN 1 END) > 0 THEN 'Threats Identified'
    ELSE 'Clear'
  END AS overall_status
FROM engagements e
LEFT JOIN engagement_team_members etm ON etm.engagement_id = e.id AND etm.is_active = true
LEFT JOIN independence_declarations id2 ON id2.team_member_id = etm.id
  AND id2.declaration_type = 'Initial'
GROUP BY e.id, e.name;

-- View: Conflict check status per engagement
CREATE OR REPLACE VIEW v_conflict_check_status AS
SELECT
  e.id AS engagement_id,
  e.name AS engagement_name,
  COUNT(ecc.id) AS checks_performed,
  COUNT(CASE WHEN ecc.conflicts_found THEN 1 END) AS conflicts_found,
  COUNT(CASE WHEN ecc.status = 'Cleared' OR ecc.status = 'Resolved' THEN 1 END) AS resolved,
  COUNT(CASE WHEN ecc.status = 'Pending' OR ecc.status = 'Conflict identified' THEN 1 END) AS outstanding,
  CASE
    WHEN COUNT(ecc.id) = 0 THEN 'Not checked'
    WHEN COUNT(CASE WHEN ecc.status = 'Pending' OR ecc.status = 'Conflict identified' THEN 1 END) > 0 THEN 'Outstanding'
    ELSE 'Clear'
  END AS overall_status
FROM engagements e
LEFT JOIN engagement_conflict_checks ecc ON ecc.engagement_id = e.id
GROUP BY e.id, e.name;

-- View: Open threats requiring attention
CREATE OR REPLACE VIEW v_open_threats AS
SELECT
  it.id AS threat_id,
  e.id AS engagement_id,
  e.name AS engagement_name,
  etm.member_name,
  it.threat_type,
  it.severity,
  it.threat_description,
  it.safeguard_applied,
  it.status,
  it.created_at
FROM independence_threats it
JOIN engagements e ON e.id = it.engagement_id
LEFT JOIN independence_declarations id2 ON id2.id = it.declaration_id
LEFT JOIN engagement_team_members etm ON etm.id = id2.team_member_id
WHERE it.status IN ('Open', 'Escalated')
ORDER BY
  CASE it.severity WHEN 'Critical' THEN 1 WHEN 'High' THEN 2 WHEN 'Moderate' THEN 3 ELSE 4 END,
  it.created_at;


-- ============================================================================
-- PART 9: SEED DATA — Risk scoring thresholds
-- ============================================================================
-- These are stored as a reference comment, used in frontend logic:
--   Score 10-20 = Low risk       → Accept
--   Score 21-30 = Medium risk    → Accept with conditions
--   Score 31-40 = High risk      → Refer to partner
--   Score 41-50 = Very High risk → Decline
-- ============================================================================


COMMIT;
