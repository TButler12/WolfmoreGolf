-- Pick a Pro Tournament — Play Window
--
-- Members can submit their card on any date within an organizer-set window,
-- rather than only on the pro's counting day. Cards are still "Round 1"
-- (pairs with pro's Saturday) and "Round 2" (pairs with Sunday for 'both').
--
-- Changes:
--   • tournament_events gains play_window_start DATE, play_window_end DATE
--   • tournament_players gains played_day1_at DATE, played_day2_at DATE
--   • create_pick_a_pro_tournament extended with p_play_window_start/end
--   • submit_pick_a_pro_card: enforces window end, records played_dayX_at

-- ═══════════════════════════════════════════════════════════════════════
-- 1. Play window on tournament_events
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_events
  ADD COLUMN IF NOT EXISTS play_window_start DATE,
  ADD COLUMN IF NOT EXISTS play_window_end   DATE;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. Play date tracking on tournament_players
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_players
  ADD COLUMN IF NOT EXISTS played_day1_at DATE,
  ADD COLUMN IF NOT EXISTS played_day2_at DATE;

-- ═══════════════════════════════════════════════════════════════════════
-- 3. create_pick_a_pro_tournament — add window params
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
  p_play_window_end      DATE    DEFAULT NULL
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
    play_window_start, play_window_end,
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
    CASE WHEN p_counting_rounds = 'both' THEN 2 ELSE 1 END,
    'setup'
  )
  RETURNING id INTO v_id;

  RETURN QUERY SELECT * FROM tournament_events WHERE id = v_id;
END;
$$;

-- ═══════════════════════════════════════════════════════════════════════
-- 4. submit_pick_a_pro_card — enforce window end, record play date
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION submit_pick_a_pro_card(
  p_player_device_id TEXT,
  p_tournament_id    UUID,
  p_player_id        UUID,
  p_day              INTEGER,
  p_scores           JSONB   -- [{hole_number, gross_score, pick_up, points}]
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem              JSONB;
  v_locked            BOOLEAN;
  v_cr                TEXT;
  v_window_end        DATE;
  v_already_submitted BOOLEAN;
BEGIN
  -- Auth: caller must own this player record
  IF NOT EXISTS (
    SELECT 1 FROM tournament_players
    WHERE id               = p_player_id
      AND player_device_id = p_player_device_id
      AND tournament_id    = p_tournament_id
  ) THEN
    RAISE EXCEPTION 'Not authorized.';
  END IF;

  -- Fetch event state
  SELECT assignment_locked, counting_rounds, play_window_end
    INTO v_locked, v_cr, v_window_end
    FROM tournament_events
   WHERE id = p_tournament_id AND format = 'pick_a_pro';

  IF NOT v_locked THEN
    RAISE EXCEPTION 'Pros must be assigned before submitting a card.';
  END IF;

  -- Enforce play window end (NULL = no window set, allow submission)
  IF v_window_end IS NOT NULL AND CURRENT_DATE > v_window_end THEN
    RAISE EXCEPTION 'The play window has closed. Ask the organizer to extend it.';
  END IF;

  -- Validate day vs counting_rounds
  IF v_cr IN ('sat', 'sun') AND p_day <> 1 THEN
    RAISE EXCEPTION 'Invalid day for this tournament.';
  END IF;
  IF v_cr = 'both' AND p_day NOT IN (1, 2) THEN
    RAISE EXCEPTION 'Invalid day for this tournament.';
  END IF;

  -- Guard: not already submitted for this day
  SELECT CASE WHEN p_day = 1 THEN card_submitted_day1 ELSE card_submitted_day2 END
    INTO v_already_submitted
    FROM tournament_players WHERE id = p_player_id;

  IF v_already_submitted THEN
    RAISE EXCEPTION 'Card already submitted. Ask the organizer to unlock it.';
  END IF;

  -- Upsert all 18 holes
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

  -- Mark submitted and record play date
  IF p_day = 1 THEN
    UPDATE tournament_players
       SET card_submitted_day1 = TRUE,
           played_day1_at      = CURRENT_DATE
     WHERE id = p_player_id;
  ELSE
    UPDATE tournament_players
       SET card_submitted_day2 = TRUE,
           played_day2_at      = CURRENT_DATE
     WHERE id = p_player_id;
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) TO anon, authenticated;
