-- Claim My Spot
-- Members added by hand (or switching phones) can claim their roster row.
-- Code joins are blocked when assignment_locked = TRUE; this flow lets a member
-- identify themselves in the roster and request organizer approval.
-- On approval, player_device_id is updated to the claimant's device;
-- all other player data (pro assignment, handicap, submitted cards) is preserved.

ALTER TABLE tournament_players
    ADD COLUMN IF NOT EXISTS claim_pending_device_id TEXT,
    ADD COLUMN IF NOT EXISTS claim_pending_at         TIMESTAMPTZ;

-- ─── submit_pick_a_pro_claim ─────────────────────────────────────────────────
-- Member submits a claim for a roster row. Only available when assignment_locked.
-- Idempotent: the same device can re-submit (returns current row state).
-- Raises if another device already has a pending claim for the same row.
CREATE OR REPLACE FUNCTION submit_pick_a_pro_claim(
    p_tournament_id UUID,
    p_player_id     UUID,
    p_device_id     TEXT
) RETURNS SETOF tournament_players
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    v_locked          BOOLEAN;
    v_existing_device TEXT;
    v_pending         TEXT;
BEGIN
    SELECT assignment_locked INTO v_locked
    FROM   tournament_events
    WHERE  id = p_tournament_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tournament not found.';
    END IF;
    IF NOT v_locked THEN
        RAISE EXCEPTION 'Spot claims are only available after pros have been assigned.';
    END IF;

    SELECT player_device_id, claim_pending_device_id
    INTO   v_existing_device, v_pending
    FROM   tournament_players
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Player not found in this tournament.';
    END IF;
    -- Already linked to this device — nothing to do.
    IF v_existing_device IS NOT DISTINCT FROM p_device_id THEN
        RAISE EXCEPTION 'This player is already linked to your device.';
    END IF;
    -- A different device has a pending claim — don't overwrite it.
    IF v_pending IS NOT NULL AND v_pending != p_device_id THEN
        RAISE EXCEPTION 'A claim for this player is already awaiting approval.';
    END IF;

    UPDATE tournament_players
    SET    claim_pending_device_id = p_device_id,
           claim_pending_at        = NOW()
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;

    RETURN QUERY
        SELECT * FROM tournament_players
        WHERE  id = p_player_id AND tournament_id = p_tournament_id;
END;
$$;

-- ─── approve_pick_a_pro_claim ────────────────────────────────────────────────
-- Organizer approves a pending claim. Moves claim_pending_device_id → player_device_id.
-- The old device loses edit access. Pro assignment, handicap, and submitted cards
-- are all preserved.
CREATE OR REPLACE FUNCTION approve_pick_a_pro_claim(
    p_organizer_device_id TEXT,
    p_tournament_id       UUID,
    p_player_id           UUID
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    v_organizer TEXT;
    v_pending   TEXT;
BEGIN
    SELECT organizer_device_id INTO v_organizer
    FROM   tournament_events
    WHERE  id = p_tournament_id;

    IF v_organizer IS DISTINCT FROM p_organizer_device_id THEN
        RAISE EXCEPTION 'Only the organizer can approve claims.';
    END IF;

    SELECT claim_pending_device_id INTO v_pending
    FROM   tournament_players
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;

    IF v_pending IS NULL THEN
        RAISE EXCEPTION 'No pending claim for this player.';
    END IF;

    UPDATE tournament_players
    SET    player_device_id          = v_pending,
           claim_pending_device_id   = NULL,
           claim_pending_at          = NULL
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;
END;
$$;

-- ─── deny_pick_a_pro_claim ───────────────────────────────────────────────────
-- Organizer denies a pending claim. Clears claim_pending fields so the member
-- can try again or claim a different row.
CREATE OR REPLACE FUNCTION deny_pick_a_pro_claim(
    p_organizer_device_id TEXT,
    p_tournament_id       UUID,
    p_player_id           UUID
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    v_organizer TEXT;
BEGIN
    SELECT organizer_device_id INTO v_organizer
    FROM   tournament_events
    WHERE  id = p_tournament_id;

    IF v_organizer IS DISTINCT FROM p_organizer_device_id THEN
        RAISE EXCEPTION 'Only the organizer can deny claims.';
    END IF;

    UPDATE tournament_players
    SET    claim_pending_device_id = NULL,
           claim_pending_at        = NULL
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;
END;
$$;

-- ─── unlink_pick_a_pro_device ────────────────────────────────────────────────
-- Organizer unlinks a member's device (clears player_device_id) and also clears
-- any pending claim. The member can then claim their spot from a new device.
CREATE OR REPLACE FUNCTION unlink_pick_a_pro_device(
    p_organizer_device_id TEXT,
    p_tournament_id       UUID,
    p_player_id           UUID
) RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    v_organizer TEXT;
BEGIN
    SELECT organizer_device_id INTO v_organizer
    FROM   tournament_events
    WHERE  id = p_tournament_id;

    IF v_organizer IS DISTINCT FROM p_organizer_device_id THEN
        RAISE EXCEPTION 'Only the organizer can unlink devices.';
    END IF;

    UPDATE tournament_players
    SET    player_device_id          = NULL,
           claim_pending_device_id   = NULL,
           claim_pending_at          = NULL
    WHERE  id = p_player_id AND tournament_id = p_tournament_id;
END;
$$;
