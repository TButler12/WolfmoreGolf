-- Pick a Pro Tournament — Step 6: member scorecards
--
-- Adds per-day card-submission tracking and two SECURITY DEFINER RPCs:
--   • submit_pick_a_pro_card  — member submits their own 18-hole card
--   • unlock_pick_a_pro_card  — organizer unlocks a submitted card to allow correction
--
-- tournament_hole_scores gains a pick_up BOOLEAN so explicit pickups are
-- distinguished from "not yet entered" (gross_score IS NULL without pick_up).

-- ═══════════════════════════════════════════════════════════════════════
-- 1. pick_up column on tournament_hole_scores
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_hole_scores
  ADD COLUMN IF NOT EXISTS pick_up BOOLEAN NOT NULL DEFAULT FALSE;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. Per-day card submission tracking on tournament_players
--    card_submitted_day1 = Saturday card, card_submitted_day2 = Sunday card.
--    For sat/sun tournaments only day1 is used; day2 is always FALSE.
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_players
  ADD COLUMN IF NOT EXISTS card_submitted_day1 BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS card_submitted_day2 BOOLEAN NOT NULL DEFAULT FALSE;

-- ═══════════════════════════════════════════════════════════════════════
-- 3. submit_pick_a_pro_card
--    Auth: p_player_device_id must match tournament_players.player_device_id.
--    Guards: assignments locked, day valid for counting_rounds, card not
--    already submitted.
--    Action: upserts all 18 hole rows; sets card_submitted_day1/2.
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
  v_elem   JSONB;
  v_locked BOOLEAN;
  v_cr     TEXT;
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

  -- Check assignments locked + get counting_rounds
  SELECT assignment_locked, counting_rounds
    INTO v_locked, v_cr
    FROM tournament_events
   WHERE id = p_tournament_id AND format = 'pick_a_pro';

  IF NOT v_locked THEN
    RAISE EXCEPTION 'Pros must be assigned before submitting a card.';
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

  -- Mark card as submitted
  IF p_day = 1 THEN
    UPDATE tournament_players SET card_submitted_day1 = TRUE WHERE id = p_player_id;
  ELSE
    UPDATE tournament_players SET card_submitted_day2 = TRUE WHERE id = p_player_id;
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_pick_a_pro_card(TEXT, UUID, UUID, INTEGER, JSONB) TO anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════
-- 4. unlock_pick_a_pro_card (organizer only)
--    Auth: p_organizer_device_id must match tournament_events.organizer_device_id.
--    Action: deletes hole scores for player+day; clears submission flag.
--    Idempotent — silently succeeds if card was not submitted.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION unlock_pick_a_pro_card(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_player_id           UUID,
  p_day                 INTEGER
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

  -- Delete hole scores for this player+day so member can re-enter
  DELETE FROM tournament_hole_scores
   WHERE tournament_player_id = p_player_id
     AND tournament_id        = p_tournament_id
     AND day                  = p_day;

  -- Clear submission flag
  IF p_day = 1 THEN
    UPDATE tournament_players SET card_submitted_day1 = FALSE WHERE id = p_player_id;
  ELSE
    UPDATE tournament_players SET card_submitted_day2 = FALSE WHERE id = p_player_id;
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.unlock_pick_a_pro_card(TEXT, UUID, UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unlock_pick_a_pro_card(TEXT, UUID, UUID, INTEGER) TO anon, authenticated;
