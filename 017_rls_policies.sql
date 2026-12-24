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
