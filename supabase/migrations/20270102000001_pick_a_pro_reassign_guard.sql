-- Pick a Pro — block pro reassignment once pro scores exist
--
-- Adds a guard to set_pick_a_pro_assignments: if any pro round scores have
-- been entered for the tournament, assignments are locked and the organizer
-- must use the WD rule (withdrew_after_hole) instead of reassigning.

CREATE OR REPLACE FUNCTION set_pick_a_pro_assignments(
  p_organizer_device_id  TEXT,
  p_tournament_id        UUID,
  p_assignments          JSONB
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem JSONB;
  v_player_id UUID;
  v_pro_id    UUID;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM tournament_pro_hole_scores
    WHERE tournament_id = p_tournament_id
  ) THEN
    RAISE EXCEPTION 'Pro scores have been entered. Use the withdrawal flag to handle a pro WD instead of reassigning.';
  END IF;

  FOR v_elem IN SELECT jsonb_array_elements(p_assignments)
  LOOP
    v_player_id := (v_elem->>'player_id')::UUID;
    v_pro_id    := CASE WHEN v_elem->>'pro_id' IS NOT NULL
                        THEN (v_elem->>'pro_id')::UUID
                        ELSE NULL END;

    UPDATE tournament_players
       SET pro_id          = v_pro_id,
           pro_assigned_at = CASE WHEN v_pro_id IS NOT NULL THEN now() ELSE NULL END
     WHERE id            = v_player_id
       AND tournament_id = p_tournament_id;
  END LOOP;
END;
$$;
