-- Pick a Pro — Pro score entry RPC + window-start fix
--
-- 1. Fix submit_pick_a_pro_card: also reject submissions before play_window_start.
-- 2. Add upsert_pro_round_scores: organizer enters/edits 18 gross scores for a pro.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. submit_pick_a_pro_card — also enforce play_window_start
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
  v_cr                TEXT;
  v_window_start      DATE;
  v_window_end        DATE;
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

  SELECT assignment_locked, counting_rounds, play_window_start, play_window_end
    INTO v_locked, v_cr, v_window_start, v_window_end
    FROM tournament_events
   WHERE id = p_tournament_id AND format = 'pick_a_pro';

  IF NOT v_locked THEN
    RAISE EXCEPTION 'Pros must be assigned before submitting a card.';
  END IF;

  IF v_window_start IS NOT NULL AND CURRENT_DATE < v_window_start THEN
    RAISE EXCEPTION 'The play window has not opened yet.';
  END IF;

  IF v_window_end IS NOT NULL AND CURRENT_DATE > v_window_end THEN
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

  IF p_day = 1 THEN
    UPDATE tournament_players
       SET card_submitted_day1 = TRUE, played_day1_at = CURRENT_DATE
     WHERE id = p_player_id;
  ELSE
    UPDATE tournament_players
       SET card_submitted_day2 = TRUE, played_day2_at = CURRENT_DATE
     WHERE id = p_player_id;
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) TO anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. upsert_pro_round_scores
--    Auth: p_organizer_device_id must match tournament_events.organizer_device_id.
--    Upserts all submitted hole scores for one pro+day.
--    Also updates tournament_pros.withdrew_after_hole (NULL = no withdrawal).
--    Blocked on events with status = 'closed'.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION upsert_pro_round_scores(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_pro_id              UUID,
  p_day                 INTEGER,
  p_scores              JSONB,       -- [{hole_number, gross_score}]
  p_withdrew_after_hole INTEGER DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem   JSONB;
  v_status TEXT;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format            = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized.';
  END IF;

  SELECT status INTO v_status FROM tournament_events WHERE id = p_tournament_id;
  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Event is closed. Pro scores cannot be changed.';
  END IF;

  FOR v_elem IN SELECT jsonb_array_elements(p_scores)
  LOOP
    INSERT INTO tournament_pro_hole_scores (
      tournament_id, pro_id, day, hole_number, gross_score, entered_by_device_id
    ) VALUES (
      p_tournament_id,
      p_pro_id,
      p_day,
      (v_elem->>'hole_number')::INTEGER,
      (v_elem->>'gross_score')::INTEGER,
      p_organizer_device_id
    )
    ON CONFLICT (tournament_id, pro_id, day, hole_number) DO UPDATE
      SET gross_score          = EXCLUDED.gross_score,
          entered_by_device_id = EXCLUDED.entered_by_device_id,
          entered_at           = now();
  END LOOP;

  UPDATE tournament_pros
     SET withdrew_after_hole = p_withdrew_after_hole
   WHERE id = p_pro_id AND tournament_id = p_tournament_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.upsert_pro_round_scores(TEXT, UUID, UUID, INTEGER, JSONB, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.upsert_pro_round_scores(TEXT, UUID, UUID, INTEGER, JSONB, INTEGER) TO anon, authenticated;
