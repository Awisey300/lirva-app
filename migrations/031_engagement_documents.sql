-- ============================================================================
-- MIGRATION 031: Engagement-level document attachments
-- ============================================================================
-- General-purpose document storage for engagement tabs (materiality,
-- planning memo, completion, etc.). Unlike risk_documents (027) which
-- links to specific risks/areas, these attach to engagement phases.
--
-- Supports:
--   - Materiality calculation workpapers
--   - Planning memos and strategy documents
--   - Completion checklists and sign-off forms
--   - Any supporting document linked to an engagement phase
-- ============================================================================

BEGIN;

-- ============================================================================
-- PART 1: ENGAGEMENT DOCUMENTS TABLE
-- ============================================================================

CREATE TABLE IF NOT EXISTS engagement_documents (
  id                SERIAL PRIMARY KEY,
  engagement_id     INTEGER NOT NULL REFERENCES engagements (id),

  -- Which tab/phase this document belongs to
  tab_ref           TEXT NOT NULL CHECK (tab_ref IN (
    'materiality',
    'planning-memo',
    'acceptance',
    'completion',
    'analytics',
    'general'
  )),

  -- Document metadata
  title             TEXT NOT NULL,
  description       TEXT,

  -- File storage (Supabase Storage)
  file_name         TEXT NOT NULL,
  file_path         TEXT NOT NULL,       -- storage path in bucket
  file_size         INTEGER,             -- bytes
  file_type         TEXT,                -- MIME type

  -- Workflow
  status            TEXT NOT NULL DEFAULT 'Uploaded' CHECK (status IN (
    'Uploaded', 'Under review', 'Approved'
  )),

  -- Audit trail
  uploaded_by       TEXT DEFAULT auth.uid()::TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_engdocs_engagement
  ON engagement_documents (engagement_id);

CREATE INDEX IF NOT EXISTS idx_engdocs_tab
  ON engagement_documents (engagement_id, tab_ref);

COMMENT ON TABLE engagement_documents IS
  'General-purpose document attachments for engagement tabs. '
  'Each document links to a specific tab/phase (materiality, planning-memo, etc.) '
  'and stores files in Supabase Storage under the engagement-documents bucket.';


-- ============================================================================
-- PART 2: RLS POLICIES
-- ============================================================================

ALTER TABLE engagement_documents ENABLE ROW LEVEL SECURITY;

CREATE POLICY pol_engdocs_select ON engagement_documents
  FOR SELECT TO authenticated USING (is_firm_member());

CREATE POLICY pol_engdocs_insert ON engagement_documents
  FOR INSERT TO authenticated WITH CHECK (is_firm_member());

CREATE POLICY pol_engdocs_update ON engagement_documents
  FOR UPDATE TO authenticated USING (is_firm_member());

CREATE POLICY pol_engdocs_delete ON engagement_documents
  FOR DELETE TO authenticated USING (is_firm_member());


-- ============================================================================
-- PART 3: AUDIT LOG TRIGGER
-- ============================================================================

DROP TRIGGER IF EXISTS trg_log_engagement_documents ON engagement_documents;
CREATE TRIGGER trg_log_engagement_documents
  AFTER INSERT OR UPDATE OR DELETE ON engagement_documents
  FOR EACH ROW EXECUTE FUNCTION fn_log_change();


-- ============================================================================
-- PART 4: SUPABASE STORAGE BUCKET
-- ============================================================================
-- Create via Supabase Dashboard → Storage → New bucket:
--   Name:            engagement-documents
--   Public:          No (private)
--   File size limit: 10MB
--   Allowed MIME:    application/pdf, image/*,
--                    application/msword,
--                    application/vnd.openxmlformats-officedocument.wordprocessingml.document,
--                    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,
--                    application/vnd.ms-excel,
--                    text/csv
--
-- Storage RLS policies (run in SQL editor after bucket creation):
--
-- CREATE POLICY "Authenticated users can upload"
--   ON storage.objects FOR INSERT TO authenticated
--   WITH CHECK (bucket_id = 'engagement-documents');
--
-- CREATE POLICY "Authenticated users can read"
--   ON storage.objects FOR SELECT TO authenticated
--   USING (bucket_id = 'engagement-documents');
--
-- CREATE POLICY "Authenticated users can delete own"
--   ON storage.objects FOR DELETE TO authenticated
--   USING (bucket_id = 'engagement-documents');


-- ============================================================================
-- VERIFICATION
-- ============================================================================

SELECT
  column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_name = 'engagement_documents'
ORDER BY ordinal_position;

COMMIT;
