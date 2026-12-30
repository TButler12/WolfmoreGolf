-- Pick a Pro: store organizer time zone; fix server-side window comparison
--
-- Without this, CURRENT_DATE on the server is UTC. A Chicago organizer whose
-- window ends "Tuesday" means Tuesday midnight Chicago time, but CURRENT_DATE
-- becomes "Wednesday" at 6pm Chicago (midnight UTC), rejecting valid submissions.
--
-- Changes:
--   • tournament_events gains time_zone TEXT NOT NULL DEFAULT 'UTC'
--   • create_pick_a_pro_tournament extended with p_time_zone
--   • submit_pick_a_pro_card window checks now use (now() AT TIME ZONE v_time_zone)::date

-- ═══════════════════════════════════════════════════════════════════════
-- 1. time_zone column
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_events
  ADD COLUMN IF NOT EXISTS time_zone TEXT NOT NULL DEFAULT 'UTC';

-- ═══════════════════════════════════════════════════════════════════════
-- 2. create_pick_a_pro_tournament — add p_time_zone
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

-- ═══════════════════════════════════════════════════════════════════════
-- 3. submit_pick_a_pro_card — use event time zone for window comparison
--    and for recording played_dayX_at
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION submit_pick_a_pro_card(
  p_player_device_id TEXT,
  p_tournament_id    UUID,
  p_player_id        UUID,
  p_day              INTEGER,
  p_scores           JSONB
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem              JSONB;
  v_locked            BOOLEAN;
  v_status            TEXT;
  v_cr                TEXT;
  v_window_start      DATE;
  v_window_end        DATE;
  v_time_zone         TEXT;
  v_today             DATE;
  v_already_submitted BOOLEAN;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_players
    WHERE id               = p_player_id
      AND player_device_id = p_player_device_id
      AND tournament_id    = p_tournament_id
  ) THEN
    RAISE EXCEPTION 'Not authorized.';
  END IF;

  SELECT assignment_locked, status, counting_rounds,
         play_window_start, play_window_end, time_zone
    INTO v_locked, v_status, v_cr, v_window_start, v_window_end, v_time_zone
    FROM tournament_events
   WHERE id = p_tournament_id AND format = 'pick_a_pro';

  -- Derive "today" in the organizer's time zone
  v_today := (now() AT TIME ZONE COALESCE(v_time_zone, 'UTC'))::date;

  IF NOT v_locked THEN
    RAISE EXCEPTION 'Pros must be assigned before submitting a card.';
  END IF;

  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Event is closed. Cards can no longer be submitted.';
  END IF;

  IF v_window_start IS NOT NULL AND v_today < v_window_start THEN
    RAISE EXCEPTION 'The play window has not opened yet.';
  END IF;

  IF v_window_end IS NOT NULL AND v_today > v_window_end THEN
    RAISE EXCEPTION 'The play window has closed. Ask the organizer to extend it.';
  END IF;

  IF v_cr IN ('sat', 'sun') AND p_day <> 1 THEN
    RAISE EXCEPTION 'Invalid day for this tournament.';
  END IF;
  IF v_cr = 'both' AND p_day NOT IN (1, 2) THEN
    RAISE EXCEPTION 'Invalid day for this tournament.';
  END IF;

  SELECT CASE WHEN p_day = 1 THEN card_submitted_day1 ELSE card_submitted_day2 END
    INTO v_already_submitted
    FROM tournament_players WHERE id = p_player_id;

  IF v_already_submitted THEN
    RAISE EXCEPTION 'Card already submitted. Ask the organizer to unlock it.';
  END IF;

  FOR v_elem IN SELECT jsonb_array_elements(p_scores)
  LOOP
    INSERT INTO tournament_hole_scores (
      tournament_id, tournament_player_id, day, hole_number,
      gross_score, pick_up, points
    ) VALUES (
      p_tournament_id,
      p_player_id,
      p_day,
      (v_elem->>'hole_number')::INTEGER,
      CASE WHEN (v_elem->>'pick_up')::BOOLEAN THEN NULL
           ELSE (v_elem->>'gross_score')::INTEGER END,
      (v_elem->>'pick_up')::BOOLEAN,
      (v_elem->>'points')::INTEGER
    )
    ON CONFLICT (tournament_player_id, day, hole_number) DO UPDATE
      SET gross_score = EXCLUDED.gross_score,
          pick_up     = EXCLUDED.pick_up,
          points      = EXCLUDED.points,
          updated_at  = now();
  END LOOP;

  -- Record played date in the event's time zone
  IF p_day = 1 THEN
    UPDATE tournament_players
       SET card_submitted_day1 = TRUE, played_day1_at = v_today
     WHERE id = p_player_id;
  ELSE
    UPDATE tournament_players
       SET card_submitted_day2 = TRUE, played_day2_at = v_today
     WHERE id = p_player_id;
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) TO anon, authenticated;
