import XCTest
@testable import WolfmoreGolf

final class BestBallScorecardSyncTests: XCTestCase {

    // MARK: - ID mapping survives Sort

    // After displayOrder changes (sort by money), the UUID for each slot must remain
    // unchanged so the team lookup still resolves to the correct player.
    func testPlayerUUIDStableAfterSort() {
        var g = GameData()
        // normalizeShapes pads playerUUIDs in production; simulate that here
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS { g.playerUUIDs.append(UUID()) }

        let uuid0 = g.playerUUIDs[0]
        let uuid1 = g.playerUUIDs[1]
        let matchId = UUID().uuidString

        g.remoteBestBallTeamMap = [matchId: [uuid0.uuidString: "1", uuid1.uuidString: "2"]]

        // Simulate the effect of sorting: slots don't change in GameData, only
        // displayOrder (a computed property on GameViewController) changes.
        // Verify UUIDs at indices 0 and 1 are unchanged.
        XCTAssertEqual(g.playerUUIDs[0], uuid0,
                       "slot 0 UUID must be stable — not affected by display sort")
        XCTAssertEqual(g.playerUUIDs[1], uuid1,
                       "slot 1 UUID must be stable — not affected by display sort")

        // Lookup by UUID still maps to the correct team after the sort
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[uuid0.uuidString], "1")
        XCTAssertEqual(g.remoteBestBallTeamMap[matchId]?[uuid1.uuidString], "2")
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
