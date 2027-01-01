# Release Checklist — 3.4.0 (custom-courses branch)

## Step 1 — Back up prod

Before touching the production database, trigger a manual backup:

1. Open the Supabase dashboard → project **WolfMoreGolf** → **Settings → Database**
2. Confirm Point-in-Time Recovery (PITR) is enabled — if not, take a manual snapshot from the **Backups** tab
3. Note the current timestamp so you have a known-good restore point

## Step 2 — Database (prod: WolfMoreGolf / gxkzhdnqihbdwbfqpepn)

> **WARNING — read before touching prod**
>
> * **Never use `--include-all`** on prod. It would attempt to run every local
>   migration file against prod, including the base schema migration, which
>   would try to recreate tables that already exist and have live data.
> * Before running `db push`, always run `--dry-run` first (see below).
>   If the dry-run lists anything other than the five migrations in Step 2c,
>   **stop** and investigate before proceeding. (The Pick a Pro migration
>   `20261229000000` belongs to the next release — it must not appear here.)
> * Run the repair commands in Step 2b *before* `db push`. They must be
>   recorded in `schema_migrations` first so `db push` skips them.

### Why repairs are needed

Prod's migration history starts at `20260713163000` — the base schema was
hand-built before migration tracking was set up. Several later migrations
(`20261205000000`, `20261206000000`) also backfilled objects that were already
created on prod by hand. All three need to be marked applied so `db push`
doesn't try to run them.

### 2a — Link to prod

```bash
supabase link --project-ref gxkzhdnqihbdwbfqpepn --yes
```

Verify the linked project before every command:

```bash
supabase projects list
# wolfmore-staging should show linked:false
# WolfMoreGolf      should show linked:true
```

### 2b — Mark hand-applied migrations as already done

```bash
supabase migration repair --status applied 20200101000000 --linked
supabase migration repair --status applied 20261205000000 --linked
supabase migration repair --status applied 20261206000000 --linked
supabase migration repair --status applied 20261207000000 --linked
supabase migration repair --status applied 20261208000000 --linked
supabase migration repair --status applied 20261209000000 --linked
```

What each one covers:
- `20200101000000` base_schema — prod schema was created by hand before the
  migration system existed; also creates `ai_summary_conversion` and
  `ai_summary_daily` as VIEWS (the migration file creates them as tables
  to match the base schema; the view conversion is handled by 20261208000000).
- `20261205000000` backfill_prod_objects — functions, trigger, RLS policies
  that were already added to prod by hand during the Nov 2026 staging setup.
- `20261206000000` realtime_publication — replica identity and publication
  membership for `wolf_sessions`, `wolf_hole_results`,
  `remote_nassau_hole_scores`, already correct on prod.
- `20261207000000` wolf_hole_results_unique — adds `UNIQUE(session_id, hole)`
  to `wolf_hole_results`; prod has the equivalent as a bare unique index.
- `20261209000000` wolf_hole_results_rename_index — renames staging's
  constraint to the bare unique index `wolf_hole_results_session_hole_key`,
  matching prod's name and kind exactly.
- `20261208000000` base_schema_constraints — 14 UNIQUE/FK/PK constraints and
  1 performance index that prod had from hand-setup but the base_schema
  migration never captured; also converts `ai_summary_conversion` and
  `ai_summary_daily` from stub tables to the views prod has. All already
  present on prod.

### 2c — Dry-run: confirm exactly five migrations will push

```bash
supabase db push --dry-run --linked
```

Expected output — exactly these five, in this order:

```
 • 20261201000000_course_snapshot.sql
 • 20261202000000_create_club_event_snapshot_rpc.sql
 • 20261203000000_setup_group_version_gate.sql
 • 20261204000000_course_source.sql
 • 20261223000000_nassau_course_data.sql
```

**If anything else appears in the dry-run output, stop.** Do not push.
Investigate why the unexpected migration is listed before continuing.

### 2d — Push the five new-feature migrations

```bash
supabase db push --linked
```

What each migration does to prod's schema:

| Migration | Change |
|---|---|
| `20261201000000` | `ALTER TABLE tournament_events ADD COLUMN course_pars int[], course_handicaps int[]` |
| `20261202000000` | Drop 13-param `create_club_event`; replace with 15-param version (adds `p_course_pars`, `p_course_handicaps`) |
| `20261203000000` | Rewrite `setup_club_event_group` and `submit_club_event_card` with build-80 app-version gate on `course_pars IS NOT NULL` |
| `20261204000000` | `ADD COLUMN course_source TEXT NOT NULL DEFAULT 'builtin'`; replace with 16-param `create_club_event`; update version gate RPCs to check `course_source = 'imported'`; replace `group scorer insert/update score` RLS policies on `tournament_hole_scores` |
| `20261223000000` | `ALTER TABLE matches ADD COLUMN pars_a INTEGER[], hcs_a INTEGER[], pars_b INTEGER[], hcs_b INTEGER[], host_hc INTEGER, joiner_hc INTEGER` |

### 2e — Re-link to staging when done

```bash
supabase link --project-ref gzepjvibkcnmejizjmql --yes
```

## Step 3 — Code

- [ ] Merge `custom-courses` into `main`
- [ ] Archive the release build in Xcode (WolfmoreGolf scheme, Any iOS Device)
- [ ] All tests green before submit

## Step 4 — TestFlight smoke test against prod

Install the archived build on two devices via TestFlight and confirm against the prod database:

- [ ] Remote Nassau 1v1: create a match on one device, join on the other — confirm paired-hole number shows in header, results cards update live, money tallies correctly
- [ ] Best Ball 2v2: create on one device, join on the other — confirm paired holes, waiting-note shows player names (not course name), results cards show front/back/overall/total once both sides score

## Step 5 — App Store

- [ ] Upload build via Xcode Organizer
- [ ] In App Store Connect, paste the What's New text below
- [ ] Submit for review

### What's New text

```
Remote matches across different courses now pair holes and strokes accurately, even when your opponent's course isn't in your library. Results update live for both players.
New results cards for Nassau and Best Ball: clearer front, back, overall and money at a glance, with no cut-off text.
Best Ball 2v2: fixed results not appearing for some courses, and shows who you're waiting on.
New join screen for remote Nassau shows both courses and the handicap difference before you accept.
If your opponent is on an older version and their course isn't in your library, results stay hidden until you both finish each nine. Update to get live results.
Plus handicap support, 9-hole match play fixes and new courses.
```

## Step 6 — Smoke test on prod

- [ ] Create a Club Event with a built-in course — confirm old App Store builds can still join
- [ ] Create a Club Event with an imported course — confirm old builds are blocked with "Please update WolfMore Golf"
- [ ] Go Live / Watch: confirm Live tab updates in real time (wolf_sessions + wolf_hole_results in realtime publication)
- [ ] Event Board: confirm match_status appears correctly

---

# Release 3.5.0 — Pick a Pro Tournament

## Step 1 — Back up prod

Before touching the production database, trigger a manual backup:

1. Open the Supabase dashboard → project **WolfMoreGolf** → **Settings → Database**
2. Confirm Point-in-Time Recovery (PITR) is enabled — if not, take a manual snapshot from the **Backups** tab
3. Note the current timestamp so you have a known-good restore point

## Step 2 — Database (prod: WolfMoreGolf / gxkzhdnqihbdwbfqpepn)

> **Run after 3.4.0 is live on the App Store.**
>
> No repair commands needed — all eleven Pick a Pro migrations are genuine new
> migrations that were never hand-applied to prod.
>
> * Before running `db push`, always run `--dry-run` first (see below).
>   If the dry-run lists anything other than the eleven migrations in Step 2c,
>   **stop** and investigate before proceeding.

### 2a — Link to prod

```bash
supabase link --project-ref gxkzhdnqihbdwbfqpepn --yes
```

Verify the linked project before every command:

```bash
supabase projects list
# wolfmore-staging should show linked:false
# WolfMoreGolf      should show linked:true
```

### 2b — Dry-run: confirm exactly fifteen migrations will push

```bash
supabase db push --dry-run --linked
```

Expected output — exactly these fourteen, in this order:

```
 • 20261229000000_pick_a_pro_schema.sql
 • 20261230000001_pick_a_pro_pros.sql
 • 20261231000000_pick_a_pro_scorecards.sql
 • 20270101000000_pick_a_pro_play_window.sql
 • 20270101000001_pick_a_pro_pro_scores_rpc.sql
 • 20270101000002_pick_a_pro_close_rpc.sql
 • 20270101000003_pick_a_pro_edit_window.sql
 • 20270102000000_pick_a_pro_close_guards.sql
 • 20270102000001_pick_a_pro_reassign_guard.sql
 • 20270102000002_pick_a_pro_edit_tour_pars.sql
 • 20270102000003_pick_a_pro_time_zone.sql
 • 20270103000000_pick_a_pro_finalize_scores.sql
 • 20270103000001_pick_a_pro_handicap_lock.sql
 • 20270103000002_pick_a_pro_window_30day.sql
 • 20270103000003_pick_a_pro_claim.sql
```

**If anything else appears, stop and investigate before proceeding.**

### 2c — Push the fifteen Pick a Pro migrations

```bash
supabase db push --linked
```

| Migration | Change |
|---|---|
| `20261229000000` | `CREATE TABLE tournament_pros`, `CREATE TABLE tournament_pro_hole_scores`; `ALTER TABLE tournament_events ADD COLUMN format, counting_rounds, points_scale, tour_event_name, tour_course_name, tour_pars, max_entries`; `ALTER TABLE tournament_players ADD COLUMN home_course_name, home_course_pars, home_course_hcs, pro_id, pro_assigned_at`; RLS on new tables + member home-course update policy |
| `20261230000001` | `ALTER TABLE tournament_events ADD COLUMN assignment_locked BOOLEAN DEFAULT FALSE`; `CREATE FUNCTION set_pick_a_pro_assignments` SECURITY DEFINER — batch-sets `pro_id`/`pro_assigned_at` on `tournament_players` after verifying `organizer_device_id` matches the caller |
| `20261231000000` | `ALTER TABLE tournament_hole_scores ADD COLUMN pick_up BOOLEAN DEFAULT FALSE`; `ALTER TABLE tournament_players ADD COLUMN card_submitted_day1, card_submitted_day2 BOOLEAN DEFAULT FALSE`; `CREATE FUNCTION submit_pick_a_pro_card` SECURITY DEFINER — member submits 18-hole card, verifies player ownership + assignments locked; `CREATE FUNCTION unlock_pick_a_pro_card` SECURITY DEFINER — organizer unlocks a submitted card to allow correction |
| `20270101000000` | `ALTER TABLE tournament_events ADD COLUMN play_window_start DATE, play_window_end DATE`; `ALTER TABLE tournament_players ADD COLUMN played_day1_at DATE, played_day2_at DATE`; replace `create_pick_a_pro_tournament` to accept window params; replace `submit_pick_a_pro_card` to enforce window end and record play date |
| `20270101000001` | Fixes `submit_pick_a_pro_card` to also block submissions before `play_window_start`; `CREATE FUNCTION upsert_pro_round_scores` SECURITY DEFINER — organizer upserts 18-hole pro scores into `tournament_pro_hole_scores` with optional `withdrew_after_hole`; already blocks on `status = 'closed'` |
| `20270101000002` | `CREATE FUNCTION close_pick_a_pro_tournament` SECURITY DEFINER — sets `status = 'closed'`, verified against `organizer_device_id` |
| `20270101000003` | `CREATE FUNCTION update_pick_a_pro_play_window` SECURITY DEFINER — organizer updates `play_window_start`/`play_window_end` after creation; validates end ≥ start |
| `20270102000000` | Replaces `submit_pick_a_pro_card` to add `status = 'closed'` guard; replaces `unlock_pick_a_pro_card` to add `status = 'closed'` guard |
| `20270102000001` | Replaces `set_pick_a_pro_assignments` to block reassignment if any pro scores exist for the tournament |
| `20270102000002` | `CREATE FUNCTION update_pick_a_pro_tour_pars` SECURITY DEFINER — organizer updates the 18-hole tour pars after creation; validates count = 18, each par 3–5; leaderboard recomputes automatically on next load |
| `20270102000003` | `ALTER TABLE tournament_events ADD COLUMN time_zone TEXT NOT NULL DEFAULT 'UTC'`; extends `create_pick_a_pro_tournament` with `p_time_zone`; rewrites `submit_pick_a_pro_card` window checks to use `(now() AT TIME ZONE v_time_zone)::date` and records `played_dayX_at` in the same timezone |
| `20270103000000` | `ALTER TABLE tournament_events ADD COLUMN pro_scores_finalized BOOLEAN NOT NULL DEFAULT FALSE, pro_scores_finalized_at TIMESTAMPTZ, pro_scores_finalized_by TEXT`; replaces `upsert_pro_round_scores` to block edits when `pro_scores_finalized = TRUE`; `CREATE FUNCTION finalize_pro_scores` SECURITY DEFINER — organizer locks pro scores; `CREATE FUNCTION unfinalize_pro_scores` SECURITY DEFINER — organizer unlocks with audit log |
| `20270103000001` | `ALTER TABLE tournament_players ADD COLUMN handicap_overridden_by TEXT, handicap_overridden_at TIMESTAMPTZ`; `CREATE FUNCTION update_member_handicap` SECURITY DEFINER — organizer overrides a member's handicap post-lock (logged); replaces `join_pick_a_pro_tournament` to block code joins when `assignment_locked = TRUE` |
| `20270103000002` | Replaces `update_pick_a_pro_play_window` and `create_pick_a_pro_tournament` to enforce `(p_window_end - p_window_start) > 30` raises an exception |
| `20270103000003` | `ALTER TABLE tournament_players ADD COLUMN claim_pending_device_id TEXT, claim_pending_at TIMESTAMPTZ`; `CREATE FUNCTION submit_pick_a_pro_claim` — member submits device-claim request after lock; `CREATE FUNCTION approve_pick_a_pro_claim` — organizer approves (moves pending device → player_device_id, preserves pro/handicap/cards); `CREATE FUNCTION deny_pick_a_pro_claim` — organizer denies; `CREATE FUNCTION unlink_pick_a_pro_device` — organizer clears device access |

### 2d — Re-link to staging when done

```bash
supabase link --project-ref gzepjvibkcnmejizjmql --yes
```

## Step 3 — Code

- [ ] Merge `custom-courses` into `main` (already on `main` — verify no open PRs ahead of this)
- [ ] Archive the release build in Xcode (WolfmoreGolf scheme, Any iOS Device) — build number **84**, version **3.5.0**
- [ ] All tests green before submit

## Step 4 — Rehearsal smoke test against prod

After the DB push and TestFlight install, run this sequence against prod to confirm end-to-end before App Store submission:

1. **Create event** — organizer device; format Pick a Pro; counting rounds = Both (Sat & Sun); play window includes today; max entries = 10; add 3 tour pros
2. **Join ×3** — three member devices (one with a plus handicap, e.g. −2); each selects their home course
3. **Random Draw** — organizer taps Random Draw; confirm all three members show a pro name
4. **Lock assignments** — organizer locks; verify members can no longer change home course
5. **Submit Round 1 card** — member 1 submits a full 18-hole card for Round 1 (include at least one Pickup hole)
6. **Submit Round 2 card** — member 2 submits a full 18-hole card for Round 2
7. **Enter Sat pro scores** — organizer enters 18-hole scores for all three pros for Saturday (mark one pro as WD after hole 9)
8. **Enter Sun pro scores** — organizer enters 18-hole scores for all three pros for Sunday
9. **Leaderboard check (hand)** — pick one team and verify: member net Stableford + pro Stableford = displayed team total; tiebreaker order is correct; WD pro holes filled with par for the remaining holes
10. **Close event** — organizer closes; confirm:
    - Members see "event closed" on card row; submit/unlock is blocked
    - Organizer sees pro score entry blocked
    - Leaderboard shows "No card" in red for any member who never submitted; they appear below all ranked teams
11. **Post-close edit check** — confirm organizer cannot re-enter or edit pro scores after close

## Step 5 — App Store

- [ ] Upload build via Xcode Organizer
- [ ] In App Store Connect, paste the What's New text below
- [ ] Add the App Review note below in the "Notes for App Review" field
- [ ] Submit for review

### What's New text

```
New: Pick a Pro Tournament
Partner with a tour pro and compete in a combined Stableford event. The organiser sets up the tournament, enters the pros, and assigns one pro to each member after the cut. Members play NET Stableford at their home course; the pro plays GROSS Stableford at the tour course. Play any day inside the event window and submit your card when you're done.
Remote matches across different courses now pair holes and strokes accurately, even when your opponent's course isn't in your library. Results update live for both players.
New results cards for Nassau and Best Ball: clearer front, back, overall and money at a glance, with no cut-off text.
Best Ball 2v2: fixed results not appearing for some courses, and shows who you're waiting on.
Plus handicap support, 9-hole match play fixes and new courses.
```

### App Review note

> Pick a Pro tracks Stableford points only; no entry fees, payouts or money are handled in the app.

## Step 6 — Smoke test on prod (post-submit)

- [ ] Create a Pick a Pro tournament on prod; confirm join code works on a second device
- [ ] Create a Club Event with a built-in course — confirm old App Store builds can still join
- [ ] Create a Club Event with an imported course — confirm old builds are blocked with "Please update WolfMore Golf"
- [ ] Go Live / Watch: confirm Live tab updates in real time (wolf_sessions + wolf_hole_results in realtime publication)
- [ ] Event Board: confirm match_status appears correctly
