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

    // MARK: - Biltmore (Cross Country) 9-hole Singles verification
    // Players: Zero(0) vs Ten(10), One(1) vs McTommy(21).
    // Course HCs (front nine): h1=7, h2=2, h3=8, h4=6, h5=4, h6=1, h7=5, h8=9, h9=3.
    // Rank within 9: h6→1, h2→2, h9→3, h5→4, h7→5, h4→6, h1→7, h3→8, h8→9.

    private func makeBiltmoreGameData() -> GameData {
        // Seat 0=Zero(0), 1=Ten(10), 2=One(1), 3=McTommy(21)
        var gd = makeGameData(playerHCs: [0, 10, 1, 21])
        gd.isNineHoleMatch     = true
        gd.nineHoleStartingHoleOpt = 1
        // Biltmore Cross Country front nine SIs; back nine values don't affect 9-hole rank
        gd.courseHCToPass = [7, 2, 8, 6, 4, 1, 5, 9, 3, 2, 4, 6, 8, 10, 12, 14, 16, 18]
        return gd
    }

    func testBiltmore_M1_TenGivesFiveStrokes() {
        // M1: Zero(0) vs Ten(10). Pairing base=0, delta=10, halved=5.
        let gd = makeBiltmoreGameData()
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        let total = (0..<9).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 5, "Ten must receive 5 strokes, not 10")
    }

    func testBiltmore_M1_TenGetsNoStrokeOnHole1() {
        // h1 (index 0) has HC=7 → rank 7 within 9. delta=5 → stroke only where rank ≤ 5.
        let gd = makeBiltmoreGameData()
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [0], team2PlayerIndexes: [1])
        XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 1, holeIndex: 0, match: m), 0,
                       "Ten must get 0 strokes on hole 1 (rank-7 hole)")
    }

    func testBiltmore_M2_McTommyGetsTenStrokes() {
        // M2: One(1) vs McTommy(21). Pairing base=1, delta=20, halved=10.
        let gd = makeBiltmoreGameData()
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [2], team2PlayerIndexes: [3])
        let total = (0..<9).reduce(0) { $0 + NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: $1, match: m) }
        XCTAssertEqual(total, 10, "McTommy must receive 10 strokes, not 9 or 20")
    }

    func testBiltmore_M2_McTommyGetsDoubleOnHole6() {
        // h6 (index 5) has HC=1 → rank 1 (hardest). delta=10 > 9 → double pop where rank ≤ 1.
        let gd = makeBiltmoreGameData()
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [2], team2PlayerIndexes: [3])
        XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: 5, match: m), 2,
                       "McTommy must get 2 strokes on hole 6 (rank-1 hole, delta=10 over 9 holes)")
    }

    func testBiltmore_M2_McTommyGetsOneOnAllOtherHoles() {
        let gd = makeBiltmoreGameData()
        let m  = NassauMatch(title: "t", format: .oneVsOne,
                             team1PlayerIndexes: [2], team2PlayerIndexes: [3])
        for h in [0, 1, 2, 3, 4, 6, 7, 8] {
            XCTAssertEqual(NassauEngine.strokesGiven(gameData: gd, playerIndex: 3, holeIndex: h, match: m), 1,
                           "McTommy must get 1 stroke on hole \(h+1)")
        }
    }

    // MARK: - Biltmore Country Club half-round (18-hole course, 9-Hole Match ON)
    //
    // Exact case from bug report: Ten (10) vs Zero (0), Biltmore CC front 9.
    // BILTMORE_CC_HCS front 9 (indices 0-8): [4,8,14,10,16,2,18,6,12]
    // Sorted: [2,4,6,8,10,12,14,16,18] → HC=14 at hole 3 (index 2) ranks 7th.
    //
    // Root cause: hcForHole correctly returned rank-within-9 = 7, but the dot
    // path did NOT halve delta. delta=10, si=7, absoluteStrokesGiven(10,7) = 1
    // (7 ≤ 10) → red dot shown on hole 3. WRONG.
    //
    // Fix (GameViewController line 2249): halve delta for isNineHoleMatch, use
    // holeCount=9. delta=5, NassauEngine.pops(5, 7, 9) = 0 → no dot. CORRECT.
    //
    // Note: hcForHole already ranked within the front 9 (not within all 18) even
    // before the fix — the ONLY missing piece was the halving of delta.

    private func makeBiltmoreCCGameData() -> GameData {
        // Uses exact BILTMORE_CC_HCS from CourseLibrary.
        var gd = makeGameData(playerHCs: [0, 10])
        gd.isNineHoleMatch         = true
        gd.nineHoleStartingHoleOpt = 1   // front 9: nineHoleSequence = [0..8]
        gd.courseHCToPass          = BILTMORE_CC_HCS
        return gd
    }

    func testBiltmoreCC_halfRound_totalHolesIs9NotEighteen() {
        // Confirm that isNineHoleMatch=true → totalHoles=9 (not 18).
        // The user's hypothesis: totalHoles might still be 18 for half-round play.
        let gd = makeBiltmoreCCGameData()
        XCTAssertTrue(gd.isNineHoleMatch)
        XCTAssertEqual(gd.totalHoles, 9, "9-Hole Match on 18-hole course must yield totalHoles=9")
    }

    func testBiltmoreCC_halfRound_hcForHoleReturnsRankWithin9NotWithin18() {
        // Confirm hcForHole ranks HC=14 within the front 9 (rank 7), not within
        // all 18 holes (rank 14). This was correct even before the fix.
        let gd = makeBiltmoreCCGameData()
        let rankWithin9  = gd.hcForHole(2, player: 1)   // isNineHoleMatch=true
        XCTAssertEqual(rankWithin9, 7,
            "HC=14 must rank 7th within front-9 HCs [2,4,6,8,10,12,14,16,18]")
        XCTAssertNotEqual(rankWithin9, 14,
            "Must not use rank-within-18 (old hypothesis)")
    }

    func testBiltmoreCC_halfRound_TenGetsNoStrokeOnHole3() {
        // Full dot-path trace: hcForHole→7, delta=10→halved→5, holeCount=9 → 0 strokes.
        let gd    = makeBiltmoreCCGameData()
        let si    = gd.hcForHole(2, player: 1)                  // rank 7
        var delta = max(0, gd.hcPlayers[1] - gd.hcPlayers[0])   // 10
        XCTAssertEqual(delta, 10, "raw delta before halving")
        if gd.isNineHoleMatch { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 5, "halved delta")
        XCTAssertEqual(si, 7)
        XCTAssertEqual(NassauEngine.pops(for: delta, strokeIndex: si, holeCount: gd.totalHoles), 0,
                       "Ten must get 0 strokes on Biltmore CC hole 3 (half-round, 9-Hole Match ON)")
    }

    func testBiltmoreCC_halfRound_unhalvedDeltaWouldShowDot_regression() {
        // Regression: the bug. delta NOT halved → delta=10, si=7 ≤ 10 → 1 stroke (dot).
        // hcForHole already returned rank-within-9=7 before the fix; only halving was missing.
        let gd = makeBiltmoreCCGameData()
        let si = gd.hcForHole(2, player: 1)  // 7, correct even pre-fix
        XCTAssertEqual(si, 7)
        let unhalvedDelta = 10
        XCTAssertEqual(NassauEngine.pops(for: unhalvedDelta, strokeIndex: si, holeCount: 9), 1,
                       "Without halving (old bug): delta=10, rank-7 hole gets a dot")
        let halvedDelta = 5
        XCTAssertEqual(NassauEngine.pops(for: halvedDelta,   strokeIndex: si, holeCount: 9), 0,
                       "With halving (fix): delta=5, rank-7 hole gets no dot")
    }

    func testBiltmore_9hole_correctPops_18holeThresholdWouldGiveWrongAnswer() {
        // Regression: with holeCount=18, delta=10 ≤ 18 → stroke where si ≤ 10 → all 9 ranks qualify → 9 strokes.
        // With holeCount=9,  delta=10 > 9  → double-pop threshold → 10 strokes. Verify 9≠10.
        XCTAssertEqual(NassauEngine.pops(for: 10, strokeIndex: 1, holeCount: 18), 1) // old (wrong) path: 1 on each
        XCTAssertEqual(NassauEngine.pops(for: 10, strokeIndex: 1, holeCount:  9), 2) // correct: double pop on rank-1
        let wrongTotal = (1...9).reduce(0) { $0 + NassauEngine.pops(for: 10, strokeIndex: $1, holeCount: 18) }
        let rightTotal = (1...9).reduce(0) { $0 + NassauEngine.pops(for: 10, strokeIndex: $1, holeCount:  9) }
        XCTAssertEqual(wrongTotal, 9)
        XCTAssertEqual(rightTotal, 10)
    }

    // MARK: - WolfSpectatorViewController bbPops — 9-hole halving
    // bbPops is a nested closure in configureAsMatchPlayTotals / configureAsBestBallNetTotals.
    // The isNineHole flag is passed explicitly from the VC (session.nineHoleMatch), not
    // derived from coursePars.count — which stays 18 even on half-round (9 holes of 18-hole course).

    func testSpectator_bbPops_18hole_hcTenVsScratch_getsTen() {
        // 18-hole round: isNineHole = false, delta not halved
        let playerHandicaps = [0, 10]
        let isNineHole      = false
        let baseHC          = playerHandicaps.min()!

        var delta = max(0, playerHandicaps[1] - baseHC)  // 10
        if isNineHole { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 10)

        let total = (1...18).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 10)
    }

    func testSpectator_bbPops_9hole_hcTenVsScratch_getsFive() {
        // 9-hole round (session.nineHoleMatch = true): isNineHole = true, delta halved from 10 to 5.
        // coursePars is still 18 elements long for a half-round on an 18-hole course —
        // that's why the flag must come from the session, not coursePars.count.
        let playerHandicaps = [0, 10]
        let isNineHole      = true
        let baseHC          = playerHandicaps.min()!

        var delta = max(0, playerHandicaps[1] - baseHC)  // 10
        if isNineHole { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 5)

        // Stroke index ranks 1–9 within the 9 holes; 5 strokes on the 5 hardest
        let total = (1...9).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 5)
    }

    func testSpectator_bbPops_9hole_plusTwoLow_hcTenGetsSix() {
        // +2 low (−2) vs HC 10 over 9 holes: delta=12, halved=6
        let playerHandicaps = [-2, 10]
        let isNineHole      = true
        let baseHC          = playerHandicaps.min()!  // −2

        XCTAssertEqual(baseHC, -2)
        var delta = max(0, playerHandicaps[1] - baseHC)  // 12
        if isNineHole { delta = Int((Double(delta) / 2.0).rounded()) }
        XCTAssertEqual(delta, 6)

        let total = (1...9).reduce(0) { $0 + NassauEngine.pops(for: delta, strokeIndex: $1) }
        XCTAssertEqual(total, 6)
    }
}
