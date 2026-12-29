-- Pick a Pro Tournament — Step 1: database schema
--
-- All changes to existing tables are additive and nullable. Existing club
-- events (format = 'standard') are unaffected. New tables follow the same
-- x-device-id RLS pattern as the base tournament schema.

-- ═══════════════════════════════════════════════════════════════════════
-- 1. tournament_pros — pro roster per tournament
--    Created first so tournament_players.pro_id can reference it.
-- ═══════════════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS tournament_pros (
  id                   UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id        UUID        NOT NULL REFERENCES tournament_events(id) ON DELETE CASCADE,
  name                 TEXT        NOT NULL,
  made_cut             BOOLEAN     NOT NULL DEFAULT TRUE,
  withdrew_after_hole  INTEGER,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS tournament_pros_tournament_id_idx
  ON tournament_pros (tournament_id);

-- ═══════════════════════════════════════════════════════════════════════
-- 2. tournament_pro_hole_scores — organizer-entered gross scores per hole
-- ═══════════════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS tournament_pro_hole_scores (
  id                   UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  tournament_id        UUID        NOT NULL REFERENCES tournament_events(id) ON DELETE CASCADE,
  pro_id               UUID        NOT NULL REFERENCES tournament_pros(id)   ON DELETE CASCADE,
  day                  INTEGER     NOT NULL,
  hole_number          INTEGER     NOT NULL CHECK (hole_number BETWEEN 1 AND 18),
  gross_score          INTEGER     NOT NULL,
  entered_by_device_id TEXT        NOT NULL,
  entered_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tournament_id, pro_id, day, hole_number)
);

-- ═══════════════════════════════════════════════════════════════════════
-- 3. tournament_events — Pick a Pro columns
-- ═══════════════════════════════════════════════════════════════════════
-- format:          'standard' (all existing rows) | 'pick_a_pro'
-- counting_rounds: 'sat' | 'sun' | 'both'
-- points_scale:    WolfMore formula: max(0, par+1−net) capped at 4
--                  NOT standard Stableford (par+2−net)
-- tour_*:          the real-world pro tournament being shadowed
-- max_entries:     soft cap; organizer can override
-- status already exists on this table — not added here

ALTER TABLE tournament_events
  ADD COLUMN IF NOT EXISTS format           TEXT    NOT NULL DEFAULT 'standard',
  ADD COLUMN IF NOT EXISTS counting_rounds  TEXT,
  ADD COLUMN IF NOT EXISTS points_scale     JSONB   NOT NULL DEFAULT
        '{"bogey_or_worse":0,"par":1,"birdie":2,"eagle":3,"albatross":4}'::jsonb,
  ADD COLUMN IF NOT EXISTS tour_event_name  TEXT,
  ADD COLUMN IF NOT EXISTS tour_course_name TEXT,
  ADD COLUMN IF NOT EXISTS tour_pars        INTEGER[],
  ADD COLUMN IF NOT EXISTS max_entries      INTEGER NOT NULL DEFAULT 60;

-- ═══════════════════════════════════════════════════════════════════════
-- 4. tournament_players — home course + pro assignment
-- ═══════════════════════════════════════════════════════════════════════
-- home_course_*:   stored at join time; locked once organizer assigns pros
-- pro_id:          FK → tournament_pros; set by organizer after the cut
-- pro_assigned_at: timestamp when organizer locked the assignment

ALTER TABLE tournament_players
  ADD COLUMN IF NOT EXISTS home_course_name TEXT,
  ADD COLUMN IF NOT EXISTS home_course_pars INTEGER[],
  ADD COLUMN IF NOT EXISTS home_course_hcs  INTEGER[],
  ADD COLUMN IF NOT EXISTS pro_id           UUID REFERENCES tournament_pros(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS pro_assigned_at  TIMESTAMPTZ;

-- ═══════════════════════════════════════════════════════════════════════
-- 5. RLS — tournament_pros
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_pros ENABLE ROW LEVEL SECURITY;

CREATE POLICY "public read tournament_pros"
  ON tournament_pros FOR SELECT
  USING (TRUE);

CREATE POLICY "organizer write tournament_pros"
  ON tournament_pros FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.organizer_device_id = nullif(
          current_setting('request.headers', true)::jsonb->>'x-device-id', ''
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.organizer_device_id = nullif(
          current_setting('request.headers', true)::jsonb->>'x-device-id', ''
        )
    )
  );

-- ═══════════════════════════════════════════════════════════════════════
-- 6. RLS — tournament_pro_hole_scores
-- ═══════════════════════════════════════════════════════════════════════

ALTER TABLE tournament_pro_hole_scores ENABLE ROW LEVEL SECURITY;

CREATE POLICY "public read tournament_pro_hole_scores"
  ON tournament_pro_hole_scores FOR SELECT
  USING (TRUE);

CREATE POLICY "organizer write tournament_pro_hole_scores"
  ON tournament_pro_hole_scores FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.organizer_device_id = nullif(
          current_setting('request.headers', true)::jsonb->>'x-device-id', ''
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.organizer_device_id = nullif(
          current_setting('request.headers', true)::jsonb->>'x-device-id', ''
        )
    )
  );

-- ═══════════════════════════════════════════════════════════════════════
-- 7. RLS — tournament_players: member may update own home course
--    Scoped to pick_a_pro events in 'setup' status (before pros assigned).
-- ═══════════════════════════════════════════════════════════════════════

CREATE POLICY "member update own home course"
  ON tournament_players FOR UPDATE
  USING (
    player_device_id = nullif(
      current_setting('request.headers', true)::jsonb->>'x-device-id', ''
    )
    AND EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.format = 'pick_a_pro'
        AND e.status = 'setup'
    )
  )
  WITH CHECK (
    player_device_id = nullif(
      current_setting('request.headers', true)::jsonb->>'x-device-id', ''
    )
    AND EXISTS (
      SELECT 1 FROM tournament_events e
      WHERE e.id = tournament_id
        AND e.format = 'pick_a_pro'
        AND e.status = 'setup'
    )
  );
