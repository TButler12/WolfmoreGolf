-- Pick a Pro — organizer can update tour pars after creation
--
-- Leaderboard always recomputes from stored raw gross scores × current tour_pars,
-- so updating tour_pars propagates to the leaderboard on next load with no
-- separate recompute step needed.

CREATE OR REPLACE FUNCTION update_pick_a_pro_tour_pars(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_tour_pars           INTEGER[]
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format            = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized.';
  END IF;

  IF array_length(p_tour_pars, 1) IS DISTINCT FROM 18 THEN
    RAISE EXCEPTION 'Exactly 18 pars are required.';
  END IF;

  IF EXISTS (SELECT 1 FROM unnest(p_tour_pars) p WHERE p < 3 OR p > 5) THEN
    RAISE EXCEPTION 'Each par must be 3, 4, or 5.';
  END IF;

  UPDATE tournament_events
     SET tour_pars = p_tour_pars
   WHERE id = p_tournament_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.update_pick_a_pro_tour_pars(TEXT, UUID, INTEGER[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_pick_a_pro_tour_pars(TEXT, UUID, INTEGER[]) TO anon, authenticated;
