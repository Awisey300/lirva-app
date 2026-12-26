-- Migration 035: Engagement-level custom audit areas
-- Allows firms to add bespoke areas beyond the 19 standard account areas
-- (e.g. DER for Derivatives, GRN for Government Grants) per engagement.

-- 1. Custom areas table
CREATE TABLE IF NOT EXISTS engagement_custom_areas (
  id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  engagement_id BIGINT NOT NULL REFERENCES engagements(id) ON DELETE CASCADE,
  area_code     TEXT   NOT NULL,         -- e.g. 'DER', 'GRN', 'CRY'
  area_name     TEXT   NOT NULL,         -- e.g. 'Derivatives', 'Government Grants'
  category      TEXT   NOT NULL DEFAULT 'account' CHECK (category IN ('account', 'entity')),
  sort_order    INT    NOT NULL DEFAULT 100,
  created_by    UUID   REFERENCES auth.users(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),

  UNIQUE (engagement_id, area_code)
);

-- 2. RLS
ALTER TABLE engagement_custom_areas ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Firm members can manage custom areas"
  ON engagement_custom_areas FOR ALL
  USING  (is_firm_member())
  WITH CHECK (is_firm_member());

-- 3. Auto-register helper (reuse existing pattern)
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_register_engagement_custom_areas'
  ) THEN
    CREATE TRIGGER trg_register_engagement_custom_areas
      AFTER INSERT ON engagement_custom_areas
      FOR EACH ROW
      EXECUTE FUNCTION register_firm_member();
  END IF;
END $$;
