-- Pick a Pro Tournament — Step 2: Create + Join RPCs, group column
--
-- Adds two SECURITY DEFINER RPCs (since tournament_events has no public INSERT
-- policy and tournament_players has no member self-INSERT policy).
-- Also adds pick_a_pro_group for member flight/group assignment.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. pick_a_pro_group column on tournament_players
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_players
  ADD COLUMN IF NOT EXISTS pick_a_pro_group TEXT;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. create_pick_a_pro_tournament
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION create_pick_a_pro_tournament(
  p_organizer_device_id  TEXT,
  p_name                 TEXT,
  p_tour_event_name      TEXT,
  p_tour_course_name     TEXT,
  p_tour_pars            INTEGER[],
  p_counting_rounds      TEXT,
  p_points_scale         JSONB,
  p_max_entries          INTEGER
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
    CASE WHEN p_counting_rounds = 'both' THEN 2 ELSE 1 END,
    'setup'
  )
  RETURNING id INTO v_id;

  RETURN QUERY SELECT * FROM tournament_events WHERE id = v_id;
END;
$$;

-- ═══════════════════════════════════════════════════════════════════════
-- 3. join_pick_a_pro_tournament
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
  v_tournament_id  UUID;
  v_max_entries    INTEGER;
  v_current_count  INTEGER;
  v_player_id      UUID;
BEGIN
  SELECT id, max_entries
    INTO v_tournament_id, v_max_entries
    FROM tournament_events
   WHERE code = upper(p_code)
     AND format = 'pick_a_pro'
     AND status = 'setup';

  IF v_tournament_id IS NULL THEN
    RAISE EXCEPTION 'Tournament not found or not accepting entries.';
  END IF;

  SELECT COUNT(*) INTO v_current_count
    FROM tournament_players
   WHERE tournament_id = v_tournament_id;

  IF v_current_count >= v_max_entries THEN
    RAISE EXCEPTION 'Tournament is full (% / % entries).', v_current_count, v_max_entries;
  END IF;

  IF EXISTS (
    SELECT 1 FROM tournament_players
     WHERE tournament_id = v_tournament_id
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
