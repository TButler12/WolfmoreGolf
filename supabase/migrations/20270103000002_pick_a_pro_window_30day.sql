-- Pick a Pro: 30-day play window cap
--
-- Prevents arbitrarily long tournaments by capping the play window span
-- at 30 days. Enforced in both create and update_play_window RPCs.
-- (Client also validates before calling; server is the authoritative guard.)

-- ═══════════════════════════════════════════════════════════════════════
-- 1. update_pick_a_pro_play_window — add 30-day span guard
-- ═══════════════════════════════════════════════════════════════════════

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
     WHERE id                  = p_tournament_id
       AND organizer_device_id = p_organizer_device_id
       AND format              = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  IF p_window_end < p_window_start THEN
    RAISE EXCEPTION 'Window end must be on or after window start.';
  END IF;

  IF (p_window_end - p_window_start) > 30 THEN
    RAISE EXCEPTION 'Play window cannot span more than 30 days.';
  END IF;

  UPDATE tournament_events
     SET play_window_start = p_window_start,
         play_window_end   = p_window_end
   WHERE id = p_tournament_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.update_pick_a_pro_play_window(TEXT, UUID, DATE, DATE) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_pick_a_pro_play_window(TEXT, UUID, DATE, DATE) TO anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. create_pick_a_pro_tournament — add 30-day span guard
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION create_pick_a_pro_tournament(
  p_organizer_device_id  TEXT,
  p_name                 TEXT,
  p_tour_event_name      TEXT,
  p_tour_course_name     TEXT,
  p_tour_pars            INTEGER[],
  p_counting_rounds      TEXT,
  p_points_scale         JSONB,
  p_max_entries          INTEGER,
  p_play_window_start    DATE    DEFAULT NULL,
  p_play_window_end      DATE    DEFAULT NULL,
  p_time_zone            TEXT    DEFAULT 'UTC'
) RETURNS SETOF tournament_events
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_code TEXT;
  v_id   UUID;
BEGIN
  IF p_play_window_start IS NOT NULL AND p_play_window_end IS NOT NULL THEN
    IF p_play_window_end < p_play_window_start THEN
      RAISE EXCEPTION 'Window end must be on or after window start.';
    END IF;
    IF (p_play_window_end - p_play_window_start) > 30 THEN
      RAISE EXCEPTION 'Play window cannot span more than 30 days.';
    END IF;
  END IF;

  LOOP
    v_code := upper(substring(md5(random()::text || clock_timestamp()::text) from 1 for 6));
    EXIT WHEN NOT EXISTS (SELECT 1 FROM tournament_events WHERE code = v_code);
  END LOOP;

  INSERT INTO tournament_events (
    code, name, organizer_device_id, format,
    tour_event_name, tour_course_name, tour_pars,
    counting_rounds, points_scale, max_entries,
    play_window_start, play_window_end, time_zone,
    num_days, status
  ) VALUES (
    v_code,
    p_name,
    p_organizer_device_id,
    'pick_a_pro',
    p_tour_event_name,
    p_tour_course_name,
    p_tour_pars,
    p_counting_rounds,
    p_points_scale,
    p_max_entries,
    p_play_window_start,
    p_play_window_end,
    p_time_zone,
    CASE WHEN p_counting_rounds = 'both' THEN 2 ELSE 1 END,
    'setup'
  )
  RETURNING id INTO v_id;

  RETURN QUERY SELECT * FROM tournament_events WHERE id = v_id;
END;
$$;
