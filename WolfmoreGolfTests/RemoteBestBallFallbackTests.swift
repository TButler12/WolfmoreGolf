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

    // MARK: - isValidCourseArrays

    func testIsValid_valid18hole_returnsTrue() {
        let pars = Array(repeating: 4, count: 18)
        let hcs  = Array(1...18)
        XCTAssertTrue(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs))
    }

    func testIsValid_valid9hole_returnsTrue() {
        let pars = Array(repeating: 4, count: 9)
        let hcs  = Array(1...9)
        XCTAssertTrue(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs))
    }

    func testIsValid_wrongLength_returnsFalse() {
        let pars = Array(repeating: 4, count: 10)
        let hcs  = Array(1...10)
        XCTAssertFalse(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs),
                       "Length 10 is not 9 or 18")
    }

    func testIsValid_parOutOfRange_returnsFalse() {
        var pars = Array(repeating: 4, count: 18)
        pars[0] = 2  // invalid par
        let hcs = Array(1...18)
        XCTAssertFalse(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs),
                       "Par 2 is below minimum 3")
    }

    func testIsValid_hcDuplicate_returnsFalse() {
        let pars = Array(repeating: 4, count: 18)
        var hcs  = Array(1...18)
        hcs[0] = 2  // duplicate: two 2s
        XCTAssertFalse(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs),
                       "Duplicate HC values should fail")
    }

    func testIsValid_hcCountMismatch_returnsFalse() {
        let pars = Array(repeating: 4, count: 18)
        let hcs  = Array(1...9)   // 9 HCs for 18 pars
        XCTAssertFalse(LiveNassauViewController.isValidCourseArrays(pars: pars, hcs: hcs))
    }

    // MARK: - courseArraysUsable

    func testUsable_18holeIn18holeMatch_returnsTrue() {
        let pars = Array(repeating: 4, count: 18)
        let hcs  = Array(1...18)
        XCTAssertTrue(LiveNassauViewController.courseArraysUsable(pars: pars, hcs: hcs, matchIsNineHole: false))
    }

    func testUsable_9holeIn18holeMatch_returnsFalse() {
        let pars = Array(repeating: 4, count: 9)
        let hcs  = Array(1...9)
        XCTAssertFalse(LiveNassauViewController.courseArraysUsable(pars: pars, hcs: hcs, matchIsNineHole: false),
                       "9-element array in 18-hole match is treated as missing")
    }

    func testUsable_9holeIn9holeMatch_returnsTrue() {
        let pars = Array(repeating: 4, count: 9)
        let hcs  = Array(1...9)
        XCTAssertTrue(LiveNassauViewController.courseArraysUsable(pars: pars, hcs: hcs, matchIsNineHole: true),
                      "9-element array is valid in a 9-hole match")
    }

    func testUsable_invalidArrays_returnsFalse() {
        let pars = [2, 4, 4, 4, 4, 4, 4, 4, 4]  // par 2 invalid
        let hcs  = Array(1...9)
        XCTAssertFalse(LiveNassauViewController.courseArraysUsable(pars: pars, hcs: hcs, matchIsNineHole: true))
    }

    // MARK: - oppCourseDataPresent

    func testOppPresent_validStoredArrays_returnsTrue() {
        let pars = Array(repeating: 4, count: 18)
        let hcs  = Array(1...18)
        XCTAssertTrue(
            LiveNassauViewController.oppCourseDataPresent(
                storedPars: pars, storedHcs: hcs,
                courseName: "Some Unknown Course", matchIsNineHole: false),
            "Valid stored arrays → present, even if course not in library")
    }

    func testOppPresent_nullArrays_notInLibrary_returnsFalse() {
        XCTAssertFalse(
            LiveNassauViewController.oppCourseDataPresent(
                storedPars: nil, storedHcs: nil,
                courseName: "ZZZ Nonexistent Course XYZ 99999", matchIsNineHole: false),
            "No stored arrays + not in library → missing")
    }

    func testOppPresent_9holeArrayIn18holeMatch_notInLibrary_returnsFalse() {
        let pars = Array(repeating: 4, count: 9)
        let hcs  = Array(1...9)
        XCTAssertFalse(
            LiveNassauViewController.oppCourseDataPresent(
                storedPars: pars, storedHcs: hcs,
                courseName: "ZZZ Nonexistent Course XYZ 99999", matchIsNineHole: false),
            "9-element arrays in 18-hole match are treated as missing")
    }

    func testOppPresent_invalidStoredArrays_notInLibrary_returnsFalse() {
        let pars = [2, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4]  // par 2 invalid
        let hcs  = Array(1...18)
        XCTAssertFalse(
            LiveNassauViewController.oppCourseDataPresent(
                storedPars: pars, storedHcs: hcs,
                courseName: "ZZZ Nonexistent Course XYZ 99999", matchIsNineHole: false),
            "Invalid stored arrays → treated as missing")
    }

    // MARK: - Nassau scoring: resolveOppCourseProfile
    // Profile.hcs feeds directly into NassauEngine.pops(for:strokeIndex:) →
    // different HC ranks → different stroke assignments.

    func testNassauScoring_storedArraysProduceProfileWithCorrectHCs() {
        let storedPars: [Int] = [4,4,3,4,5,3,4,4,5,4,3,4,4,5,4,3,4,5]
        let storedHCs:  [Int] = [7,13,11,1,3,15,9,5,17,2,16,10,8,6,4,18,12,14]
        let profile = LiveNassauViewController.resolveOppCourseProfile(
            storedPars: storedPars,
            storedHcs: storedHCs,
            courseName: "ZZZ Nonexistent Course XYZ 99999",
            matchIsNineHole: false)
        XCTAssertNotNil(profile,
            "Valid stored arrays produce a profile even when course is not in CourseLibrary")
        XCTAssertEqual(profile?.hcs, storedHCs,
            "Profile HCs must match stored HCs — these feed directly into stroke calculations")
        XCTAssertEqual(profile?.pars, storedPars)
    }

    func testNassauScoring_nullStoredArraysYieldNilProfileForUnknownCourse() {
        let profile = LiveNassauViewController.resolveOppCourseProfile(
            storedPars: nil, storedHcs: nil,
            courseName: "ZZZ Nonexistent Course XYZ 99999",
            matchIsNineHole: false)
        XCTAssertNil(profile,
            "No stored arrays + course not in library → nil profile → triggers hide-results fallback")
    }

    // MARK: - Best Ball scoring: remoteHoleHCRank
    // Returned rank feeds into BestBallEngine.rawStrokes(effectiveHC:holeRank:) →
    // rank 1 (hardest) gives strokes to more players than rank 18 (easiest).

    func testBestBallScoring_storedHCOverridesEntryHC() {
        // Stored: hole 3 is rank 1 (hardest). Entry (from score record): rank 9.
        let stored = [4, 2, 1, 7, 8, 5, 3, 9, 6, 10, 11, 12, 13, 14, 15, 16, 17, 18]
        let result = LiveBestBallViewController.remoteHoleHCRank(
            hole: 3, storedHCs: stored, entryHC: 9, fallback: 3)
        XCTAssertEqual(result, 1, "Stored rank 1 should override entry rank 9 — different stroke outcome")
    }

    func testBestBallScoring_emptyStoredHCFallsBackToEntryHC() {
        let result = LiveBestBallViewController.remoteHoleHCRank(
            hole: 3, storedHCs: [], entryHC: 9, fallback: 3)
        XCTAssertEqual(result, 9, "No stored arrays → use entry HC from score record")
    }

    func testBestBallScoring_emptyStoredAndZeroEntryFallsBackToPairRank() {
        let result = LiveBestBallViewController.remoteHoleHCRank(
            hole: 3, storedHCs: [], entryHC: 0, fallback: 7)
        XCTAssertEqual(result, 7, "Zero entry HC → use pair-rank fallback")
    }

    // MARK: - computePairingFromArrays

    func testComputePairingFromArrays_produces18Pairs() {
        let pA = [4,4,3,4,5,4,5,3,4,3,5,4,4,4,5,4,3,4]
        let hA = [13,9,15,5,7,11,1,17,3,14,2,6,16,8,12,4,18,10]
        let pB = [4,3,5,4,4,4,5,3,4,5,4,4,3,4,3,5,4,4]
        let hB = [1,7,15,13,11,5,17,9,3,16,2,8,18,14,12,4,6,10]
        let pairs = RemoteNassauPairing.computePairingFromArrays(parsA: pA, hcsA: hA, parsB: pB, hcsB: hB)
        XCTAssertEqual(pairs.count, 18, "must produce exactly 18 pairs")
        XCTAssertTrue(pairs.allSatisfy { $0.count == 2 }, "each pair must have 2 indices")
    }

    func testComputePairingFromArrays_courseNotInLibrary_pairsBuilt() {
        // Reproduces BF57XQ: Laurel Ridge CC (not in library) vs Cambrian Ridge.
        // Before the fix, computeStoredPairing returned nil → pairing=[].
        // After the fix, computePairingFromArrays is used instead → 18 pairs.
        let hcsA = [13,9,15,5,7,11,1,17,3,14,2,6,16,8,12,4,18,10]
        let hcsB = [1,7,15,13,11,5,17,9,3,16,2,8,18,14,12,4,6,10]
        let parsA = [4,4,3,4,5,4,5,3,4,3,5,4,4,4,5,4,3,4]
        let parsB = [4,3,5,4,4,4,5,3,4,5,4,4,3,4,3,5,4,4]
        XCTAssertNil(RemoteNassauPairing.computeStoredPairing(
            courseAName: "Laurel Ridge Country Club",
            courseBName: "Cambrian Ridge (Canyon / Loblolly)"),
            "pre-condition: Laurel Ridge CC is not in CourseLibrary")
        let pairs = RemoteNassauPairing.computePairingFromArrays(parsA: parsA, hcsA: hcsA, parsB: parsB, hcsB: hcsB)
        XCTAssertEqual(pairs.count, 18, "stored arrays produce 18 pairs even when library lookup fails")
    }

    // MARK: - resolveMatchPairing (load-path: BF57XQ case)

    func testResolveMatchPairing_emptyStoredPairing_fallsBackToArrays() {
        let pA = [4,4,3,4,5,4,5,3,4,3,5,4,4,4,5,4,3,4]
        let hA = [13,9,15,5,7,11,1,17,3,14,2,6,16,8,12,4,18,10]
        let pB = [4,3,5,4,4,4,5,3,4,5,4,4,3,4,3,5,4,4]
        let hB = [1,7,15,13,11,5,17,9,3,16,2,8,18,14,12,4,6,10]
        let result = LiveBestBallViewController.resolveMatchPairing(
            matchPairing: [],   // empty stored pairing — the BF57XQ DB state
            parsA: pA, hcsA: hA, parsB: pB, hcsB: hB)
        XCTAssertEqual(result.count, 18, "empty stored pairing falls back to array-computed pairing")
    }

    func testResolveMatchPairing_nilPairing_noArrays_returnsEmpty() {
        let result = LiveBestBallViewController.resolveMatchPairing(
            matchPairing: nil, parsA: nil, hcsA: nil, parsB: nil, hcsB: nil)
        XCTAssertTrue(result.isEmpty, "nil pairing + no arrays → empty (Pending state)")
    }

    // MARK: - emptyResultsViewModel (Pending vs Not started)

    func testEmptyResultsViewModel_pairingMissing_isPending() {
        let vm = LiveBestBallViewController.emptyResultsViewModel(pairingBuilt: false, title: "Front 9")
        XCTAssertTrue(vm.isPending, "no pairing → Pending, not Not started")
        XCTAssertEqual(vm.statusLine, "Pending")
        XCTAssertEqual(vm.waitingNote, "Waiting for course data")
    }

    func testEmptyResultsViewModel_pairingBuiltZeroScores_isNotStarted() {
        let vm = LiveBestBallViewController.emptyResultsViewModel(pairingBuilt: true, title: "Front 9")
        XCTAssertFalse(vm.isPending)
        XCTAssertEqual(vm.statusLine, "Not started")
        XCTAssertNil(vm.waitingNote)
        XCTAssertTrue(vm.isStatusMuted)
    }
}
