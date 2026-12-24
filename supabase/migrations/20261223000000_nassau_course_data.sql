-- Remote Nassau Step 3: add course pars/HC arrays and player HCs to match record.
-- Shared by Nassau 1v1 and Best Ball 2v2.
--   pars_a / hcs_a  — host's course: 18 pars, 18 HC ranks. Written at match create time.
--   pars_b / hcs_b  — joiner's course: written at join time.
--   host_hc         — Nassau only: host player HC, written at create time (accept-screen differential).
--   joiner_hc       — Nassau only: joiner player HC, written at join time.
-- Arrays may be 9 or 18 elements (9-hole course profiles have 9 entries).
-- All nullable — old clients write null; code falls back to CourseLibrary then hide-results.
-- Purely additive; no constraints, no trigger changes; existing RLS policies unchanged.

ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS pars_a    INTEGER[];
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS hcs_a     INTEGER[];
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS pars_b    INTEGER[];
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS hcs_b     INTEGER[];
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS host_hc   INTEGER;
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS joiner_hc INTEGER;
