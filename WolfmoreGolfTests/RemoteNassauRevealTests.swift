import XCTest
@testable import WolfmoreGolf

final class RemoteNassauRevealTests: XCTestCase {

    // MARK: - shouldHideNine

    func testMatchEnded_revealsHiddenNine() {
        // Opponent quit mid-nine, then one player archived the match.
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: true,
                myNineDone: true,
                oppLastScoreInterval: 7200  // 2 h — still under 4 h threshold
            ),
            "Match ended → reveal even if opponent never finished"
        )
    }

    func testOppIdleOver4h_myNineDone_reveals() {
        // I finished the front nine; opponent's last score was 5 hours ago.
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 4 * 3600 + 1  // just over 4 h
            ),
            "Opponent idle 4+ h after I finished → reveal"
        )
    }

    func testOppIdleUnder4h_myNineDone_stillPending() {
        // I finished; opponent last scored 3 hours ago — not long enough.
        XCTAssertTrue(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 3 * 3600
            ),
            "Opponent idle under 4 h → still pending"
        )
    }

    func testNormalCompletion_reveals() {
        // Both players finished all 9 holes — standard completion.
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: true,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 60
            ),
            "Normal nine completion → reveal"
        )
    }

    func testMissingCourseFalse_neverHides() {
        // Course is in the local library — hiding predicate never fires.
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: false,
                nineComplete: false,
                matchEnded: false,
                myNineDone: false,
                oppLastScoreInterval: nil
            ),
            "Course present in library → never hide"
        )
    }

    func testMyNineNotDone_oppIdle4h_stillPending() {
        // Opponent is idle 5 hours BUT I haven't finished my nine yet — no reveal.
        XCTAssertTrue(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: false,
                oppLastScoreInterval: 5 * 3600
            ),
            "I haven't finished yet → idle rule doesn't apply"
        )
    }

    func testNoOppScoresAndMatchNew_stillPending() {
        // Match just created, no opponent scores, I haven't finished — hidden.
        XCTAssertTrue(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 1800  // 30 min since match created, no opp scores
            ),
            "No opp scores and match is fresh → pending"
        )
    }
}
