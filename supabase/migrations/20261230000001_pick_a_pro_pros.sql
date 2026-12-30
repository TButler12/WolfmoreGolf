-- Pick a Pro Tournament — Step 5: assignment_locked + batch assign RPC
--
-- tournament_pros and pro_id on tournament_players already exist from
-- migration 20261229000000. This migration adds:
--   • assignment_locked on tournament_events
--   • SECURITY DEFINER RPC to batch-update pro assignments on tournament_players
--     (no organizer UPDATE policy exists on that table, so RPC is required)
-- Lock/unlock operate on tournament_events directly; the existing organizer
-- UPDATE policy (via x-device-id header) covers those writes.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. assignment_locked column
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_events
  ADD COLUMN IF NOT EXISTS assignment_locked BOOLEAN NOT NULL DEFAULT FALSE;

-- ═══════════════════════════════════════════════════════════════════════
-- 2. set_pick_a_pro_assignments
--    Batch-sets pro_id (and pro_assigned_at) on tournament_players rows.
--    p_assignments is a JSON array: [{player_id, pro_id}]
--    pro_id may be null to clear an assignment.
-- ═══════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION set_pick_a_pro_assignments(
  p_organizer_device_id  TEXT,
  p_tournament_id        UUID,
  p_assignments          JSONB
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_elem JSONB;
  v_player_id UUID;
  v_pro_id    UUID;
BEGIN
  -- Security check: p_organizer_device_id (= DeviceID.id from the Swift client)
  -- must match the organizer_device_id stored on the tournament_events row.
  -- This runs inside SECURITY DEFINER so RLS is bypassed; the explicit check
  -- below is the sole authorization gate for this function.
  IF NOT EXISTS (
    SELECT 1 FROM tournament_events
    WHERE id = p_tournament_id
      AND organizer_device_id = p_organizer_device_id
      AND format = 'pick_a_pro'
  ) THEN
    RAISE EXCEPTION 'Not authorized or tournament not found.';
  END IF;

  FOR v_elem IN SELECT jsonb_array_elements(p_assignments)
  LOOP
    v_player_id := (v_elem->>'player_id')::UUID;
    v_pro_id    := CASE WHEN v_elem->>'pro_id' IS NOT NULL
                        THEN (v_elem->>'pro_id')::UUID
                        ELSE NULL END;

    UPDATE tournament_players
       SET pro_id          = v_pro_id,
           pro_assigned_at = CASE WHEN v_pro_id IS NOT NULL THEN now() ELSE NULL END
     WHERE id            = v_player_id
       AND tournament_id = p_tournament_id;
  END LOOP;
END;
$$;
