-- Pick a Pro: Finalize Pro Scores
--
-- Adds pro_scores_finalized flag to tournament_events with timestamp + actor logging.
-- upsert_pro_round_scores is blocked once scores are finalized.
-- Two new RPCs: finalize_pro_scores and unfinalize_pro_scores.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. Schema: finalized flag + audit columns
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_events
  ADD COLUMN IF NOT EXISTS pro_scores_finalized    BOOLEAN     NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS pro_scores_finalized_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pro_scores_finalized_by TEXT;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. upsert_pro_round_scores — block if pro_scores_finalized
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION upsert_pro_round_scores(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID,
  p_pro_id              UUID,
  p_day                 INTEGER,
  p_scores              JSONB,
  p_withdrew_after_hole INTEGER DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem      JSONB;
  v_status    TEXT;
  v_finalized BOOLEAN;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                  = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format              = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized.';
  END IF;

  SELECT status, pro_scores_finalized
    INTO v_status, v_finalized
    FROM tournament_events
   WHERE id = p_tournament_id;

  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Event is closed. Pro scores cannot be changed.';
  END IF;

  IF v_finalized THEN
    RAISE EXCEPTION 'Pro scores are finalized. Unfinalize first to make changes.';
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

-- ═══════════════════════════════════════════════════════════════════════
-- 3. finalize_pro_scores
--    Sets pro_scores_finalized = TRUE and records who/when.
--    Blocked if already finalized or event is closed.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION finalize_pro_scores(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_status    TEXT;
  v_finalized BOOLEAN;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                  = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format              = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  SELECT status, pro_scores_finalized
    INTO v_status, v_finalized
    FROM tournament_events
   WHERE id = p_tournament_id;

  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Event is closed.';
  END IF;

  IF v_finalized THEN
    RAISE EXCEPTION 'Pro scores are already finalized.';
  END IF;

  UPDATE tournament_events
     SET pro_scores_finalized    = TRUE,
         pro_scores_finalized_at = now(),
         pro_scores_finalized_by = p_organizer_device_id
   WHERE id = p_tournament_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.finalize_pro_scores(TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finalize_pro_scores(TEXT, UUID) TO anon, authenticated;

-- ═══════════════════════════════════════════════════════════════════════
-- 4. unfinalize_pro_scores
--    Clears pro_scores_finalized (organizer confirmed in app).
--    Blocked if event is closed.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION unfinalize_pro_scores(
  p_organizer_device_id TEXT,
  p_tournament_id       UUID
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_status TEXT;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id                  = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format              = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  SELECT status INTO v_status FROM tournament_events WHERE id = p_tournament_id;

  IF v_status = 'closed' THEN
    RAISE EXCEPTION 'Event is closed. Scores cannot be unlocked.';
  END IF;

  UPDATE tournament_events
     SET pro_scores_finalized    = FALSE,
         pro_scores_finalized_at = NULL,
         pro_scores_finalized_by = NULL
   WHERE id = p_tournament_id;
END;
$$;

REVOKE ALL    ON FUNCTION public.unfinalize_pro_scores(TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unfinalize_pro_scores(TEXT, UUID) TO anon, authenticated;
