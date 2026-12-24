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
