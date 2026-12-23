import XCTest
@testable import WolfmoreGolf

final class RemoteBestBallFallbackTests: XCTestCase {

    typealias Entry = LiveBestBallViewController.HoleEntry

    // MARK: - Helpers

    private func filledEntries(side: String, front: Bool, bothTeams: Bool = true) -> [String: Entry] {
        var d: [String: Entry] = [:]
        let range = front ? (1...9) : (10...18)
        for hole in range {
            var e1 = Entry(); e1.gross = 4
            d["\(side):1:\(hole)"] = e1
            if bothTeams {
                var e2 = Entry(); e2.gross = 5
                d["\(side):2:\(hole)"] = e2
            }
        }
        return d
    }

    // MARK: - sideNineDone

    func testSideNineDone_bothTeamsScored_returnsTrue() {
        let entries = filledEntries(side: "B", front: true)
        XCTAssertTrue(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true))
    }

    func testSideNineDone_onlyTeam1Scored_returnsFalse() {
        let entries = filledEntries(side: "B", front: true, bothTeams: false)
        XCTAssertFalse(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true))
    }

    func testSideNineDone_missingHole_returnsFalse() {
        var entries = filledEntries(side: "B", front: true)
        entries.removeValue(forKey: "B:1:5")
        XCTAssertFalse(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true))
    }

    func testSideNineDone_backNine_correctRange() {
        // Only back-nine holes filled — front query should return false, back should return true.
        let entries = filledEntries(side: "B", front: false)
        XCTAssertFalse(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true),
                       "front query on back-only data should be false")
        XCTAssertTrue(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: false),
                      "back query on back-only data should be true")
    }

    func testSideNineDone_pickedUp_countsAsScored() {
        var entries: [String: Entry] = [:]
        for hole in 1...9 {
            var e1 = Entry(); e1.pickedUp = true
            var e2 = Entry(); e2.gross = 4
            entries["B:1:\(hole)"] = e1
            entries["B:2:\(hole)"] = e2
        }
        XCTAssertTrue(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true),
                      "pickedUp should count as scored")
    }

    func testSideNineDone_zeroGrossNotPickedUp_returnsFalse() {
        var entries = filledEntries(side: "B", front: true)
        var empty = Entry()  // gross=0, pickedUp=false
        empty.gross = 0
        entries["B:1:3"] = empty
        XCTAssertFalse(LiveBestBallViewController.sideNineDone(entries: entries, side: "B", front: true),
                       "zero gross without pickedUp is unscored")
    }

    // MARK: - firstUnscoredHole

    func testFirstUnscoredHole_noScores_returnsHole10() {
        let entries: [String: Entry] = [:]
        XCTAssertEqual(LiveBestBallViewController.firstUnscoredHole(entries: entries, side: "B", front: false), 10,
                       "Empty entries: first back-nine unscored hole is 10")
    }

    func testFirstUnscoredHole_hole10Scored_returnsHole11() {
        var entries: [String: Entry] = [:]
        var e1 = Entry(); e1.gross = 4
        var e2 = Entry(); e2.gross = 5
        entries["B:1:10"] = e1
        entries["B:2:10"] = e2
        XCTAssertEqual(LiveBestBallViewController.firstUnscoredHole(entries: entries, side: "B", front: false), 11,
                       "Hole 10 scored by both: next unscored is 11")
    }

    func testFirstUnscoredHole_allBackNineScored_returnsNil() {
        let entries = filledEntries(side: "B", front: false)
        XCTAssertNil(LiveBestBallViewController.firstUnscoredHole(entries: entries, side: "B", front: false),
                     "All back-nine holes scored: returns nil")
    }

    // MARK: - shouldHideNine integration (via LiveNassauViewController.shouldHideNine)

    func testHideNine_missingCourse_frontStillPending() {
        XCTAssertTrue(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: false,
                oppLastScoreInterval: nil
            ),
            "Missing course + not complete + not ended → pending"
        )
    }

    func testHideNine_matchEnded_reveals() {
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: true,
                myNineDone: false,
                oppLastScoreInterval: nil
            ),
            "Match ended → reveal even if nine not finished"
        )
    }

    func testHideNine_myNineDoneAndOppIdle4h_reveals() {
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 4 * 3600 + 1
            ),
            "My nine done + opp idle 4+ h → reveal"
        )
    }

    func testHideNine_myNineDoneButOppActive_pending() {
        XCTAssertTrue(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: false,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 3 * 3600
            ),
            "My nine done but opp still active → still pending"
        )
    }

    func testHideNine_allPlayersFinished_reveals() {
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: true,
                nineComplete: true,
                matchEnded: false,
                myNineDone: true,
                oppLastScoreInterval: 60
            ),
            "Nine complete → reveal"
        )
    }

    func testHideNine_coursePresent_neverHides() {
        XCTAssertFalse(
            LiveNassauViewController.shouldHideNine(
                missingCourse: false,
                nineComplete: false,
                matchEnded: false,
                myNineDone: false,
                oppLastScoreInterval: nil
            ),
            "Course in library → never hide"
        )
    }
}
