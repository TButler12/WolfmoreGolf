import XCTest
@testable import WolfmoreGolf

final class PickAProScoringEngineTests: XCTestCase {

    // MARK: - Default points scale

    func testDefaultScale_standardValues() {
        let s = PickAProPointsScale.standard
        XCTAssertEqual(s.bogeyOrWorse, 0)
        XCTAssertEqual(s.par,          1)
        XCTAssertEqual(s.birdie,       2)
        XCTAssertEqual(s.eagle,        3)
        XCTAssertEqual(s.albatross,    4)
    }

    // MARK: - memberHolePoints

    func testMember_pending_isNil() {
        // Card not submitted — must return nil, not 0.
        XCTAssertNil(
            PickAProScoringEngine.memberHolePoints(.pending, par: 4, memberHC: 18, holeHCRank: 1)
        )
    }

    func testMember_pickup_isZeroNotNil() {
        // Explicit pickup → 0 points, but not nil (card is in; hole just counts as 0).
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.pickup, par: 4, memberHC: 18, holeHCRank: 1),
            0 as Int?
        )
    }

    func testMember_netPar_withStroke() {
        // HC 10, hole rank 10 → receives 1 stroke.
        // Gross bogey (par+1) → net par → 1 point.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(5), par: 4, memberHC: 10, holeHCRank: 10),
            1 as Int?
        )
    }

    func testMember_netBirdie_withStroke() {
        // HC 10, hole rank 5 → receives 1 stroke.
        // Gross par (4) → net birdie (3) → 2 points.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(4), par: 4, memberHC: 10, holeHCRank: 5),
            2 as Int?
        )
    }

    func testMember_plusHandicap_strokeGivenBack_easiestHole() {
        // +2 handicap (stored as -2). rawStrokes returns -1 on holes ranked 17–18.
        // Gross par (4) → net par+1 → bogey net → 0 points.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(4), par: 4, memberHC: -2, holeHCRank: 17),
            0 as Int?
        )
    }

    func testMember_plusHandicap_noStrokeBack_harderHole() {
        // Same +2 player on a harder hole (rank 1) — no stroke given back.
        // Gross par (4) → net par → 1 point.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(4), par: 4, memberHC: -2, holeHCRank: 1),
            1 as Int?
        )
    }

    func testMember_eagle_threePoints() {
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(2), par: 4, memberHC: 0, holeHCRank: 1),
            3 as Int?
        )
    }

    func testMember_albatross_fourPoints() {
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(1), par: 4, memberHC: 0, holeHCRank: 1),
            4 as Int?
        )
    }

    func testMember_doubleEagle_cappedAtFour() {
        // Hole-in-one on a par 5 = par−4 → still capped at 4.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(1), par: 5, memberHC: 0, holeHCRank: 1),
            4 as Int?
        )
    }

    // MARK: - proScore convenience builder

    func testProScore_pending_whenNoGrossAndNotWithdrawn() {
        XCTAssertEqual(PickAProScoringEngine.proScore(gross: nil, holeNumber: 5, withdrawnAfterHole: nil), .pending)
    }

    func testProScore_withdrawn_forHolesPastWithdrawPoint() {
        // Pro withdrew after hole 9: holes 10–18 are .withdrawn.
        XCTAssertEqual(PickAProScoringEngine.proScore(gross: nil, holeNumber: 10, withdrawnAfterHole: 9), .withdrawn)
        XCTAssertEqual(PickAProScoringEngine.proScore(gross: nil, holeNumber: 18, withdrawnAfterHole: 9), .withdrawn)
    }

    func testProScore_notWithdrawn_forHolesAtOrBeforeWithdrawPoint() {
        // Hole 9 itself was played — not withdrawn.
        XCTAssertEqual(PickAProScoringEngine.proScore(gross: 4, holeNumber: 9, withdrawnAfterHole: 9), .gross(4))
    }

    func testProScore_gross_whenEntered() {
        XCTAssertEqual(PickAProScoringEngine.proScore(gross: 3, holeNumber: 5, withdrawnAfterHole: nil), .gross(3))
    }

    // MARK: - proHolePoints

    func testPro_pending_isNil() {
        // Not yet entered by organizer — must return nil, not par points.
        XCTAssertNil(PickAProScoringEngine.proHolePoints(.pending, par: 4))
    }

    func testPro_withdrawn_scoresParPoints() {
        // Pro withdrew before this hole → par points (1 point for a par-4 with standard scale).
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.withdrawn, par: 4), 1 as Int?)
    }

    func testPro_withdrawn_variesByPar() {
        // Par-3 and par-5 holes both return scale.par (1) — it's always "par" regardless of number.
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.withdrawn, par: 3), 1 as Int?)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.withdrawn, par: 5), 1 as Int?)
    }

    func testPro_birdie_twoPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(3), par: 4), 2 as Int?)
    }

    func testPro_albatross_fourPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(2), par: 5), 4 as Int?)
    }

    func testPro_bogey_zeroPoints() {
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(5), par: 4), 0 as Int?)
    }

    // MARK: - teamHolePoints

    func testTeam_sumsMemberAndPro() {
        let member: [Int?] = Array(repeating: 1, count: 18)
        let pro:    [Int?] = Array(repeating: 2, count: 18)
        let team = PickAProScoringEngine.teamHolePoints(memberPoints: member, proPoints: pro)
        XCTAssertEqual(team, Array(repeating: 3 as Int?, count: 18))
    }

    func testTeam_nilWhenMemberPending() {
        var member: [Int?] = Array(repeating: 1, count: 18)
        member[4] = nil  // hole 5 pending
        let pro: [Int?] = Array(repeating: 2, count: 18)
        let team = PickAProScoringEngine.teamHolePoints(memberPoints: member, proPoints: pro)
        XCTAssertNil(team[4])
        XCTAssertEqual(team[0], 3 as Int?)
    }

    func testTeam_nilWhenProPending() {
        let member: [Int?] = Array(repeating: 1, count: 18)
        var pro: [Int?] = Array(repeating: 2, count: 18)
        pro[9] = nil  // hole 10 pending
        let team = PickAProScoringEngine.teamHolePoints(memberPoints: member, proPoints: pro)
        XCTAssertNil(team[9])
        XCTAssertEqual(team[1], 3 as Int?)
    }

    // MARK: - roundTotal

    func testRoundTotal_allEntered_returnsSum() {
        let pts: [Int?] = Array(repeating: 2, count: 18)   // 36
        XCTAssertEqual(PickAProScoringEngine.roundTotal(pts), 36)
    }

    func testRoundTotal_anyPending_returnsNil() {
        // One pending hole makes the whole card incomplete.
        var pts: [Int?] = Array(repeating: 2, count: 18)
        pts[11] = nil
        XCTAssertNil(PickAProScoringEngine.roundTotal(pts))
    }

    func testRoundTotal_withPickup_countsAsZero() {
        // Pickup = 0 points, but card is complete — round total is valid.
        var pts: [Int?] = Array(repeating: 2, count: 18)   // 36 − 2 = 34 when one hole = 0
        pts[0] = 0
        XCTAssertEqual(PickAProScoringEngine.roundTotal(pts), 34)
    }

    func testRoundTotal_proWD_allHolesAccountedFor() {
        // Pro withdrew after hole 9. Holes 10-18 are .withdrawn → par points (1 each).
        // Holes 1-9 have entered scores (2 pts each). All 18 holes non-nil → valid round.
        let played:    [Int?] = Array(repeating: 2, count: 9)  // 9 × 2 = 18
        let withdrawn: [Int?] = Array(repeating: 1, count: 9)  // 9 × 1 = 9
        let pts = played + withdrawn
        XCTAssertEqual(PickAProScoringEngine.roundTotal(pts), 27)
    }

    // MARK: - completedHolePoints

    func testCompletedHolePoints_allEntered_returnsIntArray() {
        let pts: [Int?] = [1, 2, 1, 0, 2, 1, 1, 2, 1,  2, 1, 1, 2, 1, 1, 2, 1, 2]
        let result = PickAProScoringEngine.completedHolePoints(pts)
        XCTAssertEqual(result, [1, 2, 1, 0, 2, 1, 1, 2, 1,  2, 1, 1, 2, 1, 1, 2, 1, 2])
    }

    func testCompletedHolePoints_anyPending_returnsNil() {
        var pts: [Int?] = Array(repeating: 1, count: 18)
        pts[7] = nil
        XCTAssertNil(PickAProScoringEngine.completedHolePoints(pts))
    }

    // MARK: - eventTotal

    func testEventTotal_satOnly_ignoresSun() {
        let sat: [Int?] = Array(repeating: 2, count: 18)  // 36
        let sun: [Int?] = Array(repeating: 3, count: 18)  // 54
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sat),
            36
        )
    }

    func testEventTotal_sunOnly_ignoresSat() {
        let sat: [Int?] = Array(repeating: 2, count: 18)
        let sun: [Int?] = Array(repeating: 3, count: 18)
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sun),
            54
        )
    }

    func testEventTotal_both_sumsBothRounds() {
        let sat: [Int?] = Array(repeating: 2, count: 18)  // 36
        let sun: [Int?] = Array(repeating: 3, count: 18)  // 54
        XCTAssertEqual(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .both),
            90
        )
    }

    func testEventTotal_satOnly_nilIfSatIncomplete() {
        var sat: [Int?] = Array(repeating: 2, count: 18)
        sat[3] = nil  // one pending hole
        let sun: [Int?] = Array(repeating: 3, count: 18)
        XCTAssertNil(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sat)
        )
    }

    func testEventTotal_both_nilIfEitherRoundIncomplete() {
        let sat: [Int?] = Array(repeating: 2, count: 18)
        var sun: [Int?] = Array(repeating: 3, count: 18)
        sun[17] = nil  // Sunday last hole pending
        XCTAssertNil(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .both)
        )
    }

    func testEventTotal_sunOnly_nilIfSunIncomplete() {
        let sat: [Int?] = Array(repeating: 2, count: 18)
        var sun: [Int?] = Array(repeating: 3, count: 18)
        sun[0] = nil
        XCTAssertNil(
            PickAProScoringEngine.eventTotal(satHolePoints: sat, sunHolePoints: sun, countingRounds: .sun)
        )
    }

    // MARK: - tieBreakRound

    func testTieBreakRound_satCounting_returnsSat() {
        let sat: [Int?] = Array(repeating: 1, count: 18)
        let sun: [Int?] = Array(repeating: 2, count: 18)
        let result = PickAProScoringEngine.tieBreakRound(
            satHolePoints: sat, sunHolePoints: sun, countingRounds: .sat
        )
        XCTAssertEqual(result.compactMap { $0 }, Array(repeating: 1, count: 18))
    }

    func testTieBreakRound_sunCounting_returnsSun() {
        let sat: [Int?] = Array(repeating: 1, count: 18)
        let sun: [Int?] = Array(repeating: 2, count: 18)
        let result = PickAProScoringEngine.tieBreakRound(
            satHolePoints: sat, sunHolePoints: sun, countingRounds: .sun
        )
        XCTAssertEqual(result.compactMap { $0 }, Array(repeating: 2, count: 18))
    }

    func testTieBreakRound_bothCounting_returnsSun() {
        // For 'both', Sunday is the final round used for tie-break.
        let sat: [Int?] = Array(repeating: 1, count: 18)
        let sun: [Int?] = Array(repeating: 2, count: 18)
        let result = PickAProScoringEngine.tieBreakRound(
            satHolePoints: sat, sunHolePoints: sun, countingRounds: .both
        )
        XCTAssertEqual(result.compactMap { $0 }, Array(repeating: 2, count: 18))
    }

    // MARK: - tieBreakResult

    private func pts18(base: Int = 1, overrides: [Int: Int] = [:]) -> [Int] {
        (0..<18).map { overrides[$0] ?? base }
    }

    func testTieBreak_back9Decides() {
        let a = pts18(overrides: [9: 2])  // a scores 2 on hole 10
        let b = pts18()
        XCTAssertGreaterThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_last6Decides() {
        // Back-9 totals tied (a+1 on index 12, b+1 on index 9 to balance).
        // Last-6 (indices 12-17): a=7, b=6 → a wins.
        var a = pts18(); a[12] = 2
        var b = pts18(); b[9]  = 2
        XCTAssertGreaterThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_last3Decides() {
        // Back-9 and last-6 tied; a scores extra on hole 16 (index 15), b on hole 13 (index 12).
        // Last-3 (indices 15-17): a=4, b=3 → a wins.
        var a = pts18(); a[15] = 2
        var b = pts18(); b[12] = 2
        XCTAssertGreaterThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_lastHoleDecides() {
        // Back-9, last-6, last-3 all tied; a scores 2 on hole 18 (index 17), b on hole 16 (index 15).
        // Last-hole (index 17): a=2, b=1 → a wins.
        var a = pts18(); a[17] = 2
        var b = pts18(); b[15] = 2
        XCTAssertGreaterThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_fullTie_returnsZero() {
        let a = pts18(base: 2)
        let b = pts18(base: 2)
        XCTAssertEqual(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    func testTieBreak_bWins() {
        let a = pts18()
        var b = pts18(); b[17] = 3  // b scores 3 on hole 18 → b wins back-9
        XCTAssertLessThan(PickAProScoringEngine.tieBreakResult(aHolePoints: a, bHolePoints: b), 0)
    }

    // MARK: - Custom points scale

    func testCustomScale_appliedToMemberHole() {
        let custom = PickAProPointsScale(bogeyOrWorse: 1, par: 2, birdie: 4, eagle: 6, albatross: 8)
        // HC 0, rank 1 (no strokes). Gross par → net par → custom par = 2.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(4), par: 4, memberHC: 0, holeHCRank: 1, scale: custom),
            2 as Int?
        )
        // Gross birdie → custom birdie = 4.
        XCTAssertEqual(
            PickAProScoringEngine.memberHolePoints(.gross(3), par: 4, memberHC: 0, holeHCRank: 1, scale: custom),
            4 as Int?
        )
    }

    func testCustomScale_appliedToProHole() {
        let custom = PickAProPointsScale(bogeyOrWorse: 0, par: 2, birdie: 5, eagle: 8, albatross: 12)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(4), par: 4, scale: custom), 2  as Int?)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(3), par: 4, scale: custom), 5  as Int?)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(2), par: 4, scale: custom), 8  as Int?)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.gross(1), par: 4, scale: custom), 12 as Int?)
    }

    func testCustomScale_withdrawnProUsesScale() {
        // Withdrawn hole scores "par" in the given scale, not standard par=1.
        let custom = PickAProPointsScale(bogeyOrWorse: 0, par: 3, birdie: 6, eagle: 9, albatross: 12)
        XCTAssertEqual(PickAProScoringEngine.proHolePoints(.withdrawn, par: 4, scale: custom), 3 as Int?)
    }
}
