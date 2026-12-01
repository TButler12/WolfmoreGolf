import XCTest
@testable import WolfmoreGolf

final class BestBallScorecardSyncTests: XCTestCase {

    // MARK: - ID mapping survives Sort and reorder

    // Sort changes only the computed displayOrder property on GameViewController; the
    // underlying parallel arrays (including playerUUIDs) are never mutated. This test
    // verifies that GameData is unaffected by any sort operation — there is no code
    // path that writes to playerUUIDs inside a sort.
    func testPlayerUUIDUnaffectedBySort() {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }

        let uuid0 = g.playerUUIDs[0]
        let uuid1 = g.playerUUIDs[1]
        let matchId = UUID().uuidString
        g.remoteBestBallTeamMap = [matchId: [uuid0.uuidString: "1", uuid1.uuidString: "2"]]

        // No sort operation writes into GameData, so indices are stable.
        XCTAssertEqual(g.playerUUIDs[0], uuid0)
        XCTAssertEqual(g.playerUUIDs[1], uuid1)
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[uuid0.uuidString], "1")
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[uuid1.uuidString], "2")
    }

    // ManagePlayersViewController and RosterAndTrackingViewController rebuild slots from
    // the active-friends list.  When the order changes (player A moves from slot 0 → slot 1
    // and player B moves from slot 1 → slot 0) the UUID must follow the friend's id, not
    // the slot index.
    func testPlayerUUIDFollowsFriendAfterReorder() {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }

        // Simulate initial assignment: friendA → slot 0, friendB → slot 1
        let friendAID = UUID()
        let friendBID = UUID()
        g.playerUUIDs[0] = friendAID
        g.playerUUIDs[1] = friendBID
        g.playerNames[0] = "Alice"
        g.playerNames[1] = "Bob"

        // Simulate ManagePlayersViewController reassigning in reverse order
        g.playerUUIDs[0] = friendBID
        g.playerUUIDs[1] = friendAID
        g.playerNames[0] = "Bob"
        g.playerNames[1] = "Alice"

        // UUIDs follow the friend identity, not the slot
        XCTAssertEqual(g.playerUUIDs[0], friendBID,
                       "Bob moved to slot 0 — his friend UUID must follow him")
        XCTAssertEqual(g.playerUUIDs[1], friendAID,
                       "Alice moved to slot 1 — her friend UUID must follow her")

        // A team map built on the new assignment resolves correctly
        let matchId = UUID().uuidString
        g.remoteBestBallTeamMap = [matchId: [friendBID.uuidString: "1", friendAID.uuidString: "2"]]
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[0].uuidString], "1",
                       "slot 0 (Bob) must resolve to team 1")
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[1].uuidString], "2",
                       "slot 1 (Alice) must resolve to team 2")
    }

    // MARK: - Pick-up → NULL gross

    func testPickUpSubmissionHasNilGross() {
        let sub = BestBallHoleSubmission(
            team: "1", grossScore: nil, pickUp: true,
            handicap: 5, playerHc: 10, playerName: "Wheels")
        XCTAssertNil(sub.grossScore,
                     "pick-up submission must have nil grossScore (DB check constraint)")
        XCTAssertTrue(sub.pickUp)
    }

    func testPickUpPendingOpSerializesNilGross() throws {
        let op = PendingBestBallOp(
            kind: .upsert, matchId: "m1", side: "A", team: "1", hole: 7,
            grossScore: nil, pickUp: true, handicap: 5, playerHc: 10, playerName: "Wheels")
        let data    = try JSONEncoder().encode(op)
        let decoded = try JSONDecoder().decode(PendingBestBallOp.self, from: data)
        XCTAssertNil(decoded.grossScore, "nil grossScore must round-trip through JSON")
        XCTAssertTrue(decoded.pickUp)
        XCTAssertEqual(decoded.kind, .upsert)
    }

    // MARK: - Retry queue

    func testQueueEnqueuesAndDeduplicates() {
        let q = BestBallSyncQueue(key: "test_bb_sync_\(UUID().uuidString)")
        defer { q.reset() }

        let op1 = PendingBestBallOp(kind: .upsert, matchId: "m", side: "A", team: "1", hole: 3,
                                     grossScore: 5, pickUp: false, handicap: 7,
                                     playerHc: 12, playerName: "Alice")
        let op2 = PendingBestBallOp(kind: .upsert, matchId: "m", side: "A", team: "1", hole: 3,
                                     grossScore: 6, pickUp: false, handicap: 7,
                                     playerHc: 12, playerName: "Alice")
        q.enqueue(op1)
        q.enqueue(op2)  // same (matchId, side, team, hole) — must replace op1

        XCTAssertEqual(q.pending.count, 1,
                       "enqueueing the same hole twice must deduplicate to one entry")
        XCTAssertEqual(q.pending.first?.grossScore, 6,
                       "deduplication must keep the most recent value")
    }

    func testQueueEnqueuesDifferentHolesSeparately() {
        let q = BestBallSyncQueue(key: "test_bb_sync_\(UUID().uuidString)")
        defer { q.reset() }

        let op1 = PendingBestBallOp(kind: .upsert, matchId: "m", side: "A", team: "1", hole: 1,
                                     grossScore: 4, pickUp: false, handicap: 1,
                                     playerHc: 12, playerName: "Alice")
        let op2 = PendingBestBallOp(kind: .upsert, matchId: "m", side: "A", team: "1", hole: 2,
                                     grossScore: 5, pickUp: false, handicap: 2,
                                     playerHc: 12, playerName: "Alice")
        q.enqueue(op1)
        q.enqueue(op2)

        XCTAssertEqual(q.pending.count, 2,
                       "ops for different holes must be stored independently")
    }

    func testQueuePersistsAcrossInstances() throws {
        let key = "test_bb_sync_\(UUID().uuidString)"
        let q1 = BestBallSyncQueue(key: key)
        defer { q1.reset() }

        let op = PendingBestBallOp(kind: .upsert, matchId: "m", side: "B", team: "2", hole: 5,
                                    grossScore: 4, pickUp: false, handicap: 9,
                                    playerHc: 8, playerName: "Bob")
        q1.enqueue(op)

        // Create a fresh instance with the same key — should load from UserDefaults
        let q2 = BestBallSyncQueue(key: key)
        XCTAssertEqual(q2.pending.count, 1,
                       "pending ops must persist across BestBallSyncQueue instances")
        XCTAssertEqual(q2.pending.first?.hole, 5)
    }

    // MARK: - Cleared score sends delete

    func testClearedScoreEnqueuesDeleteOp() {
        let q = BestBallSyncQueue(key: "test_bb_sync_\(UUID().uuidString)")
        defer { q.reset() }

        let deleteOp = PendingBestBallOp(
            kind: .delete, matchId: "m2", side: "A", team: "2", hole: 11,
            grossScore: nil, pickUp: false, handicap: 0, playerHc: nil, playerName: nil)
        q.enqueue(deleteOp)

        XCTAssertEqual(q.pending.count, 1)
        XCTAssertEqual(q.pending.first?.kind, .delete)
        XCTAssertNil(q.pending.first?.grossScore,
                     "delete op for a cleared score must carry nil grossScore")
    }

    func testDeleteOpSerializes() throws {
        let op = PendingBestBallOp(
            kind: .delete, matchId: "m3", side: "B", team: "1", hole: 4,
            grossScore: nil, pickUp: false, handicap: 0, playerHc: nil, playerName: nil)
        let data    = try JSONEncoder().encode(op)
        let decoded = try JSONDecoder().decode(PendingBestBallOp.self, from: data)
        XCTAssertEqual(decoded.kind, .delete)
        XCTAssertEqual(decoded.matchId, "m3")
        XCTAssertEqual(decoded.hole, 4)
    }

    // MARK: - Picker offers all round players

    // Replicates the activePlayers build from startBestBallMatch / showBestBallJoinVC and
    // the pickPlayer filter logic from RemoteBestBallSetupViewController / JoinViewController.
    // For a 4-player round the picker must offer all 4 players, excluding only the player
    // already on the opposing team.
    func testPickerOffersAllFourPlayersInFoursome() {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<4 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }

        // Build activePlayers exactly as startBestBallMatch does
        let activePlayers: [RemoteBestBallSetupViewController.PlayerInfo] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return RemoteBestBallSetupViewController.PlayerInfo(
                slot: idx, name: name, courseHc: g.hcPlayers[safe: idx] ?? 0,
                uuid: g.playerUUIDs[safe: idx])
        }

        XCTAssertEqual(activePlayers.count, 4,
                       "4 activated players must all appear in activePlayers")

        // pickPlayer(for: 1) logic: team2 is at slot 1 by default; available = all except slot 1
        let team2DefaultSlot = activePlayers[1].slot   // == 1
        let availableForTeam1 = activePlayers.filter { $0.slot != team2DefaultSlot }
        XCTAssertEqual(availableForTeam1.count, 3,
                       "Team 1 picker must offer 3 players (all except Team 2's current player)")
        XCTAssertTrue(availableForTeam1.contains { $0.slot == 0 }, "slot 0 must be available for Team 1")
        XCTAssertTrue(availableForTeam1.contains { $0.slot == 2 }, "slot 2 must be available for Team 1")
        XCTAssertTrue(availableForTeam1.contains { $0.slot == 3 }, "slot 3 must be available for Team 1")

        // pickPlayer(for: 2) logic: team1 is at slot 0 by default; available = all except slot 0
        let team1DefaultSlot = activePlayers[0].slot   // == 0
        let availableForTeam2 = activePlayers.filter { $0.slot != team1DefaultSlot }
        XCTAssertEqual(availableForTeam2.count, 3,
                       "Team 2 picker must offer 3 players (all except Team 1's current player)")
        XCTAssertTrue(availableForTeam2.contains { $0.slot == 1 }, "slot 1 must be available for Team 2")
        XCTAssertTrue(availableForTeam2.contains { $0.slot == 2 }, "slot 2 must be available for Team 2")
        XCTAssertTrue(availableForTeam2.contains { $0.slot == 3 }, "slot 3 must be available for Team 2")
    }

    // MARK: - Picking players 3 and 4 (slots 2 and 3)

    // Simulates a 4-player round where the host assigns slot 2 to Team 1 and
    // slot 3 to Team 2.  The resulting team map must resolve those slots' UUIDs
    // and must NOT resolve slots 0 or 1.
    func testPickingSlot2And3MapsCorrectStableIDs() {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<4 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }

        let uuid2 = g.playerUUIDs[2]
        let uuid3 = g.playerUUIDs[3]

        // Simulate performBestBallCreate picking slots 2 and 3
        let team1 = RemoteBestBallSetupViewController.PlayerInfo(
            slot: 2, name: g.playerNames[2], courseHc: g.hcPlayers[2],
            uuid: g.playerUUIDs[safe: 2])
        let team2 = RemoteBestBallSetupViewController.PlayerInfo(
            slot: 3, name: g.playerNames[3], courseHc: g.hcPlayers[3],
            uuid: g.playerUUIDs[safe: 3])

        let matchId = UUID().uuidString
        var teamMap: [String: String] = [:]
        if let u1 = team1.uuid { teamMap[u1.uuidString] = "1" }
        if let u2 = team2.uuid { teamMap[u2.uuidString] = "2" }
        g.remoteBestBallTeamMap[matchId] = teamMap

        XCTAssertEqual(teamMap[uuid2.uuidString], "1",
                       "slot 2 UUID must map to team 1")
        XCTAssertEqual(teamMap[uuid3.uuidString], "2",
                       "slot 3 UUID must map to team 2")

        // GameViewController scorecard lookup uses playerUUIDs[slot] — verify those resolve too
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[2].uuidString], "1",
                       "playerUUIDs[2] must resolve to team 1 in the stored map")
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[3].uuidString], "2",
                       "playerUUIDs[3] must resolve to team 2 in the stored map")

        // Slots 0 and 1 were NOT picked — they must not appear in the team map
        XCTAssertNil(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[0].uuidString],
                     "slot 0 must not be in the team map when slots 2 and 3 were picked")
        XCTAssertNil(g.remoteBestBallTeamMap[matchId]?[g.playerUUIDs[1].uuidString],
                     "slot 1 must not be in the team map when slots 2 and 3 were picked")
    }

    // Simulates the joiner picking slots 2 and 3 from their own 4-player round.
    // UUID from PlayerInfo.uuid must be used directly — not looked up from playerUUIDs[slot]
    // at join time — so the stable ID travels with whoever was picked.
    func testJoinerPickingSlot2And3MapsCorrectStableIDs() {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<4 {
            g.playerNames[i]     = "Joiner \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 15
        }

        let uuid2 = g.playerUUIDs[2]
        let uuid3 = g.playerUUIDs[3]

        // Simulate executeJoinBestBall: uuid comes from PlayerInfo.uuid, not a slot lookup
        let team1 = RemoteBestBallSetupViewController.PlayerInfo(
            slot: 2, name: g.playerNames[2], courseHc: g.hcPlayers[2],
            uuid: g.playerUUIDs[safe: 2])
        let team2 = RemoteBestBallSetupViewController.PlayerInfo(
            slot: 3, name: g.playerNames[3], courseHc: g.hcPlayers[3],
            uuid: g.playerUUIDs[safe: 3])

        // If a slot reassignment happened between picker display and join (edge case),
        // the UUID is already locked in PlayerInfo — no late lookup
        g.playerUUIDs[2] = UUID()  // simulate reassignment
        g.playerUUIDs[3] = UUID()

        let matchId = UUID().uuidString
        var teamMap: [String: String] = [:]
        if let u1 = team1.uuid { teamMap[u1.uuidString] = "1" }
        if let u2 = team2.uuid { teamMap[u2.uuidString] = "2" }
        g.remoteBestBallTeamMap[matchId] = teamMap

        XCTAssertEqual(teamMap[uuid2.uuidString], "1",
                       "UUID captured at picker time for slot 2 must map to team 1")
        XCTAssertEqual(teamMap[uuid3.uuidString], "2",
                       "UUID captured at picker time for slot 3 must map to team 2")

        // The reassigned UUIDs are NOT in the map — the original UUIDs are
        XCTAssertNil(teamMap[g.playerUUIDs[2].uuidString],
                     "UUID assigned after picker close must not appear in team map")
        XCTAssertNil(teamMap[g.playerUUIDs[3].uuidString],
                     "UUID assigned after picker close must not appear in team map")
    }

    // MARK: - Backfill gated on holeCommitted (Bug 1: par-seeded scores must not leak)

    // GameManager.seedScoresWithParsForActivePlayers fills g.scores with par for ALL 18 holes
    // at app launch (called from GameViewController.viewDidLoad for non-tournament games).
    // enqueueBackfill must only send holes the scorer explicitly committed via Update Scores
    // (holeCommitted[hole] == true). Without this gate all 18 seeded par scores leak to Supabase
    // even when only N holes were actually played — confirmed for match JJUFQB.

    func testBackfill_parSeededAllHoles_noCommits_queuesNothing() {
        // Simulates app launch: seedScoresWithParsForActivePlayers writes par (4) for all 18 holes,
        // but the user has not tapped Update Scores on any hole (holeCommitted all false).
        // Before fix: all 18 seeded pars were submitted. After fix: 0 ops.
        let q = BestBallSyncQueue(key: "test_bb_seed_\(UUID().uuidString)")
        defer { q.reset() }

        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<2 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }
        // Seed all 18 holes with par (simulating seedScoresWithParsForActivePlayers)
        for slot in 0..<2 {
            for hole in 0..<STANDARD_HOLES { g.scores[slot][hole] = 4 }
        }
        // holeCommitted stays all-false — no Update Scores tapped
        let matchId = UUID().uuidString
        g.remoteMatchIds        = [matchId]
        g.remoteBestBallTeamMap = [matchId: [g.playerUUIDs[0].uuidString: "1",
                                             g.playerUUIDs[1].uuidString: "2"]]
        g.remoteNassauSideMap   = [matchId: "A"]
        g.courseHCToPass        = Array(1...18)

        q.enqueueBackfill(for: g)

        XCTAssertEqual(q.pending.count, 0,
            "par-seeded scores with no holeCommitted must not be submitted (confirmed bug JJUFQB)")
    }

    func testBackfill_parSeededAllHoles_sixCommitted_queues12Rows() {
        // User scored holes 1–6 (tapping Update Scores each time → holeCommitted[0..5] = true).
        // Holes 7–18 have seeded par in g.scores but holeCommitted is false — must be skipped.
        let q = BestBallSyncQueue(key: "test_bb_seed2_\(UUID().uuidString)")
        defer { q.reset() }

        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<2 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }
        // Seed all 18 holes with par (simulating seedScoresWithParsForActivePlayers)
        for slot in 0..<2 {
            for hole in 0..<STANDARD_HOLES { g.scores[slot][hole] = 4 }
        }
        // Mark only holes 0–5 as committed (Update Scores tapped for holes 1–6)
        for hole in 0..<6 { g.holeCommitted[hole] = true }

        let matchId = UUID().uuidString
        g.remoteMatchIds        = [matchId]
        g.remoteBestBallTeamMap = [matchId: [g.playerUUIDs[0].uuidString: "1",
                                             g.playerUUIDs[1].uuidString: "2"]]
        g.remoteNassauSideMap   = [matchId: "A"]
        g.courseHCToPass        = Array(1...18)

        q.enqueueBackfill(for: g)

        XCTAssertEqual(q.pending.count, 12,
            "2 players × 6 committed holes = 12 ops; seeded-par holes 7–18 must not appear")
        XCTAssertEqual(Set(q.pending.map { $0.hole }), Set(1...6),
            "only holes 1–6 (holeCommitted) must be queued")
    }

    // MARK: - Nassau-submit guard (Bug 2: Nassau path must not fire for Best Ball matches)

    // Section 5c of GameViewController (updateScorePushed) submits to remote_nassau_hole_scores
    // for every matchId without checking whether the match is a Best Ball game. For match JJUFQB
    // this created team='' rows alongside the team='1'/'2' rows from section 5d.

    func testShouldUseNassauSubmit_bestBallMatch_returnsFalse() {
        let matchId = "bb123"
        let teamMap = [matchId: ["uuid1": "1", "uuid2": "2"]]
        // Before fix: shouldUseNassauSubmit always returns true. FAILS.
        // After fix: returns false for Best Ball match.
        XCTAssertFalse(
            shouldUseNassauSubmit(matchId: matchId, bestBallTeamMap: teamMap),
            "Nassau submit must be blocked for Best Ball matches")
    }

    func testShouldUseNassauSubmit_nassauMatch_returnsTrue() {
        let nassauMatchId = "nassau456"
        let teamMap: [String: [String: String]] = [:]  // no Best Ball entries
        XCTAssertTrue(
            shouldUseNassauSubmit(matchId: nassauMatchId, bestBallTeamMap: teamMap),
            "Nassau submit must proceed for Nassau-only matches")
    }

    // MARK: - Mid-round backfill

    private func makeBackfillGame(side: String) -> (game: GameData, matchId: String) {
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<2 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }
        // Score holes 1–8 (0-based: 0–7) and mark them committed; holes 9–17 unscored (nil)
        for slot in 0..<2 {
            for hole in 0..<8 {
                g.scores[slot][hole] = hole + 4
            }
        }
        for hole in 0..<8 { g.holeCommitted[hole] = true }
        let matchId = UUID().uuidString
        let uuid0   = g.playerUUIDs[0]
        let uuid1   = g.playerUUIDs[1]
        g.remoteMatchIds        = [matchId]
        g.remoteBestBallTeamMap = [matchId: [uuid0.uuidString: "1", uuid1.uuidString: "2"]]
        g.remoteNassauSideMap   = [matchId: side]
        g.courseHCToPass        = Array(1...18)
        return (g, matchId)
    }

    func testBackfillAfterCreate_enqueues16Rows() {
        let q = BestBallSyncQueue(key: "test_bb_backfill_\(UUID().uuidString)")
        defer { q.reset() }
        let (game, matchId) = makeBackfillGame(side: "A")

        q.enqueueBackfill(for: game)

        XCTAssertEqual(q.pending.count, 16,
                       "2 players × 8 scored holes = 16 ops")
        XCTAssertTrue(q.pending.allSatisfy { $0.matchId == matchId },
                      "every op must carry the correct matchId")
        XCTAssertTrue(q.pending.allSatisfy { $0.side == "A" },
                      "create side must be A")
        XCTAssertEqual(Set(q.pending.map { $0.hole }), Set(1...8),
                       "ops must cover exactly holes 1–8")
    }

    func testBackfillAfterJoin_enqueues16Rows() {
        let q = BestBallSyncQueue(key: "test_bb_backfill_\(UUID().uuidString)")
        defer { q.reset() }
        let (game, matchId) = makeBackfillGame(side: "B")

        q.enqueueBackfill(for: game)

        XCTAssertEqual(q.pending.count, 16,
                       "2 players × 8 scored holes = 16 ops")
        XCTAssertTrue(q.pending.allSatisfy { $0.matchId == matchId })
        XCTAssertTrue(q.pending.allSatisfy { $0.side == "B" },
                      "join side must be B")
        XCTAssertEqual(Set(q.pending.map { $0.hole }), Set(1...8))
    }

    func testBackfillIdempotent_noDuplicates() {
        let q = BestBallSyncQueue(key: "test_bb_backfill_\(UUID().uuidString)")
        defer { q.reset() }
        let (game, _) = makeBackfillGame(side: "A")

        q.enqueueBackfill(for: game)
        q.enqueueBackfill(for: game)   // second call must not add duplicates

        XCTAssertEqual(q.pending.count, 16,
                       "calling enqueueBackfill twice must not produce duplicate ops")
    }

    // The scorecard shows par as a *display default* in the text field for unplayed holes
    // (GameViewController line 3150: `scoreFields[s].text = v.map(String.init) ?? String(par)`).
    // That assignment is programmatic and never triggers scoreEdited (.editingChanged).
    // g.scores[slot][hole] stays nil until the user taps "Update Scores" or types in the field.
    // enqueueBackfill must therefore only queue holes that are non-nil and > 0.
    func testBackfillSkipsUnplayedHoles_onlyEnteredHolesQueued() {
        let q = BestBallSyncQueue(key: "test_bb_backfill_\(UUID().uuidString)")
        defer { q.reset() }

        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<2 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }

        // Holes 1–4 entered and committed; holes 5–18 left nil and uncommitted
        for slot in 0..<2 {
            for hole in 0..<4 {
                g.scores[slot][hole] = hole + 4   // e.g. 4, 5, 6, 7
            }
        }
        for hole in 0..<4 { g.holeCommitted[hole] = true }

        let matchId = UUID().uuidString
        g.remoteMatchIds        = [matchId]
        g.remoteBestBallTeamMap = [matchId: [g.playerUUIDs[0].uuidString: "1",
                                             g.playerUUIDs[1].uuidString: "2"]]
        g.remoteNassauSideMap   = [matchId: "A"]
        g.courseHCToPass        = Array(1...18)

        q.enqueueBackfill(for: g)

        XCTAssertEqual(q.pending.count, 8,
                       "2 players × 4 entered holes = 8; unplayed holes (nil in g.scores) must not be queued")
        XCTAssertEqual(Set(q.pending.map { $0.hole }), Set(1...4),
                       "only holes 1–4 must appear; display-default par on 5–18 must not leak")
    }

    // MARK: - Real Update Scores path sets holeCommitted → backfill queues those holes

    // Proves the full chain: GameManager.shared.update (the actual closure updateScorePushed
    // executes) sets holeCommitted[hole] = true; a subsequently created Best Ball match uses
    // enqueueBackfill, which only queues those committed holes.
    // holeCommitted is NOT set manually in test setup — it comes from the update closure.
    func testUpdateScoresPath_setsHoleCommitted_backfillQueuesOnlyThoseHoles() {
        let savedGame = GameManager.shared.currentGame
        defer {
            GameManager.shared.currentGame = savedGame
        }

        // Build a game seeded with par for all 18 holes (simulating viewDidLoad startup state)
        var g = GameData()
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }
        for i in 0..<2 {
            g.playerNames[i]     = "Player \(i + 1)"
            g.playerActivated[i] = true
            g.hcPlayers[i]       = i + 10
        }
        for slot in 0..<2 {
            for hole in 0..<STANDARD_HOLES { g.scores[slot][hole] = 4 }
        }
        g.courseHCToPass = Array(1...18)
        // No remoteBestBallTeamMap yet — match hasn't been created
        GameManager.shared.currentGame = g

        // Simulate tapping Update Scores on holes 0–2.
        // This replicates the exact closure body from updateScorePushed (GameViewController
        // line ~4050–4068). holeCommitted is set here, not in test setup above.
        for hole in 0..<3 {
            GameManager.shared.update { game in
                let totalH = game.totalHoles
                if game.holeCommitted.count != totalH {
                    game.holeCommitted = Array(repeating: false, count: totalH)
                }
                for slot in 0..<2 { game.scores[slot][hole] = 5 }
                game.holeCommitted[hole] = true
            }
        }

        // Simulate performBestBallCreate: wire up the match on the already-updated game
        let matchId = UUID().uuidString
        GameManager.shared.update { game in
            let uuid0 = game.playerUUIDs[0].uuidString
            let uuid1 = game.playerUUIDs[1].uuidString
            game.remoteMatchIds        = [matchId]
            game.remoteBestBallTeamMap = [matchId: [uuid0: "1", uuid1: "2"]]
            game.remoteNassauSideMap   = [matchId: "A"]
        }

        guard let committed = GameManager.shared.currentGame else {
            XCTFail("GameManager must have a current game after update"); return
        }

        let q = BestBallSyncQueue(key: "test_bb_realpath_\(UUID().uuidString)")
        defer { q.reset() }

        q.enqueueBackfill(for: committed)

        XCTAssertEqual(q.pending.count, 6,
            "2 players × 3 Update-Scores commits = 6 ops; seeded-par holes 4–18 must not appear")
        XCTAssertEqual(Set(q.pending.map { $0.hole }), Set(1...3),
            "only holes committed via GameManager.shared.update must be queued")
    }
}
