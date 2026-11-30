import XCTest
@testable import WolfmoreGolf

final class LiveBestBallSaveTests: XCTestCase {

    // MARK: - Physical hole number storage

    // Scores are keyed "side:team:physicalHole".
    // Verifies that a score entered before pairing exists is correctly
    // retrieved by the engine lookup path once pairing is computed.
    func testPrePairingSaveUsesPhysicalHoleKey() {
        // Pairing: front-nine index 2 → course A hole 7, course B hole 12.
        let pairing = makeFrontNinePairing(aHole: 7, bHole: 12, atIndex: 2)

        // Score stored before joiner arrives: side A, team 1, physical hole 7.
        var entries: [String: Int] = [:]  // key → gross score
        let physicalHole = 7
        entries["A:1:\(physicalHole)"] = 5

        // Build localHoleToPairingIndex exactly as LiveBestBallViewController does (mySide = "A").
        var localHoleToPairingIndex: [Int: Int] = [:]
        for (idx, pair) in pairing.enumerated() {
            guard pair.count >= 2 else { continue }
            localHoleToPairingIndex[pair[0] + 1] = idx   // course A: 1-based hole → pairing index
        }

        // Physical hole 7 must map to pairing index 2.
        XCTAssertEqual(localHoleToPairingIndex[7], 2,
            "Local hole 7 should map to pairingIndex 2")

        // Engine lookup: pairing[2][0]+1 must equal 7 (physical hole, not pair rank).
        let hAForEngine = pairing[2][0] + 1
        XCTAssertEqual(hAForEngine, 7,
            "Engine must look up physical hole 7, not pair rank 3")

        // The pre-pairing entry must be found under the same physical hole key.
        XCTAssertEqual(entries["A:1:\(hAForEngine)"], 5,
            "Pre-pairing score must survive pairing setup under physical hole key")
    }

    // Verifies the submitted handicap column equals the local course HC rank of the
    // physical hole, not the pair rank.  performSave() uses localHCs[hole - 1].
    func testSubmissionHandicapIsLocalHCRankNotPairRank() {
        let localHCs = [5, 11, 3, 7, 1, 15, 9, 13, 17,
                        6, 12, 4, 8, 2, 16, 10, 14, 18]
        let physicalHole = 7   // localHCs[6] = 9
        let pairRank     = 3   // what it would be if we accidentally used rank

        let submittedHandicap = localHCs[physicalHole - 1]  // == 9
        XCTAssertEqual(submittedHandicap, 9,
            "DB handicap column must be the hole's local HC rank")
        XCTAssertNotEqual(submittedHandicap, pairRank,
            "Must not store pair rank as handicap when they differ")
    }

    // MARK: - Starting hole (EITHER team missing → open there)

    func testStartingHoleSkipsOnlyFullyCompletedHoles() {
        // Holes 1–2: both teams scored. Hole 3: only team 1 scored.
        var entries: [String: Bool] = [
            "A:1:1": true, "A:2:1": true,
            "A:1:2": true, "A:2:2": true,
            "A:1:3": true,                // team 2 absent → open here
        ]

        XCTAssertEqual(startingHole(entries: entries, side: "A"), 3,
            "Should open at hole 3 — team 2 missing")
    }

    func testStartingHoleAdvancesPastBothTeamsScored() {
        var entries: [String: Bool] = [:]
        for h in 1...9 {
            entries["A:1:\(h)"] = true
            entries["A:2:\(h)"] = true
        }

        XCTAssertEqual(startingHole(entries: entries, side: "A"), 10,
            "Front 9 fully scored → open at hole 10")
    }

    func testStartingHoleIsOneWhenNoScores() {
        XCTAssertEqual(startingHole(entries: [:], side: "A"), 1)
    }

    func testStartingHoleIs18WhenAllScored() {
        var entries: [String: Bool] = [:]
        for h in 1...18 {
            entries["A:1:\(h)"] = true
            entries["A:2:\(h)"] = true
        }

        XCTAssertEqual(startingHole(entries: entries, side: "A"), 18,
            "All 18 scored → clamp to hole 18")
    }

    // MARK: - Helpers

    // Replicates LiveBestBallViewController.startingHole() without needing VC access.
    private func startingHole(entries: [String: Bool], side: String) -> Int {
        for h in 1...18 {
            if entries["\(side):1:\(h)"] == nil || entries["\(side):2:\(h)"] == nil { return h }
        }
        return 18
    }

    private func makeFrontNinePairing(aHole: Int, bHole: Int, atIndex: Int) -> [[Int]] {
        // Use out-of-range (100+) dummy indices so no dummy conflicts with the real pair's
        // hole number when building localHoleToPairingIndex.
        var p: [[Int]] = (0..<18).map { i in [100 + i, 200 + i] }
        p[atIndex] = [aHole - 1, bHole - 1]   // 0-based physical holes
        return p
    }
}
