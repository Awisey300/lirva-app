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
