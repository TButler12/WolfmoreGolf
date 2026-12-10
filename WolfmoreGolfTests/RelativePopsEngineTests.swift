import XCTest
@testable import WolfmoreGolf

/// Tests the "play off the low player" relative-stroke allocation used by Nassau,
/// Skins, Wolf (best ball), and Remote Nassau 1v1.
///
/// Convention: plus handicap is stored as a negative Int (+2 → −2).
/// When the low player is +2 (stored −2), a HC-10 player gets 12 strokes
/// because delta = max(0, 10 − (−2)) = 12.
final class RelativePopsEngineTests: XCTestCase {

    // MARK: - Helpers

    private func makeGameData(playerHCs: [Int]) -> GameData {
        var gd = GameData()
        for (i, hc) in playerHCs.enumerated() {
            gd.hcPlayers[i]      = hc
            gd.playerActivated[i] = true
            gd.playerNames[i]    = "P\(i)"
        }
        // Hole index h → SI h+1 (the simplest 1-18 course)
        gd.courseHCToPass = Array(1...18)
        return gd
    }

    // MARK: - Delta computation

    func testDelta_plusTwoLow_hcTenGetsGwelve() {
        let baseHC   = [-2, 10].min()!      // the +2 player is the low man
        XCTAssertEqual(baseHC, -2)
        XCTAssertEqual(max(0, 10  - baseHC), 12)   // HC 10 gets 12 pops
        XCTAssertEqual(max(0, (-2) - baseHC), 0)   // +2 player gets 0
        XCTAssertEqual(max(0, 18  - baseHC), 20)   // HC 18 gets 20 pops
    }

    // MARK: - NassauEngine.pops — the shared relative-HC formula
    // Nassau, Remote Nassau 1v1, and Wolf (bbPops) all use this exact formula.

    func testPops_zero_noStrokesAnywhere() {
        for si in 1...18 { XCTAssertEqual(NassauEngine.pops(for: 0, strokeIndex: si), 0, "SI \(si)") }
    }

    func testPops_twelve_oneOnSI1to12() {
        for si in 1...12 { XCTAssertEqual(NassauEngine.pops(for: 12, strokeIndex: si), 1, "SI \(si)") }
    }

    func testPops_twelve_zeroOnSI13to18() {
        for si in 13...18 { XCTAssertEqual(NassauEngine.pops(for: 12, strokeIndex: si), 0, "SI \(si)") }
    }

    func testPops_twenty_twoOnSI1and2_oneOnRest() {
        // delta=20: d > 18 → 1 + (si <= 2 ? 1 : 0)
        XCTAssertEqual(NassauEngine.pops(for: 20, strokeIndex: 1), 2)
        XCTAssertEqual(NassauEngine.pops(for: 20, strokeIndex: 2), 2)
        for si in 3...18 { XCTAssertEqual(NassauEngine.pops(for: 20, strokeIndex: si), 1, "SI \(si)") }
    }

    func testPops_negativeClampedToZero() {
        // The inner max(0, delta) in pops guards against stray negative input
        for si in 1...18 { XCTAssertEqual(NassauEngine.pops(for: -5, strokeIndex: si), 0, "SI \(si)") }
    }

    // MARK: - NassauEngine.strokesGiven — integration with GameData

    func testNassau_1v1_plusTwoLow_selfGetsZeroStrokes() {
        let gd = makeGameData(playerHCs: [-2, 10])
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        for h in 0..<18 {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 0, holeIndex: h, match: m),
                           0, "hole \(h+1)")
        }
    }

    func testNassau_1v1_plusTwoLow_hcTenGetsOneOnFirstGwelveHoles() {
        let gd = makeGameData(playerHCs: [-2, 10])
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        // courseHCToPass=[1..18] → hole h has SI h+1; delta=12 → pop on SI 1-12 (holes 0-11)
        for h in 0..<12 {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: h, match: m),
                           1, "hole \(h+1)")
        }
        for h in 12..<18 {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: h, match: m),
                           0, "hole \(h+1)")
        }
    }

    func testNassau_2v2_plusTwoLow_allDeltasCorrect() {
        // Team A: +2 (index 0), HC 5 (index 1) vs Team B: HC 10 (index 2), HC 18 (index 3)
        // baseHC = -2; deltas: 0, 7, 12, 20
        let gd = makeGameData(playerHCs: [-2, 5, 10, 18])
        let m  = NassauMatch(title: "t", format: .twoVsTwo,
                             team1PlayerIndexes: [0, 1], team2PlayerIndexes: [2, 3])

        // +2 player: 0 everywhere
        for h in 0..<18 {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 0, holeIndex: h, match: m),
                           0, "+2 hole \(h+1)")
        }
        // HC-5: delta=7 → pop on SI 1-7 (holes 0-6)
        for h in 0..<7  { XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: h, match: m), 1, "HC5 h\(h+1)") }
        for h in 7..<18 { XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: h, match: m), 0, "HC5 h\(h+1)") }
        // HC-10: delta=12 → pop on SI 1-12 (holes 0-11)
        for h in 0..<12  { XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 2, holeIndex: h, match: m), 1, "HC10 h\(h+1)") }
        for h in 12..<18 { XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 2, holeIndex: h, match: m), 0, "HC10 h\(h+1)") }
        // HC-18: delta=20 → 2 on SI 1-2 (holes 0-1), 1 on SI 3-18 (holes 2-17)
        XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: 0, match: m), 2)
        XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: 1, match: m), 2)
        for h in 2..<18 { XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: h, match: m), 1, "HC18 h\(h+1)") }
    }

    // MARK: - SkinsEngine.popsForPlayer

    func testSkins_plusTwoLow_selfGetsZeroStrokes() {
        let gd    = makeGameData(playerHCs: [-2, 5, 10, 18])
        let state = SkinsState()
        for h in 0..<18 {
            XCTAssertEqual(SkinsEngine.popsForPlayer(0, hole: h, gameData: gd, state: state), 0, "hole \(h+1)")
        }
    }

    func testSkins_hcTenVsPlusTwoLow_getsGwelveStrokes() {
        let gd    = makeGameData(playerHCs: [-2, 5, 10, 18])
        let state = SkinsState()
        for h in 0..<12  { XCTAssertEqual(SkinsEngine.popsForPlayer(2, hole: h, gameData: gd, state: state), 1, "h\(h+1)") }
        for h in 12..<18 { XCTAssertEqual(SkinsEngine.popsForPlayer(2, hole: h, gameData: gd, state: state), 0, "h\(h+1)") }
    }

    func testSkins_hcEighteenVsPlusTwoLow_twoPogsOnHardestTwo() {
        // delta=20 → 2 strokes on SI 1-2 (holes 0-1), 1 on SI 3-18 (holes 2-17)
        let gd    = makeGameData(playerHCs: [-2, 5, 10, 18])
        let state = SkinsState()
        XCTAssertEqual(SkinsEngine.popsForPlayer(3, hole: 0, gameData: gd, state: state), 2)
        XCTAssertEqual(SkinsEngine.popsForPlayer(3, hole: 1, gameData: gd, state: state), 2)
        for h in 2..<18 { XCTAssertEqual(SkinsEngine.popsForPlayer(3, hole: h, gameData: gd, state: state), 1, "h\(h+1)") }
    }

    // MARK: - Wolf (bbPops is a private nested function in GameViewController)
    // The formula is identical to NassauEngine.pops; we verify the delta computation
    // and exercise the same pops function as a proxy.

    func testWolf_deltaFormula_plusTwoLow_correctDeltas() {
        // GameViewController.bbPops: hcDelta = g.hcPlayers[seat] - baseHC
        // where baseHC = activeSeats.map { g.hcPlayers[$0] }.min() ?? 0
        let hcPlayers = [-2, 5, 10, 18]
        let baseHC    = hcPlayers.min()!
        XCTAssertEqual(baseHC, -2)

        let deltas = hcPlayers.map { max(0, $0 - baseHC) }
        XCTAssertEqual(deltas, [0, 7, 12, 20])

        // bbPops is equivalent to NassauEngine.pops — confirm expected stroke counts
        XCTAssertEqual(NassauEngine.pops(for: deltas[0], strokeIndex: 1),  0)  // +2 player: 0 pops
        XCTAssertEqual(NassauEngine.pops(for: deltas[2], strokeIndex: 12), 1)  // HC 10: pop on SI 12
        XCTAssertEqual(NassauEngine.pops(for: deltas[2], strokeIndex: 13), 0)  // HC 10: no pop on SI 13
        XCTAssertEqual(NassauEngine.pops(for: deltas[3], strokeIndex: 1),  2)  // HC 18: 2 pops on SI 1
    }

    // MARK: - Remote Nassau 1v1 (LiveNassauViewController.makePairedHole)
    // Delta computation in that file: hostDelta = max(0, hostHC - oppHC)
    // Then NassauEngine.pops(for: hostDelta, strokeIndex: SI) is called.

    func testRemote_plusTwoHostVsScratchOpp() {
        // +2 host vs scratch opp: host gets 0 pops, opp gets 2 pops.
        // Relative engine: pops(for:2, strokeIndex:SI) = 1 when SI ≤ 2 (the 2 HARDEST holes),
        // not the 2 easiest. That's the golf rule — scratch receives strokes from the +2 baseline.
        let hostHC    = -2
        let oppHC     = 0
        let hostDelta = max(0, hostHC - oppHC)
        let oppDelta  = max(0, oppHC  - hostHC)
        XCTAssertEqual(hostDelta, 0)
        XCTAssertEqual(oppDelta,  2)
        for si in 1...18 { XCTAssertEqual(NassauEngine.pops(for: hostDelta, strokeIndex: si), 0, "host SI \(si)") }
        // Opp (scratch vs +2 baseline) gets 1 stroke on the 2 hardest holes (SI 1, 2)
        XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: 1), 1)
        XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: 2), 1)
        for si in 3...18 { XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: si), 0, "opp SI \(si)") }
    }

    func testRemote_plusTwoHostVsHCTen() {
        let hostHC    = -2
        let oppHC     = 10
        let hostDelta = max(0, hostHC - oppHC)
        let oppDelta  = max(0, oppHC  - hostHC)
        XCTAssertEqual(hostDelta, 0)
        XCTAssertEqual(oppDelta, 12)
        for si in 1...18 { XCTAssertEqual(NassauEngine.pops(for: hostDelta, strokeIndex: si), 0, "host SI \(si)") }
        for si in 1...12 { XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: si), 1, "opp SI \(si)") }
        for si in 13...18 { XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: si), 0, "opp SI \(si)") }
    }

    func testRemote_bothPlusHandicaps_lowerPlusGetsZero_higherPlusGetsTwoStrokes() {
        // +5 (−5) vs +2 (−2): host=+5, opp=+2
        // hostDelta = max(0, −5 − (−2)) = 0 → +5 player gets 0 pops
        // oppDelta  = max(0, −2 − (−5)) = 3 → +2 player gets 1 pop on SI 1-3
        let hostHC    = -5
        let oppHC     = -2
        let hostDelta = max(0, hostHC - oppHC)
        let oppDelta  = max(0, oppHC  - hostHC)
        XCTAssertEqual(hostDelta, 0)
        XCTAssertEqual(oppDelta,  3)
        for si in 1...18 { XCTAssertEqual(NassauEngine.pops(for: hostDelta, strokeIndex: si), 0, "host SI \(si)") }
        for si in 1...3  { XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: si), 1, "opp SI \(si)") }
        for si in 4...18 { XCTAssertEqual(NassauEngine.pops(for: oppDelta, strokeIndex: si), 0, "opp SI \(si)") }
    }

    // MARK: - Task 1: Explicit base-not-clamped-to-zero verification

    func testNassau_basePlusTwo_notClampedToZero() {
        // If baseHC were clamped to 0: total = max(0, 10-0) = 10 strokes.
        // If baseHC is correctly -2:   total = max(0, 10-(-2)) = 12 strokes.
        let gd = makeGameData(playerHCs: [-2, 10])
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        let total = (0..<18).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 12, "base HC must be −2 (not 0); 10 − (−2) = 12")
    }

    func testSkins_basePlusTwo_notClampedToZero() {
        // Same check for Skins engine — lowCap must be −2, not 0.
        let gd    = makeGameData(playerHCs: [-2, 10])
        let state = SkinsState()
        let total = (0..<18).reduce(0) { $0 + SkinsEngine.popsForPlayer(1, hole: $1, gameData: gd, state: state) }
        XCTAssertEqual(total, 12, "lowCap must be −2 (not 0); 10 − (−2) = 12")
    }

    // MARK: - Task 2: 9-hole — delta halved, allocated by rank within the 9 played holes

    func testNassau_9hole_scratchVsHCTen_getsFiveStrokes() {
        // 10 vs 0 over 9 holes: delta=10 → halved=5; 1 stroke on the 5 hardest of 9
        var gd = makeGameData(playerHCs: [0, 10])
        gd.isNineHoleMatch = true
        let m = NassauMatch(title: "t", format: .oneVsOne,
                            team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        let total = (0..<9).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 5, "9-hole HC-10 vs scratch must yield 5 strokes, not 10")
    }

    func testNassau_9hole_plusTwoLow_hcTenGetsSixStrokes() {
        // +2 low, HC 10: full delta=12, halved=6; 6 strokes on the 6 hardest of 9
        var gd = makeGameData(playerHCs: [-2, 10])
        gd.isNineHoleMatch = true
        let m = NassauMatch(title: "t", format: .oneVsOne,
                            team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        let total = (0..<9).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 6)
    }

    func testNassau_9hole_plusTwoLow_selfGetsZeroStrokes() {
        var gd = makeGameData(playerHCs: [-2, 10])
        gd.isNineHoleMatch = true
        let m = NassauMatch(title: "t", format: .oneVsOne,
                            team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        for h in 0..<9 {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 0, holeIndex: h, match: m), 0, "hole \(h+1)")
        }
    }

    func testNassau_9hole_oddHC_fiveStrokesOnFiveHoles() {
        // Odd-HC course derived from 18-hole layout (front nine has SI 1,3,5,…,17).
        // After halving: delta=5; hcForHole ranks within the 9, so strokes land on
        // the 5 hardest holes by rank — not by raw SI value.
        var gd = makeGameData(playerHCs: [0, 10])
        gd.isNineHoleMatch = true
        gd.courseHCToPass = [1, 3, 5, 7, 9, 11, 13, 15, 17, 2, 4, 6, 8, 10, 12, 14, 16, 18]
        let m = NassauMatch(title: "t", format: .oneVsOne,
                            team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        let total = (0..<9).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 5, "odd-HC 9-hole: must rank within 9 and give 5 strokes, not 3")
    }

    func testSkins_9hole_scratchVsHCTen_getsFiveStrokes() {
        var gd    = makeGameData(playerHCs: [0, 10, 15, 20])
        gd.isNineHoleMatch = true
        let state = SkinsState()
        let total = (0..<9).reduce(0) { $0 + SkinsEngine.popsForPlayer(1, hole: $1, gameData: gd, state: state) }
        XCTAssertEqual(total, 5, "9-hole HC-10 vs scratch Skins must yield 5 strokes, not 10")
    }

    func testSkins_9hole_plusTwoLow_hcTenGetsSixStrokes() {
        var gd    = makeGameData(playerHCs: [-2, 10])
        gd.isNineHoleMatch = true
        let state = SkinsState()
        let total = (0..<9).reduce(0) { $0 + SkinsEngine.popsForPlayer(1, hole: $1, gameData: gd, state: state) }
        XCTAssertEqual(total, 6)
    }

    // MARK: - WolfSpectatorViewController bbPops — 9-hole halving
    // bbPops is a nested closure in configureAsMatchPlayTotals / configureAsBestBallNetTotals.
    // It uses the same NassauEngine.pops formula; we test the delta logic and 9-hole
    // flag derivation (coursePars.count == 9) independently.

    func testSpectator_bbPops_18hole_hcTenVsScratch_getsTen() {
        // 18-hole: coursePars.count == 18 → isNineHoleMatch = false, delta not halved
        let playerHandicaps = [0, 10]
        let coursePars      = Array(repeating: 4, count: 18)
        let isNineHoleMatch = coursePars.count == 9
        let baseHC          = playerHandicaps.min()!

        XCTAssertFalse(isNineHoleMatch)
        var delta = max(0, playerHandicaps[1] - baseHC)  // 10
        if isNineHoleMatch { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 10)

        let total = (1...18).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 10)
    }

    func testSpectator_bbPops_9hole_hcTenVsScratch_getsFive() {
        // 9-hole: coursePars.count == 9 → isNineHoleMatch = true, delta halved from 10 to 5
        let playerHandicaps = [0, 10]
        let coursePars      = Array(repeating: 4, count: 9)
        let isNineHoleMatch = coursePars.count == 9
        let baseHC          = playerHandicaps.min()!

        XCTAssertTrue(isNineHoleMatch)
        var delta = max(0, playerHandicaps[1] - baseHC)  // 10
        if isNineHoleMatch { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 5)

        // Stroke index ranks 1–9 within the 9 holes; 5 strokes on the 5 hardest
        let total = (1...9).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 5)
    }

    func testSpectator_bbPops_9hole_plusTwoLow_hcTenGetsSix() {
        // +2 low (−2) vs HC 10 over 9 holes: delta=12, halved=6
        let playerHandicaps = [-2, 10]
        let coursePars      = Array(repeating: 4, count: 9)
        let isNineHoleMatch = coursePars.count == 9
        let baseHC          = playerHandicaps.min()!  // −2

        XCTAssertTrue(isNineHoleMatch)
        XCTAssertEqual(baseHC, -2)
        var delta = max(0, playerHandicaps[1] - baseHC)  // 12
        if isNineHoleMatch { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 6)

        let total = (1...9).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 6)
    }
}
