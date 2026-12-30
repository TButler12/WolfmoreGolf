# WolfmoreGolf — Claude Rules

## Supabase / Database

Never run SQL or schema changes against the linked production Supabase project without first showing me the exact SQL and getting my explicit OK. Read-only queries (SELECT) are fine.

## No Unrequested UI Changes

Do not change fonts, sizes, colors, spacing, layout, or any visual element unless I explicitly ask for it. If you notice something that looks off, mention it but do not touch it. This includes moving buttons or changing what a row contains. If a bug fix seems to need a visual change, describe it and ask first.

## Course Data Rules

Every 18-hole layout must have exactly 18 pars and 18 handicaps. Handicaps must be exactly the integers 1–18 with no duplicates. Never store per-nine 1–9 handicaps in an 18-hole array. If a club scorecard uses 1–9 on each nine, convert to a valid 1–18 set before saving (front nine rank → 2×rank−1, back nine rank → 2×rank). Show me the before and after arrays before making any changes.

- If the club publishes its own 18-hole handicaps for a combination, use those instead of converting.
- For 27- and 36-hole clubs, create one layout for every 18-hole combination the club plays, named "Club Name (Front Nine / Back Nine)".
- Never mix data from different nines. Each nine's pars and handicaps must come from the same nine on the scorecard, and each nine's par total must match the card.
- Women's handicaps often differ from men's. Women's tee sets use the women's row, converted the same way.
- When changing an existing course, keep its UUID so saved rounds and tee sets stay linked.
- Enter clean arrays with no subtotals or hole counts.
- Never invent placeholder values for yardage, rating, or slope. If real values aren't available, ask me.

## Where to Work

Work only in /Users/tombutler/Developer/WolfmoreGolf on the main branch. Never create or edit files in a worktree, a .claude/worktrees folder, or a /tmp copy.

## Building

Always build with the WolfmoreGolf scheme: `xcodebuild -scheme WolfmoreGolf`.

## Remote Nassau — Architecture

### Live path (active)
Real Remote Nassau scoring lives entirely in **`LiveNassauViewController`**, reached via `RemoteMatchesViewController` → row tap → `LiveNassauViewController`. This reads `MatchRecord` from Supabase and includes presses. The "View Final Result" popup is produced here.

### Dead code (do not use as reference)
`RemoteNassauScorer.score`, `RemoteMatch.result`, `openRemoteMatch()`, and `RemoteNassauViewController` are unreachable from any user-facing screen. `openRemoteMatch()` has no call site. Do not target these when fixing or extending Remote Nassau scoring.

## Remote Nassau — Known Limitations / Next Steps

### Step 3 (planned, not started) — targets the live path
- Store full 18-hole pars and HC arrays in the Supabase match record at create/join time — **SQL review required before any schema changes**
- Fallback: if full HC data for either course is missing, don't show pairings or results for a nine until both players finish it; show own scores with a note ("Results appear when both players finish the front 9")
- Joiner accept screen: shows both courses, handicap strokes, and rules; Accept and Decline only, nothing editable

### Known limitations (current)
- **Mid-round pairing shift**: if the opponent's course isn't in the local library and the received `HoleScoreRecord` rows have no `holeHc` data, slots fall back to physical hole order; pairings may appear different to each player until Step 3's stored HC arrays are in place
- **Course-loading TODO**: audit the Nassau start path and the case where `selectedCourseID` is nil — verify the correct course's pars/HCs are always loaded before a remote match is created or joined

## Backlog

### Remote Nassau scoring — refactor (do not start until Step 3 is done)
1. Extract `LiveNassauViewController`'s scoring (pairing, strokes, presses, money) into a testable function and add unit tests, including: $3 stake, front/back/18 plus 2 presses = +$15.
2. Remove the dead remote code (`RemoteNassauScorer`, `RemoteMatch`, `RemoteMatchStore`, `openRemoteMatch`, `RemoteNassauViewController`) or wire the live path to the shared scorer — one source of truth.

### Remote Nassau — course name normalization (Item 3, deferred)
- `oppCourseMissingFromLibrary` matches only by exact lowercased name — no abbreviation handling
- Real-world variants that silently fail: `"Wolf Creek GC"` ≠ `"Wolf Creek Golf Club"`, trailing `"CC"` vs `"Country Club"`, etc.
- When this bites: hiding stays on when it shouldn't (false negative — conservative, not dangerous)
- Fix: expand common abbreviations before comparing, or store the library UUID in the match record at create/join time

### Press options (local Nassau only — remote stays no-presses)
- Auto-press trigger: 1, 2, or 3 down (currently hardcoded to 2)
- Rolling presses: option for a new press to fire when an existing press also goes X down
- Presses per nine: 1, 2, 3, or unlimited (default 1)
- Optional 18-hole overall press
- All of the above are local-only settings; remote Nassau has no presses by design

## Pick a Pro Tournament — Spec

### Format
Each team = 1 club member + 1 assigned tour pro. Up to 60 members per tournament.

- **Member** plays NET Stableford at their home course.
- **Pro** plays GROSS Stableford at the tour course.
- **Team points per hole** = member points + pro points.

**Points formula:** `max(0, par + 1 − net)` capped at 4.
- Bogey or worse = 0, Par = 1, Birdie = 2, Eagle = 3, Albatross = 4.
- This is NOT standard Stableford (`par + 2 − net`).

**Counting days / pro rounds:** `counting_rounds` (sat | sun | both) controls which pro rounds count. This is **not** the member play schedule.
**Play window:** `play_window_start` / `play_window_end` (DATE) on `tournament_events` — the range of calendar days on which members may submit cards. Organizer sets at creation; default is counting day(s) through the following Tuesday. Members can submit on any day inside the window.
**Member cards:** Cards are "Round 1" (pairs with pro's Saturday) and, if `counting_rounds = 'both'`, "Round 2" (pairs with Sunday). The round number is chosen explicitly by the member; it is **not** derived from the calendar day on which they play. The play date is recorded as `played_day1_at` / `played_day2_at` on `tournament_players`.
**Submission gate:** `PickAProValidator.isWithinPlayWindow(event:)` replaces the old "today must be the counting weekday" check. Submission is blocked after `play_window_end` by both the app and the `submit_pick_a_pro_card` RPC, unless the organizer extends the window.
**Tiebreaker:** back 9 → last 6 → last 3 → last hole.
**Leaderboard:** NOT live. No money.

### Architecture
- **Backend:** Club Events table (`tournament_events`) with `format = 'pick_a_pro'` discriminator — keeps existing Club Events unaffected.
- **Entry point:** `RemoteMatchesViewController` "+" action sheet + a Tournaments section in the list. NOT a segment inside `RemoteMatchSetupViewController`.
- **Per-member home course** stored at join time (locked once pros are assigned). Stored as `home_course_name`, `home_course_pars`, `home_course_hcs` on `tournament_players`.
- **Score entry:** Post-round card entry only (v1). "Import from today's round" reads from local `GameManager` / `wolf_hole_results`. No third GameManager slot needed. No live scoring.
- **Pro scores:** Organizer enters manually after each round.
- **Pro assignment:** Organizer assigns pros Friday after cut via organizer screen.
- **Leaderboard visibility:** Members who have the join code only.

### Key validator functions
- `PickAProValidator.isWithinPlayWindow(date:event:)` — submission gate; `#if DEBUG` override key `"debug_inside_play_window"` (bool) in `PickAProFieldViewController`
- `PickAProValidator.availableRounds(for:)` — returns `[1]` for sat/sun, `[1, 2]` for both
- `PickAProValidator.defaultPlayWindow(countingRounds:referenceDate:)` — computes default window for create form
- `PickAProValidator.countingDay(countingRounds:date:)` — still present for labeling/tests; no longer gates card entry

### Schema (applied migrations)
- `tournament_events`: `format`, `tour_event_name`, `tour_course_name`, `tour_pars`, `counting_rounds`, `points_scale`, `max_entries`, `assignment_locked`, **`play_window_start DATE`**, **`play_window_end DATE`**
- `tournament_players`: `home_course_name`, `home_course_pars`, `home_course_hcs`, `pick_a_pro_group`, `pro_id`, `pro_assigned_at`, `card_submitted_day1`, `card_submitted_day2`, **`played_day1_at DATE`**, **`played_day2_at DATE`**
- `tournament_pros`: id, name, world_ranking, tournament_id
- `tournament_hole_scores`: gross_score, pick_up, points, day, hole_number
- RPCs: `create_pick_a_pro_tournament`, `join_pick_a_pro_tournament`, `set_pick_a_pro_assignments`, `submit_pick_a_pro_card`, `unlock_pick_a_pro_card`

### Notes
- `tournament_rules` payout columns are inapplicable (no money) — leave as dead columns, don't delete.
- "By group" leaderboard dimension: existing groups are scoring groups (`group_code`); if flights/divisions are needed that is a new concept — defer until needed.
- "Import from today's round" bridges `wolf_hole_results`/local GameManager → `tournament_hole_scores` via `PickAProValidator.importLocalRound(_:)` and the card submit RPC.
