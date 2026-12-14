import XCTest
@testable import WolfmoreGolf

final class RemoteNassauFallbackTests: XCTestCase {

    // MARK: - Helpers

    /// 9 pairs where host wins every hole by 1 net stroke.
    private func winningPairs(count: Int = 9) -> [PairedHole] {
        (0..<count).map { i in
            PairedHole(
                hcRank: i + 1, hostPhysicalHole: i + 1,
                hostScore: 4, hostNetScore: 4, hostStrokes: 0, hostPar: 4,
                opponentPhysicalHole: i + 1,
                opponentScore: 5, opponentNetScore: 5, opponentStrokes: 0, opponentPar: 4,
                netResult: 1
            )
        }
    }

    private func config(pairs: [PairedHole], hideResults: Bool) -> ScorecardConfig {
        ScorecardConfig(
            ownerName: "Host", opponentName: "Guest",
            ownerCourse: "Course A", opponentCourse: "Course B",
            pairs: pairs,
            stake: 5, trigger: 2,
            pressMode: .off, isV2: false,
            isSameCourse: false, posLabel: "#",
            title: "Test", hideResults: hideResults
        )
    }

    // MARK: - hideResults = true

    func testHideResults_holeResultIsZeroForAllHoles() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: true))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        XCTAssertEqual(holes.count, 9)
        for hd in holes {
            XCTAssertEqual(hd.holeResult, 0, "hole \(hd.matchPos) holeResult should be 0 when hiding")
        }
    }

    func testHideResults_runningNetIsNilForAllHoles() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: true))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        for hd in holes {
            XCTAssertNil(hd.runningNet, "hole \(hd.matchPos) runningNet should be nil when hiding")
        }
    }

    func testHideResults_hideResultFlagSetOnAllHoles() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: true))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        for hd in holes {
            XCTAssertTrue(hd.hideResult, "hole \(hd.matchPos) hideResult should be true when hiding")
        }
    }

    func testHideResults_subtotalResultIsDash() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: true))
        let results: [String] = items.compactMap {
            if case .subtotal(_, _, _, let r) = $0 { return r }
            return nil
        }
        XCTAssertFalse(results.isEmpty)
        for r in results {
            XCTAssertEqual(r, "—", "subtotal result should be '—' when hiding")
        }
    }

    func testHideResults_grossScoresStillVisible() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: true))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        for hd in holes {
            XCTAssertNotNil(hd.yourGross, "yourGross should still be visible when hiding results")
            XCTAssertNotNil(hd.oppGross,  "oppGross should still be visible when hiding results")
        }
    }

    func testComputeNetMoney_hideResults_returnsPending() {
        let result = ScorecardRenderer.computeNetMoney(config: config(pairs: winningPairs(), hideResults: true))
        XCTAssertEqual(result, "Pending")
    }

    // MARK: - hideResults = false (baseline — same data shows real results)

    func testNoHide_holeResultReflectsActualWinner() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: false))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        XCTAssertFalse(holes.isEmpty)
        for hd in holes {
            XCTAssertEqual(hd.holeResult, 1, "host wins every hole so holeResult should be 1")
        }
    }

    func testNoHide_runningNetIncreases() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: false))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        for (i, hd) in holes.enumerated() {
            XCTAssertEqual(hd.runningNet, i + 1, "runningNet after hole \(i + 1) should be \(i + 1)")
        }
    }

    func testNoHide_hideResultFlagFalse() {
        let items = ScorecardBuilder.build(config: config(pairs: winningPairs(), hideResults: false))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        for hd in holes {
            XCTAssertFalse(hd.hideResult, "hideResult should be false when not hiding")
        }
    }

    func testComputeNetMoney_noHide_showsRealMoney() {
        let result = ScorecardRenderer.computeNetMoney(config: config(pairs: winningPairs(), hideResults: false))
        XCTAssertNotEqual(result, "Pending")
        XCTAssertTrue(result.contains("Host"), "money line should name the winner")
    }

    // MARK: - Partial round (some holes unscored) with hideResults

    func testHideResults_partialRound_waitingDisplayStillWorks() {
        // 5 holes both scored, 4 holes only owner scored
        let mixed: [PairedHole] = (0..<9).map { i in
            let opp = i < 5 ? 5 : nil
            return PairedHole(
                hcRank: i + 1, hostPhysicalHole: i + 1,
                hostScore: 4, hostNetScore: 4, hostStrokes: 0, hostPar: 4,
                opponentPhysicalHole: i + 1,
                opponentScore: opp, opponentNetScore: opp, opponentStrokes: 0, opponentPar: 4,
                netResult: opp != nil ? 1 : 0
            )
        }
        let items = ScorecardBuilder.build(config: config(pairs: mixed, hideResults: true))
        let holes: [ScorecardBuilder.HoleData] = items.compactMap {
            if case .hole(let hd) = $0 { return hd }
            return nil
        }
        // All 9 holes should appear, none should leak running net
        XCTAssertEqual(holes.count, 9)
        for hd in holes {
            XCTAssertNil(hd.runningNet)
            XCTAssertEqual(hd.holeResult, 0)
        }
    }
}
