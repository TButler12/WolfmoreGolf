import XCTest
@testable import WolfmoreGolf

final class PlusHandicapEngineTests: XCTestCase {

    // MARK: - GameManager.absoluteStrokesGiven (Stableford / Match Play / Tournament)

    private let gm = GameManager.shared

    func testAbsolute_plusTwo_zeroOnHoles1to16() {
        for si in 1...16 {
            XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: -2, strokeIndex: si), 0, "SI \(si)")
        }
    }

    func testAbsolute_plusTwo_minusOneOnHoles17and18() {
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: -2, strokeIndex: 17), -1)
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: -2, strokeIndex: 18), -1)
    }

    func testAbsolute_plusTen_minusOneOnHoles9to18() {
        // +10 (stored -10): threshold = 19 + (-10) = 9
        for si in 1...8 {
            XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: -10, strokeIndex: si), 0, "SI \(si)")
        }
        for si in 9...18 {
            XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: -10, strokeIndex: si), -1, "SI \(si)")
        }
    }

    func testAbsolute_scratch_zeroEverywhere() {
        for si in 1...18 {
            XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 0, strokeIndex: si), 0, "SI \(si)")
        }
    }

    func testAbsolute_hc18_oneEverywhere() {
        for si in 1...18 {
            XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 18, strokeIndex: si), 1, "SI \(si)")
        }
    }

    func testAbsolute_hc20_twoOnFirst2oneOnRest() {
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 20, strokeIndex: 1), 2)
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 20, strokeIndex: 2), 2)
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 20, strokeIndex: 3), 1)
        XCTAssertEqual(gm.absoluteStrokesGiven(playerHC: 20, strokeIndex: 18), 1)
    }

    // MARK: - ClubEventScoringViewController.strokesOnHole (Club Event net — 18 holes)

    func testClubEvent_plusTwo_18hole_zeroOnRanks1to16() {
        for rank in 1...16 {
            XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: -2.0, holeHCRank: rank, holeCount: 18), 0, "rank \(rank)")
        }
    }

    func testClubEvent_plusTwo_18hole_minusOneOnRanks17and18() {
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: -2.0, holeHCRank: 17, holeCount: 18), -1)
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: -2.0, holeHCRank: 18, holeCount: 18), -1)
    }

    func testClubEvent_scratch_18hole_zeroEverywhere() {
        for rank in 1...18 {
            XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: 0.0, holeHCRank: rank, holeCount: 18), 0, "rank \(rank)")
        }
    }

    // MARK: - ClubEventScoringViewController — 9-hole Play 9

    func testClubEvent_plusTwo_9hole_zeroOnRanks1to8() {
        // +2 halved = +1 → threshold = 9+1+(−1) = 9; only rank 9 gets −1
        for rank in 1...8 {
            XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: -2.0, holeHCRank: rank, holeCount: 9), 0, "rank \(rank)")
        }
    }

    func testClubEvent_plusTwo_9hole_minusOneOnRank9() {
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: -2.0, holeHCRank: 9, holeCount: 9), -1)
    }

    // MARK: - ClubEventScoringViewController — 90% allowance

    func testClubEvent_allowance90pct_plusTwo_roundsToMinusTwo() {
        // −2.0 × 0.9 = −1.8 → rounds to −2.0
        let allowanceHC = (-2.0 * 0.9).rounded()
        XCTAssertEqual(Int(allowanceHC), -2)
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: allowanceHC, holeHCRank: 17, holeCount: 18), -1)
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: allowanceHC, holeHCRank: 18, holeCount: 18), -1)
        XCTAssertEqual(ClubEventScoringViewController.strokesOnHole(playerHC: allowanceHC, holeHCRank: 16, holeCount: 18), 0)
    }

    // MARK: - BestBallEngine.rawStrokes (Remote Best Ball Nassau)

    func testBestBall_plusTwo_18hole_zeroOnRanks1to16() {
        for rank in 1...16 {
            XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: rank, holeCount: 18), 0, "rank \(rank)")
        }
    }

    func testBestBall_plusTwo_18hole_minusOneOnRanks17and18() {
        XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: 17, holeCount: 18), -1)
        XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: 18, holeCount: 18), -1)
    }

    func testBestBall_plusTwo_9hole_minusOneOnRanks8and9() {
        // effectiveHC passed directly (no halving): threshold = 9+1+(−2) = 8
        for rank in 1...7 {
            XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: rank, holeCount: 9), 0, "rank \(rank)")
        }
        XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: 8, holeCount: 9), -1)
        XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: 9, holeCount: 9), -1)
    }

    func testBestBall_scratch_zeroEverywhere() {
        for rank in 1...18 {
            XCTAssertEqual(BestBallEngine.rawStrokes(effectiveHC: 0, holeRank: rank), 0, "rank \(rank)")
        }
    }

    func testBestBall_plusTwo_netScoreOnEasiestHoles() {
        // A +2 player shooting par (0) on HC17 and HC18 has net = par - (-1) = par + 1
        let grossOnEasiest = 4   // par 4
        let strokes = BestBallEngine.rawStrokes(effectiveHC: -2, holeRank: 17, holeCount: 18)
        let net = grossOnEasiest - strokes
        XCTAssertEqual(net, 5)   // gives a stroke TO the field, net is worse than gross
    }
}
