-- Migration 032: Review Notes Workflow
-- ISA 220 (Quality Management) — reviewer comments/notes per area or workpaper
-- with preparer response tracking and resolution lifecycle

-- ============================================================
-- 1. engagement_review_notes table
-- ============================================================

CREATE TABLE IF NOT EXISTS engagement_review_notes (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id   bigint NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,

  -- What is being reviewed
  area_code       text,                                       -- e.g. 'CSH', 'REC' — NULL for general/engagement-level notes
  workpaper_ref   text CHECK (workpaper_ref IS NULL OR workpaper_ref IN (
    'acceptance', 'materiality', 'planning-memo', 'trial-balance',
    'risks', 'procedures', 'sampling', 'controls', 'substantive',
    'conclusions', 'misstatements', 'completion', 'analytics', 'general'
  )),

  -- Review note
  note_text       text NOT NULL,
  priority        text NOT NULL DEFAULT 'Routine' CHECK (priority IN ('Routine', 'Significant', 'Critical')),
  raised_by       uuid DEFAULT auth.uid(),
  raised_at       timestamptz DEFAULT now(),

  -- Preparer response
  response_text   text,
  responded_by    uuid,
  responded_at    timestamptz,

  -- Resolution
  status          text NOT NULL DEFAULT 'Open' CHECK (status IN ('Open', 'Responded', 'Resolved', 'Further Action')),
  resolved_by     uuid,
  resolved_at     timestamptz,
  resolution_note text,

  -- Audit trail
  created_at      timestamptz DEFAULT now(),
  updated_at      timestamptz DEFAULT now()
);

-- Index for fast lookups
CREATE INDEX IF NOT EXISTS idx_review_notes_engagement ON engagement_review_notes(engagement_id);
CREATE INDEX IF NOT EXISTS idx_review_notes_area ON engagement_review_notes(engagement_id, area_code);
CREATE INDEX IF NOT EXISTS idx_review_notes_status ON engagement_review_notes(engagement_id, status);

-- ============================================================
-- 2. RLS policies
-- ============================================================

ALTER TABLE engagement_review_notes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Firm members can read review notes"
  ON engagement_review_notes FOR SELECT
  USING (is_firm_member());

CREATE POLICY "Firm members can insert review notes"
  ON engagement_review_notes FOR INSERT
  WITH CHECK (is_firm_member());

CREATE POLICY "Firm members can update review notes"
  ON engagement_review_notes FOR UPDATE
  USING (is_firm_member());

CREATE POLICY "Firm members can delete review notes"
  ON engagement_review_notes FOR DELETE
  USING (is_firm_member());

-- ============================================================
-- 3. Summary view — aggregated stats per engagement
-- ============================================================

CREATE OR REPLACE VIEW v_review_notes_summary AS
SELECT
  engagement_id,
  COUNT(*)                                                    AS total_notes,
  COUNT(*) FILTER (WHERE status = 'Open')                     AS open_count,
  COUNT(*) FILTER (WHERE status = 'Responded')                AS responded_count,
  COUNT(*) FILTER (WHERE status = 'Resolved')                 AS resolved_count,
  COUNT(*) FILTER (WHERE status = 'Further Action')           AS further_action_count,
  COUNT(*) FILTER (WHERE priority = 'Critical')               AS critical_count,
  COUNT(*) FILTER (WHERE priority = 'Significant')            AS significant_count,
  ROUND(
    (COUNT(*) FILTER (WHERE status = 'Resolved'))::numeric
    / NULLIF(COUNT(*), 0) * 100, 1
  )                                                           AS clearance_rate
FROM engagement_review_notes
GROUP BY engagement_id;
