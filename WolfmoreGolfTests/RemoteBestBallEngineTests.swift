import XCTest
@testable import WolfmoreGolf

// ─── Helpers ──────────────────────────────────────────────────────────────────

private typealias Engine = RemoteBestBallEngine
private typealias PI     = RemoteBestBallEngine.PlayerInput
private typealias PHI    = RemoteBestBallEngine.PairedHoleInput

private func player(_ score: HoleScore, hc: Int = 0, rank: Int = 1) -> PI {
    PI(playingHc: hc, holeHcRank: rank, score: score)
}

/// Build a pair where all four players share the same HC and hole rank.
private func uniformPair(rank: Int = 1,
                          t1A: HoleScore, t1B: HoleScore,
                          t2A: HoleScore, t2B: HoleScore,
                          hc: Int = 0) -> PHI {
    PHI(pairRank: rank,
        team1CourseA: player(t1A, hc: hc, rank: rank),
        team1CourseB: player(t1B, hc: hc, rank: rank),
        team2CourseA: player(t2A, hc: hc, rank: rank),
        team2CourseB: player(t2B, hc: hc, rank: rank))
}

// ─── Normal Win / Loss / Halve ────────────────────────────────────────────────

final class RemoteBestBallNormalResultTests: XCTestCase {

    // All HC 0, no strokes. Team 1 best net = 3; Team 2 best net = 4.
    func testTeam1WinsHole() {
        let p = uniformPair(t1A: .gross(3), t1B: .gross(5), t2A: .gross(4), t2B: .gross(5))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .team1Wins)
        XCTAssertEqual(result.team1.bestNet, 3)
        XCTAssertEqual(result.team1.countingCourse, .a)
        XCTAssertEqual(result.team2.bestNet, 4)
    }

    func testTeam2WinsHole() {
        let p = uniformPair(t1A: .gross(4), t1B: .gross(5), t2A: .gross(3), t2B: .gross(5))
        XCTAssertEqual(Engine.score(pairs: [p])[0].status, .team2Wins)
    }

    func testHalvedHole() {
        // Both teams best net = 4 (B player on each team is best)
        let p = uniformPair(t1A: .gross(5), t1B: .gross(4), t2A: .gross(5), t2B: .gross(4))
        XCTAssertEqual(Engine.score(pairs: [p])[0].status, .halved)
    }

    // Running status accumulates correctly over three holes.
    func testRunningStatusAccumulates() {
        let pairs: [PHI] = [
            uniformPair(rank: 1, t1A: .gross(3), t1B: .gross(5), t2A: .gross(4), t2B: .gross(5)), // T1 wins
            uniformPair(rank: 2, t1A: .gross(5), t1B: .gross(5), t2A: .gross(5), t2B: .gross(5)), // halved
            uniformPair(rank: 3, t1A: .gross(5), t1B: .gross(5), t2A: .gross(3), t2B: .gross(5)), // T2 wins
        ]
        let status = Engine.runningStatus(from: Engine.score(pairs: pairs))
        XCTAssertEqual(status, [1, 1, 0])
    }
}

// ─── One Partner Picks Up ─────────────────────────────────────────────────────

final class RemoteBestBallOnePickupTests: XCTestCase {

    // Team 1 A picks up; B gross 4 is the team ball. Team 2 net 5. T1 wins.
    func testPickedUpPlayerExcluded_PartnerCounts() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.pickedUp),
                    team1CourseB: player(.gross(4)),
                    team2CourseA: player(.gross(5)),
                    team2CourseB: player(.gross(6)))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .team1Wins)
        XCTAssertEqual(result.team1.bestNet, 4)
        XCTAssertEqual(result.team1.countingCourse, .b)   // B is the counting ball
        XCTAssertFalse(result.team1.bothPickedUp)
        XCTAssertNil(result.team1.courseA.net)             // picked-up player has no net
    }

    // Picked-up player on the winning team doesn't prevent the team from winning.
    func testPickedUpPlayerOnLosingTeam() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.gross(3)),
                    team1CourseB: player(.gross(4)),
                    team2CourseA: player(.pickedUp),
                    team2CourseB: player(.gross(5)))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .team1Wins)
        XCTAssertEqual(result.team2.bestNet, 5)
        XCTAssertFalse(result.team2.bothPickedUp)
    }
}

// ─── Both Partners Pick Up ────────────────────────────────────────────────────

final class RemoteBestBallBothPickupTests: XCTestCase {

    // Both Team 1 players pick up → Team 1 has no ball → Team 2 wins.
    func testBothPickedUp_OneTeam_OtherWins() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.pickedUp),
                    team1CourseB: player(.pickedUp),
                    team2CourseA: player(.gross(4)),
                    team2CourseB: player(.gross(5)))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .team2Wins)
        XCTAssertTrue(result.team1.bothPickedUp)
        XCTAssertNil(result.team1.bestNet)
        XCTAssertNil(result.team1.countingCourse)
    }

    // Both teams pick up → both have no ball → hole is halved.
    func testBothPickedUp_BothTeams_Halved() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.pickedUp),
                    team1CourseB: player(.pickedUp),
                    team2CourseA: player(.pickedUp),
                    team2CourseB: player(.pickedUp))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .halved)
        XCTAssertTrue(result.team1.bothPickedUp)
        XCTAssertTrue(result.team2.bothPickedUp)
    }

    // One .pickedUp + one .notEntered is NOT "both picked up" — hole is pending.
    func testPickedUpPlusNotEntered_IsPending_NotBothPickedUp() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.pickedUp),
                    team1CourseB: player(.notEntered),
                    team2CourseA: player(.gross(4)),
                    team2CourseB: player(.gross(5)))
        let result = Engine.score(pairs: [p])[0]
        XCTAssertEqual(result.status, .pending)
        XCTAssertFalse(result.team1.bothPickedUp)
    }
}

// ─── Pending — Remote Side Not Yet Scored ─────────────────────────────────────

final class RemoteBestBallPendingTests: XCTestCase {

    // Single .notEntered on Team 2 B makes the whole hole pending.
    func testOneNotEnteredMakesHolePending() {
        let p = PHI(pairRank: 1,
                    team1CourseA: player(.gross(3)),
                    team1CourseB: player(.gross(4)),
                    team2CourseA: player(.gross(5)),
                    team2CourseB: player(.notEntered))
        XCTAssertEqual(Engine.score(pairs: [p])[0].status, .pending)
    }

    // Pending holes are excluded from running status.
    func testPendingHoleExcludedFromRunningStatus() {
        let pending  = PHI(pairRank: 1,
                           team1CourseA: player(.gross(3)),
                           team1CourseB: player(.gross(4)),
                           team2CourseA: player(.gross(5)),
                           team2CourseB: player(.notEntered))   // pending
        let complete = uniformPair(rank: 2, t1A: .gross(3), t1B: .gross(5),
                                   t2A: .gross(4), t2B: .gross(5))  // T1 wins

        let results = Engine.score(pairs: [pending, complete])
        let status  = Engine.runningStatus(from: results)

        // Only the complete hole contributes; pending is skipped.
        XCTAssertEqual(status, [1])
    }

    func testAllPendingGivesEmptyStatus() {
        let pairs = (1...9).map { rank in
            uniformPair(rank: rank, t1A: .notEntered, t1B: .notEntered,
                        t2A: .notEntered, t2B: .notEntered)
        }
        XCTAssertEqual(Engine.runningStatus(from: Engine.score(pairs: pairs)), [])
    }
}

// ─── Allowance Pops: 100 % vs 90 % ───────────────────────────────────────────

final class RemoteBestBallAllowanceTests: XCTestCase {

    // HC 18 at 100 %: playingHc = 18 → 1 stroke on every hole rank 1–18.
    func testAllowance100Pct_HC18_1StrokeOnAllRanks() {
        for rank in 1...18 {
            let p = PHI(pairRank: rank,
                        team1CourseA: PI(playingHc: 18, holeHcRank: rank, score: .gross(5)),
                        team1CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseA: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)))
            let result = Engine.score(pairs: [p])[0]
            XCTAssertEqual(result.team1.courseA.strokes, 1,
                           "HC 18 at 100 % → 1 stroke on rank \(rank)")
            XCTAssertEqual(result.team1.bestNet, 4,  // gross 5 − 1
                           "HC 18 at 100 % → net 4 on rank \(rank)")
        }
    }

    // HC 18 at 90 %: playingHc = round(18 × 0.9) = 16.
    // Ranks 1–16 → 1 stroke; ranks 17–18 → 0 strokes.
    func testAllowance90Pct_HC18_NoStrokeOnRanks17_18() {
        for rank in 1...16 {
            let p = PHI(pairRank: rank,
                        team1CourseA: PI(playingHc: 16, holeHcRank: rank, score: .gross(5)),
                        team1CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseA: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)))
            let result = Engine.score(pairs: [p])[0]
            XCTAssertEqual(result.team1.courseA.strokes, 1, "HC 16 → 1 stroke on rank \(rank)")
            XCTAssertEqual(result.team1.bestNet, 4)
        }
        for rank in 17...18 {
            let p = PHI(pairRank: rank,
                        team1CourseA: PI(playingHc: 16, holeHcRank: rank, score: .gross(5)),
                        team1CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseA: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)))
            let result = Engine.score(pairs: [p])[0]
            XCTAssertEqual(result.team1.courseA.strokes, 0, "HC 16 → 0 strokes on rank \(rank)")
            XCTAssertEqual(result.team1.bestNet, 5)   // gross 5 − 0 strokes
        }
    }

    // Verify 90 % rounding: HC 20 × 0.9 = 18.0 → playingHc 18 → 1 stroke everywhere.
    func testAllowance90Pct_HC20_RoundsTo18() {
        // round(20 × 0.9) = round(18.0) = 18
        for rank in 1...18 {
            let p = PHI(pairRank: rank,
                        team1CourseA: PI(playingHc: 18, holeHcRank: rank, score: .gross(5)),
                        team1CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseA: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)),
                        team2CourseB: PI(playingHc:  0, holeHcRank: rank, score: .gross(9)))
            XCTAssertEqual(Engine.score(pairs: [p])[0].team1.courseA.strokes, 1)
        }
    }
}

// ─── Front / Back Split ───────────────────────────────────────────────────────

final class RemoteBestBallFrontBackSplitTests: XCTestCase {

    // Team 1 wins all 9 front holes; Team 2 wins all 9 back holes.
    // Front and back running statuses are independent.
    // Overall accumulates across all 18.
    func testFrontAndBackRunIndependently() {
        // Front 9: T1 best net 3, T2 best net 4 on every hole.
        let frontPairs: [PHI] = (1...9).map { rank in
            PHI(pairRank: rank,
                team1CourseA: PI(playingHc: 0, holeHcRank: rank, score: .gross(3)),
                team1CourseB: PI(playingHc: 0, holeHcRank: rank, score: .gross(5)),
                team2CourseA: PI(playingHc: 0, holeHcRank: rank, score: .gross(4)),
                team2CourseB: PI(playingHc: 0, holeHcRank: rank, score: .gross(5)))
        }

        // Back 9: T2 best net 3, T1 best net 4 on every hole.
        let backPairs: [PHI] = (1...9).map { rank in
            PHI(pairRank: rank,
                team1CourseA: PI(playingHc: 0, holeHcRank: rank, score: .gross(4)),
                team1CourseB: PI(playingHc: 0, holeHcRank: rank, score: .gross(5)),
                team2CourseA: PI(playingHc: 0, holeHcRank: rank, score: .gross(3)),
                team2CourseB: PI(playingHc: 0, holeHcRank: rank, score: .gross(5)))
        }

        let frontStatus   = Engine.runningStatus(from: Engine.score(pairs: frontPairs))
        let backStatus    = Engine.runningStatus(from: Engine.score(pairs: backPairs))
        let overallStatus = Engine.runningStatus(from: Engine.score(pairs: frontPairs + backPairs))

        // Front: T1 wins each hole → [1,2,3,4,5,6,7,8,9]
        XCTAssertEqual(frontStatus, Array(1...9))

        // Back: T2 wins each hole → [−1,−2,...,−9] from T1's perspective
        XCTAssertEqual(backStatus, Array(1...9).map { -$0 })

        // Overall: T1 wins 9, then T2 wins 9 → ends at 0
        XCTAssertEqual(overallStatus.count, 18)
        XCTAssertEqual(overallStatus[8], 9)   // after front 9
        XCTAssertEqual(overallStatus[17], 0)  // T1 and T2 cancel out
    }

    // Front segment is decided when status.last != 0 and complete == true.
    func testMoneyForFrontSegmentComplete() {
        // Status ends at +3: Team 1 wins the front.
        let status: [Int] = [1, 2, 3, 3, 3, 3, 3, 3, 3]
        XCTAssertEqual(Engine.money(status: status, complete: true,  stake: 5.0),  5.0)
        XCTAssertEqual(Engine.money(status: status, complete: false, stake: 5.0),  0.0)  // incomplete
    }

    func testMoneyForBackSegmentTeam2Wins() {
        let status: [Int] = [-1, -2, -2, -2, -2, -2, -2, -2, -2]
        XCTAssertEqual(Engine.money(status: status, complete: true, stake: 10.0), -10.0)
    }

    func testMoneyHalved() {
        let status: [Int] = [1, 0]
        XCTAssertEqual(Engine.money(status: status, complete: true, stake: 5.0), 0.0)
    }

    // Pending holes in the middle of the nine don't block the running total for earlier holes.
    func testPendingInBackNineDoesNotAffectFrontTotal() {
        let front = Array(1...9).map { rank in
            uniformPair(rank: rank, t1A: .gross(3), t1B: .gross(5),
                        t2A: .gross(4), t2B: .gross(5))
        }
        let back = [
            uniformPair(rank: 1, t1A: .gross(3), t1B: .gross(5),
                        t2A: .gross(4), t2B: .gross(5)),       // T1 wins
        ] + (2...9).map { rank in
            uniformPair(rank: rank, t1A: .notEntered, t1B: .notEntered,
                        t2A: .notEntered, t2B: .notEntered)    // pending
        }

        let frontStatus = Engine.runningStatus(from: Engine.score(pairs: front))
        let backStatus  = Engine.runningStatus(from: Engine.score(pairs: back))

        XCTAssertEqual(frontStatus, Array(1...9))
        XCTAssertEqual(backStatus, [1])   // only 1 completed back hole
    }
}
