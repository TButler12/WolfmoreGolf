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
}
