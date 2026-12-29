import XCTest
@testable import WolfmoreGolf

final class PickAProScoringEngineTests: XCTestCase {

    // MARK: - memberHolePoints

    func testMemberNetPar_withStroke() {
        // HC 10, hole rank 10 → receives 1 stroke.
        // Gross bogey (par+1) → net par → 1 point.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 5, par: 4, memberHC: 10, holeHCRank: 10),
            1
        )
    }

    func testMemberNetBirdie_withStroke() {
        // HC 10, hole rank 5 → receives 1 stroke.
        // Gross par (4) → net birdie (3) → 2 points.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 4, par: 4, memberHC: 10, holeHCRank: 5),
            2
        )
    }

    func testMemberPlusHandicap_strokeGivenBack_easiestHole() {
        // +2 handicap (stored as -2). rawStrokes returns -1 on holes ranked 17–18.
        // Gross par (4) → net par+1 (bogey in net) → 0 points.
        // This confirms the plus-handicap stroke-back on the easiest holes.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 4, par: 4, memberHC: -2, holeHCRank: 17),
            0
        )
    }

    func testMemberPlusHandicap_noStrokeBack_harderHole() {
        // Same +2 player, but on a harder hole (rank 1) — no stroke given back.
        // Gross par (4) → net par → 1 point.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 4, par: 4, memberHC: -2, holeHCRank: 1),
            1
        )
    }

    func testMemberPickup_isZero() {
        // nil gross = pickup → always 0, regardless of handicap.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: nil, par: 4, memberHC: 18, holeHCRank: 1),
            0
        )
    }

    func testMemberEagle_threePoints() {
        // No strokes received. Gross eagle (par−2) → 3 points.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 2, par: 4, memberHC: 0, holeHCRank: 1),
            3
        )
    }

    func testMemberAlbatross_fourPoints() {
        // No strokes received. Gross albatross (par−3) → 4 points (capped max).
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 1, par: 4, memberHC: 0, holeHCRank: 1),
            4
        )
    }

    func testMemberDoubleEagle_cappedAtFour() {
        // Hole-in-one on a par 5 = par−4 → still capped at 4.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 1, par: 5, memberHC: 0, holeHCRank: 1),
            4
        )
    }

    // MARK: - proHolePoints

    func testProBirdie_twoPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 3, par: 4), 2)
    }

    func testProAlbatross_fourPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 2, par: 5), 4)
    }

    func testProBogey_zeroPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 5, par: 4), 0)
    }

    func testProWithdrawal_nilGross_scoresParPoints() {
        // Pro withdrew; unplayed hole → gross nil → scores par points (1).
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: nil, par: 4), 1)
    }

    func testProWithdrawal_variesByPar() {
        // Par-3 hole: unplayed → 1 point; par-5: unplayed → 1 point.
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: nil, par: 3), 1)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: nil, par: 5), 1)
    }

    // MARK: - teamHolePoints

    func testTeamHolePoints_sumsMemberAndPro() {
        let member = Array(repeating: 1, count: 18)
        let pro    = Array(repeating: 2, count: 18)
        let team   = PickAProScoringEngine.teamHolePoints(memberPoints: member, proPoints: pro)
        XCTAssertEqual(team, Array(repeating: 3, count: 18))
    }

    // MARK: - eventTotal

    func testEventTotal_satOnly_ignoresSun() {
        let sat = Array(repeating: 2, count: 18) // 36 pts
        let sun = Array(repeating: 3, count: 18) // 54 pts
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sat),
            36
        )
    }

    func testEventTotal_sunOnly_ignoresSat() {
        let sat = Array(repeating: 2, count: 18)
        let sun = Array(repeating: 3, count: 18)
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sun),
            54
        )
    }

    func testEventTotal_both_sumsBothRounds() {
        let sat = Array(repeating: 2, count: 18) // 36
        let sun = Array(repeating: 3, count: 18) // 54
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .both),
            90
        )
    }

    // MARK: - tieBreakResult

    // Helper: 18-element array with a single hole override.
    private func pts18(base: Int = 1, overrides: [Int: Int] = [:]) -> [Int] {
        (0..<18).map { overrides[$0] ?? base }
    }

    func testTieBreak_back9Decides() {
        // a wins back 9 (scores 2 on hole 10, index 9); b scores 1 there.
        let a = pts18(overrides: [9: 2])
        let b = pts18()
        XCTAssertGreaterThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_last6Decides() {
        // a and b identical on back 9 total; a scores 2 on hole 13 (index 12).
        // Front 9 and holes 10-12 are equal, so back-9 total is also equal.
        // Last-6 (holes 13-18, indices 12-17) differs → a wins.
        var a = pts18()
        a[12] = 2
        // b has base=1 everywhere. Back-9 sum: a=1+1+2+1+1+1+1+1+1=10, b=9 → not equal.
        // Need to balance: also give b a +1 on a back-9 hole outside last 6 (index 9).
        var bArr = pts18()
        bArr[9] = 2
        // Now back 9 total: a = 2+1+1+1+1+1+1+1+1 = 10 (wait, index 9 = hole 10)
        // Let me recalculate:
        // a: index 9=1, 10=1, 11=1, 12=2, 13=1, 14=1, 15=1, 16=1, 17=1 → back9=10
        // b: index 9=2, 10=1, 11=1, 12=1, 13=1, 14=1, 15=1, 16=1, 17=1 → back9=10
        // Back-9 tied. Last 6 (indices 12-17): a=2+1+1+1+1+1=7, b=1+1+1+1+1+1=6 → a wins.
        XCTAssertGreaterThan(
            PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: bArr),
            0
        )
    }

    func testTieBreak_last3Decides() {
        // Tie on back 9 and last 6; a scores extra on hole 16 (index 15).
        var a = pts18()
        a[15] = 2
        var b = pts18()
        b[12] = 2  // b scores extra on hole 13 (index 12), outside last 3
        // Back 9: a = 1*8+2 = 10, b = 1*8+2 = 10 → tied
        // Last 6 (12-17): a = 1+1+1+2+1+1=7, b = 2+1+1+1+1+1=7 → tied
        // Last 3 (15-17): a = 2+1+1=4, b = 1+1+1=3 → a wins
        XCTAssertGreaterThan(
            PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b),
            0
        )
    }

    func testTieBreak_lastHoleDecides() {
        // Tie on back 9, last 6, last 3; a scores 2 on hole 18 (index 17).
        var a = pts18()
        a[17] = 2
        var b = pts18()
        b[15] = 2  // b's extra point is on hole 16 (index 15), which is in last 3
        // Back 9: both 10. Last 6: a=1+1+1+1+1+2=7, b=1+1+2+1+1+1=7 → tied
        // Last 3 (indices 15-17): a=1+1+2=4, b=2+1+1=4 → tied
        // Last hole (index 17): a=2, b=1 → a wins
        XCTAssertGreaterThan(
            PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b),
            0
        )
    }

    func testTieBreak_fullTie_returnsZero() {
        let a = pts18(base: 2)
        let b = pts18(base: 2)
        XCTAssertEqual(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_bWins() {
        // b scores 2 on hole 18, a scores 1.
        var a = pts18()
        var b = pts18()
        b[17] = 2
        b[9] = 0
        a[9] = 0
        // back 9: a = 0+1+1+1+1+1+1+1+1=8... let me simplify:
        // Just give b a higher score on hole 18 and balance.
        // Simplest: fully symmetric except hole 18.
        let aSimple = pts18()
        var bSimple = pts18()
        bSimple[17] = 3
        // back9: a=9, b=11 → b wins (back 9 already decides)
        XCTAssertLessThan(
            PickAProScoringEngine.tieBreakResult(aHolePoints: aSimple, bHolePoints: bSimple),
            0
        )
    }

    // MARK: - Custom points scale

    func testCustomScale_appliedToMemberHole() {
        // Double-value scale: birdie = 4, par = 2, bogey = 1, eagle = 6, albatross = 8.
        let custom = PickAProPointsScale(bogeyOrWorse: 1, par: 2, birdie: 4, eagle: 6, albatross: 8)
        // HC 0, rank 1 (no strokes). Gross par → net par → 2 points (custom par value).
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 4, par: 4, memberHC: 0, holeHCRank: 1, scale: custom),
            2
        )
        // Gross birdie → 4 points.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(gross: 3, par: 4, memberHC: 0, holeHCRank: 1, scale: custom),
            4
        )
    }

    func testCustomScale_appliedToProHole() {
        let custom = PickAProPointsScale(bogeyOrWorse: 0, par: 2, birdie: 5, eagle: 8, albatross: 12)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 4, par: 4, scale: custom), 2) // par
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 3, par: 4, scale: custom), 5) // birdie
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 2, par: 4, scale: custom), 8) // eagle
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(gross: 1, par: 4, scale: custom), 12) // albatross
    }
}
