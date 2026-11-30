-- Migration B: Drop legacy (match_id, side, hole) unique constraints
--              from remote_nassau_hole_scores.
--
-- After Migration A (20261210000000) both the old 3-column constraints and
-- the new 4-column constraint co-exist.  This migration removes the old ones.
-- Prod has TWO constraint names on the identical column set; both are dropped.

ALTER TABLE public.remote_nassau_hole_scores
  DROP CONSTRAINT IF EXISTS remote_nassau_hole_scores_match_id_side_hole_key;

ALTER TABLE public.remote_nassau_hole_scores
  DROP CONSTRAINT IF EXISTS remote_nassau_hole_scores_match_side_hole_key;
