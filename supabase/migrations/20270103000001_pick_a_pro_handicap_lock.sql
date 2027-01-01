-- Pick a Pro: Lock member handicap at assignment lock; block code joins after lock
--
-- 1. tournament_players gains handicap_overridden_by + _at for audit logging.
-- 2. New RPC update_member_handicap: organizer-only post-lock handicap edit with logging.
-- 3. join_pick_a_pro_tournament updated to block if assignment_locked = TRUE.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. Schema: handicap override audit columns
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_players
  ADD COLUMN IF NOT EXISTS handicap_overridden_by TEXT,
  ADD COLUMN IF NOT EXISTS handicap_overridden_at TIMESTAMPTZ;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. update_member_handicap
--    Organizer-only. Requires assignment_locked = TRUE (handicap is
--    otherwise editable at join time). Records who changed it and when.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION update_member_handicap(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_player_id           UUID,
  p_handicap            FLOAT8
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_locked BOOLEAN;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                  = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format              = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  SELECT assignment_locked INTO v_locked
    FROM tournament_events WHERE id = p_tournament_id;

  IF NOT v_locked THEN
    RAISE EXCEPTION 'Assignments must be locked before overriding a handicap.';
  END IF;

  IF p_handicap < -10 OR p_handicap > 54 THEN
    RAISE EXCEPTION 'Handicap must be between -10 and 54.';
  END IF;

  UPDATE tournament_players
     SET handicap              = p_handicap,
         handicap_overridden_by = p_organizer_device_id,
         handicap_overridden_at = now()
   WHERE id = p_player_id AND tournament_id = p_tournament_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Player not found in this tournament.';
  END IF;
END;
$$;

REVOKE ALL    ON FUNCTION public.update_member_handicap(TEXT, UUID, UUID, FLOAT8) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_member_handicap(TEXT, UUID, UUID, FLOAT8) TO anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════
-- 3. join_pick_a_pro_tournament — block if assignment_locked = TRUE
--    Organizer can still add members by hand via direct insert (admin path).
--    Code-join via this RPC is blocked once the organizer has locked pros.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION join_pick_a_pro_tournament(
  p_code              TEXT,
  p_player_device_id  TEXT,
  p_player_name       TEXT,
  p_handicap          FLOAT8,
  p_home_course_name  TEXT,
  p_home_course_pars  INTEGER[],
  p_home_course_hcs   INTEGER[]
) RETURNS SETOF tournament_players
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_tournament_id   UUID;
  v_max_entries     INTEGER;
  v_assignment_locked BOOLEAN;
  v_current_count   INTEGER;
  v_player_id       UUID;
BEGIN
  SELECT id, max_entries, assignment_locked
    INTO v_tournament_id, v_max_entries, v_assignment_locked
    FROM tournament_events
   WHERE code   = upper(p_code)
     AND format = 'pick_a_pro'
     AND status = 'setup';

  IF v_tournament_id IS NULL THEN
    RAISE EXCEPTION 'Tournament not found or not accepting entries.';
  END IF;

  IF v_assignment_locked THEN
    RAISE EXCEPTION 'Pros have been assigned. New members can no longer join with a code — contact the organiser.';
  END IF;

  SELECT COUNT(*) INTO v_current_count
    FROM tournament_players
   WHERE tournament_id = v_tournament_id;

  IF v_current_count >= v_max_entries THEN
    RAISE EXCEPTION 'Tournament is full (% / % entries).', v_current_count, v_max_entries;
  END IF;

  IF EXISTS (
    SELECT 1 FROM tournament_players
     WHERE tournament_id   = v_tournament_id
       AND player_device_id = p_player_device_id
  ) THEN
    RAISE EXCEPTION 'You have already joined this tournament.';
  END IF;

  INSERT INTO tournament_players (
    tournament_id, player_device_id, player_name, handicap,
    home_course_name, home_course_pars, home_course_hcs
  ) VALUES (
    v_tournament_id, p_player_device_id, p_player_name, p_handicap,
    p_home_course_name, p_home_course_pars, p_home_course_hcs
  )
  RETURNING id INTO v_player_id;

  RETURN QUERY SELECT * FROM tournament_players WHERE id = v_player_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.join_pick_a_pro_tournament(TEXT, TEXT, TEXT, FLOAT8, TEXT, INTEGER[], INTEGER[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_pick_a_pro_tournament(TEXT, TEXT, TEXT, FLOAT8, TEXT, INTEGER[], INTEGER[]) TO anon, authenticated;
