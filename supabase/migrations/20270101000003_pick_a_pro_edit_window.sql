-- Organizer can update the play window after tournament creation.
-- SECURITY DEFINER: verifies organizer_device_id before updating.
CREATE OR REPLACE FUNCTION update_pick_a_pro_play_window(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_window_start        DATE,
  p_window_end          DATE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
     WHERE id = p_tournament_id
       AND organizer_device_id = p_organizer_device_id
       AND format = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  IF p_window_end < p_window_start THEN
    RAISE EXCEPTION 'Window end must be on or after window start.';
  END IF;

  UPDATE tournament_events
     SET play_window_start = p_window_start,
         play_window_end   = p_window_end
   WHERE id = p_tournament_id;
END;
$$;
