-- ============================================================================
-- 030_tb_engine.sql
-- Lirva: Trial Balance & Leadsheet Engine
-- Author: Adegoke Ayoola ACA · December 2026
--
-- Purpose: Trial balance import, account-to-area mapping, leadsheet
--          computation, and risk gap analysis.
--
-- Tables:
--   tb_imports   – metadata per TB upload (current year, prior year)
--   tb_lines     – individual account lines with ISA area mapping
--
-- Run this in the Supabase SQL editor.
-- ============================================================================

-- ============================================================================
-- TABLE 1: tb_imports — one row per TB upload
-- ============================================================================

CREATE TABLE tb_imports (
  id              SERIAL PRIMARY KEY,
  engagement_id   INTEGER NOT NULL,
  period_label    TEXT NOT NULL DEFAULT 'Current Year',
  year_end_date   DATE,
  currency        TEXT NOT NULL DEFAULT 'GBP',
  file_name       TEXT NOT NULL,
  row_count       INTEGER NOT NULL DEFAULT 0,
  mapped_count    INTEGER NOT NULL DEFAULT 0,
  status          TEXT NOT NULL DEFAULT 'draft'
                    CHECK (status IN ('draft', 'mapping', 'complete')),
  imported_by     TEXT NOT NULL,
  imported_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (engagement_id, period_label)
);

CREATE INDEX idx_tb_imports_engagement ON tb_imports (engagement_id);

COMMENT ON TABLE tb_imports IS
  'Metadata for each trial balance upload. One per period per engagement '
  '(e.g. Current Year, Prior Year).';


-- ============================================================================
-- TABLE 2: tb_lines — individual account lines
-- ============================================================================

CREATE TABLE tb_lines (
  id              SERIAL PRIMARY KEY,
  import_id       INTEGER NOT NULL REFERENCES tb_imports (id) ON DELETE CASCADE,
  engagement_id   INTEGER NOT NULL,
  account_code    TEXT NOT NULL,
  account_name    TEXT NOT NULL,
  balance         NUMERIC(15,2) NOT NULL DEFAULT 0,
  area_code       TEXT,                   -- mapped ISA area (CSH, REC etc.)
  mapped_by       TEXT,
  mapped_at       TIMESTAMPTZ,

  UNIQUE (import_id, account_code)
);

CREATE INDEX idx_tb_lines_import    ON tb_lines (import_id);
CREATE INDEX idx_tb_lines_area      ON tb_lines (area_code);
CREATE INDEX idx_tb_lines_engagement ON tb_lines (engagement_id);

COMMENT ON TABLE tb_lines IS
  'Individual TB account lines. Each is mapped to an ISA area code for '
  'leadsheet generation and risk gap analysis.';


-- ============================================================================
-- RLS POLICIES
-- ============================================================================

ALTER TABLE tb_imports ENABLE ROW LEVEL SECURITY;
ALTER TABLE tb_lines   ENABLE ROW LEVEL SECURITY;

-- tb_imports — firm members: full CRUD
CREATE POLICY "Firm members can read tb imports"
  ON tb_imports FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage tb imports"
  ON tb_imports FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());

-- tb_lines — firm members: full CRUD
CREATE POLICY "Firm members can read tb lines"
  ON tb_lines FOR SELECT
  TO authenticated
  USING (is_firm_member());

CREATE POLICY "Firm members can manage tb lines"
  ON tb_lines FOR ALL
  TO authenticated
  USING (is_firm_member())
  WITH CHECK (is_firm_member());


-- ============================================================================
-- VERIFICATION
-- ============================================================================

SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename IN ('tb_imports', 'tb_lines')
ORDER BY tablename;

SELECT COUNT(*) AS tb_imports_count FROM tb_imports;
SELECT COUNT(*) AS tb_lines_count   FROM tb_lines;
