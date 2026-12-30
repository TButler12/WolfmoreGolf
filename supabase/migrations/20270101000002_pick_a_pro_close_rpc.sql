-- Organizer-only RPC to close a Pick a Pro tournament.
-- Sets status = 'closed', which locks all further card and pro-score edits
-- (enforced by the existing submit_pick_a_pro_card and upsert_pro_round_scores RPCs).

CREATE OR REPLACE FUNCTION close_pick_a_pro_tournament(
    p_organizer_device_id TEXT,
    p_tournament_id       UUID
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM tournament_events
        WHERE id                  = p_tournament_id
          AND organizer_device_id = p_organizer_device_id
          AND format              = 'pick_a_pro'
          AND status             <> 'closed'
    ) THEN
        RAISE EXCEPTION 'Not authorized, event not found, or already closed.';
    END IF;

    UPDATE tournament_events
    SET status = 'closed'
    WHERE id = p_tournament_id;
END;
$$;
