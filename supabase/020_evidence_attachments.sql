-- 020: Evidence attachments
-- Allows users to attach working papers/documents as evidence for acceptance
-- and completion checklist responses.

-- Storage bucket for evidence files
INSERT INTO storage.buckets (id, name, public)
VALUES ('evidence', 'evidence', false)
ON CONFLICT (id) DO NOTHING;

-- Evidence attachments table
CREATE TABLE IF NOT EXISTS evidence_attachments (
  id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  -- Polymorphic link: which table/row this evidence supports
  source_table  TEXT NOT NULL,          -- e.g. 'engagement_acceptance_responses', 'engagement_completion'
  source_id     BIGINT NOT NULL,        -- the row id in that table
  -- File metadata
  file_name     TEXT NOT NULL,          -- original file name
  file_path     TEXT NOT NULL,          -- path in Supabase Storage (evidence bucket)
  file_size     BIGINT,                 -- bytes
  mime_type     TEXT,
  -- Audit trail
  uploaded_by   TEXT NOT NULL DEFAULT current_setting('app.current_user', true),
  uploaded_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  notes         TEXT                    -- optional description of what this evidence shows
);

-- Index for fast lookups by source
CREATE INDEX IF NOT EXISTS idx_evidence_source
  ON evidence_attachments (source_table, source_id);

CREATE INDEX IF NOT EXISTS idx_evidence_engagement
  ON evidence_attachments (engagement_id);

-- RLS
ALTER TABLE evidence_attachments ENABLE ROW LEVEL SECURITY;

CREATE POLICY evidence_select ON evidence_attachments
  FOR SELECT USING (is_firm_member());

CREATE POLICY evidence_insert ON evidence_attachments
  FOR INSERT WITH CHECK (is_firm_member());

CREATE POLICY evidence_delete ON evidence_attachments
  FOR DELETE USING (is_firm_member());

-- Storage policies: firm members can upload/read/delete evidence files
CREATE POLICY storage_evidence_select ON storage.objects
  FOR SELECT USING (bucket_id = 'evidence' AND (SELECT is_firm_member()));

CREATE POLICY storage_evidence_insert ON storage.objects
  FOR INSERT WITH CHECK (bucket_id = 'evidence' AND (SELECT is_firm_member()));

CREATE POLICY storage_evidence_delete ON storage.objects
  FOR DELETE USING (bucket_id = 'evidence' AND (SELECT is_firm_member()));
