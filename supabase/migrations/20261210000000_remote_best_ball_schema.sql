-- Phase 1: Remote Best Ball 2v2 schema
--
-- remote_nassau_hole_scores changes:
--   • team TEXT NOT NULL DEFAULT ''   — Nassau rows stay '', best-ball rows get '1' or '2'
--   • pick_up BOOLEAN NOT NULL DEFAULT false
--   • gross_score made nullable       — NULL when player picks up
--   • Drop both legacy (match_id, side, hole) unique constraints; replace with
--     (match_id, side, team, hole) so the upsert target stays a named constraint.
--
-- matches changes:
--   • players JSONB (nullable) — [{side,team,name,courseHc,playingHc}, ...]
--   • hc_allowance NUMERIC (nullable) — 1.0 = 100 %, 0.9 = 90 %
--
-- RLS: no changes.
--   remote_nassau_hole_scores: existing "Allow all" policy (FOR ALL TO public USING (true))
--   covers all operations; the new columns inherit the same open policy.
--   matches: existing public read/insert/update policies are unchanged.
--
-- Safe to apply independently: purely additive.  The legacy (match_id, side, hole)
--   constraints are left in place and dropped later in 20261210010000, once all
--   users are on the build containing the Phase 3 Nassau upsert change.

-- ============================================================
-- remote_nassau_hole_scores: new columns
-- ============================================================

ALTER TABLE public.remote_nassau_hole_scores
  ADD COLUMN IF NOT EXISTS team TEXT NOT NULL DEFAULT '';

ALTER TABLE public.remote_nassau_hole_scores
  ADD COLUMN IF NOT EXISTS pick_up BOOLEAN NOT NULL DEFAULT false;

-- gross_score was NOT NULL; must be nullable so pick-up rows can omit it.
ALTER TABLE public.remote_nassau_hole_scores
  ALTER COLUMN gross_score DROP NOT NULL;

-- ============================================================
-- remote_nassau_hole_scores: add new unique constraint
--
-- The two legacy (match_id, side, hole) constraints are NOT dropped here.
-- They are dropped in Migration B (20261210010000) after all users are on
-- the build containing the Phase 3 Nassau upsert change.
-- ============================================================

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'remote_nassau_hole_scores_match_side_team_hole_key'
      AND conrelid = 'public.remote_nassau_hole_scores'::regclass
  ) THEN
    ALTER TABLE public.remote_nassau_hole_scores
      ADD CONSTRAINT remote_nassau_hole_scores_match_side_team_hole_key
        UNIQUE (match_id, side, team, hole);
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'remote_nassau_hole_scores_team_check'
      AND conrelid = 'public.remote_nassau_hole_scores'::regclass
  ) THEN
    ALTER TABLE public.remote_nassau_hole_scores
      ADD CONSTRAINT remote_nassau_hole_scores_team_check
        CHECK (team IN ('', '1', '2'));
  END IF;
END $$;

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'remote_nassau_hole_scores_pickup_gross_check'
      AND conrelid = 'public.remote_nassau_hole_scores'::regclass
  ) THEN
    ALTER TABLE public.remote_nassau_hole_scores
      ADD CONSTRAINT remote_nassau_hole_scores_pickup_gross_check
        CHECK ((pick_up AND gross_score IS NULL) OR (NOT pick_up AND gross_score IS NOT NULL));
  END IF;
END $$;

-- ============================================================
-- matches: new columns
-- ============================================================

ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS players JSONB;

ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS hc_allowance NUMERIC;
