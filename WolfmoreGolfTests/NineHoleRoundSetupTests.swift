import XCTest
@testable import WolfmoreGolf

// Tests for 9-hole course detection, HC expansion, and correct stroke allocation
// when a 9-hole course is played in Play 9 or Play 18 (twice around) mode.
final class NineHoleRoundSetupTests: XCTestCase {

    // MARK: - CourseProfile.isNineHole detection

    func testNineElementParsIsNineHole() {
        let c = CourseProfile(name: "Test", pars: [4,5,3,4,4,7,4,3,4], hcs: [7,2,8,6,4,1,5,9,3])
        XCTAssertTrue(c.isNineHole)
    }

    func testEighteenElementParsIsNotNineHole() {
        let pars: [Int] = Array(repeating: 4, count: 18)
        let hcs: [Int]  = Array(1...18)
        let c = CourseProfile(name: "Test", pars: pars, hcs: hcs)
        XCTAssertFalse(c.isNineHole)
    }

    func testHeuristicNineHoleDetection() {
        // 18-entry array where hcs[9...17] are all 1 (GameManager fill value) and
        // hcs[0...8] is 9 unique values in 1–18 — cannot be a valid 18-hole course.
        let pars: [Int] = Array(repeating: 4, count: 18)
        let hcs:  [Int] = [7,2,8,6,4,1,5,9,3] + Array(repeating: 1, count: 9)
        let c = CourseProfile(name: "Test", pars: pars, hcs: hcs)
        XCTAssertTrue(c.isNineHole)
    }

    func testEditorStoredFormatIsNineHole() {
        // The built-in course editor defaults blank holes (10–18) to par=4 / HC=1.
        // A course created with only 9 real holes will have exactly this layout.
        // isNineHole must detect it via the heuristic.
        let pars: [Int] = [4,5,3,4,4,5,4,3,4] + Array(repeating: 4, count: 9)
        let hcs:  [Int] = [7,2,8,6,4,1,5,9,3] + Array(repeating: 1, count: 9)
        let c = CourseProfile(name: "Editor 9h", pars: pars, hcs: hcs)
        XCTAssertTrue(c.isNineHole, "editor-padded 18-entry array must be detected as 9-hole")
    }

    func testValidEighteenHoleIsNotHeuristic() {
        // A valid 18-hole course: back nine contains non-1 values, heuristic must not fire.
        let pars: [Int] = Array(repeating: 4, count: 18)
        let hcs:  [Int] = [1,3,15,5,11,7,17,9,13,  2,4,16,6,12,8,18,10,14]
        let c = CourseProfile(name: "Test", pars: pars, hcs: hcs)
        XCTAssertFalse(c.isNineHole)
    }

    // MARK: - expandToEighteen

    func testExpandToEighteenGivesUniqueOneToEighteen() {
        let pars: [Int] = [4,5,3,4,4,7,4,3,4]  // Biltmore Cross Country pars
        let hcs:  [Int] = [7,2,8,6,4,1,5,9,3]
        let (p18, h18) = CourseProfile.expandToEighteen(pars: pars, hcs: hcs)
        XCTAssertEqual(p18.count, 18)
        XCTAssertEqual(h18.count, 18)
        XCTAssertEqual(Set(h18), Set(1...18), "expanded HCs must be exactly 1–18 with no duplicates")
    }

    func testExpandToEighteenParsDoubled() {
        let pars: [Int] = [4,5,3,4,4,7,4,3,4]
        let hcs:  [Int] = [7,2,8,6,4,1,5,9,3]
        let (p18, _) = CourseProfile.expandToEighteen(pars: pars, hcs: hcs)
        XCTAssertEqual(Array(p18[0..<9]),  pars, "first nine pars must equal original")
        XCTAssertEqual(Array(p18[9..<18]), pars, "second nine pars must copy first nine")
    }

    func testExpandToEighteenOddEvenFormula() {
        // HC=1 is rank 1 → first nine HC = 1, second nine HC = 2
        let pars: [Int] = [4,5,3,4,4,7,4,3,4]
        let hcs:  [Int] = [7,2,8,6,4,1,5,9,3]  // HC=1 is at index 5
        let (_, h18) = CourseProfile.expandToEighteen(pars: pars, hcs: hcs)
        XCTAssertEqual(h18[5],  1, "rank-1 hole gets HC 1 on first nine")
        XCTAssertEqual(h18[14], 2, "rank-1 hole gets HC 2 on second nine (index 9+5=14)")
        // First nine must be all odd
        let firstNine = Array(h18[0..<9])
        XCTAssertTrue(firstNine.allSatisfy { $0 % 2 == 1 }, "first nine HCs must all be odd")
        // Second nine must be all even
        let secondNine = Array(h18[9..<18])
        XCTAssertTrue(secondNine.allSatisfy { $0 % 2 == 0 }, "second nine HCs must all be even")
    }

    // MARK: - hcForHole in Play 9 mode

    func testHcForHole_Play9_RankWithinNineNotEighteen() {
        // Simulate Play 9 on Biltmore Cross Country.
        // After GameManager pads, courseHCToPass = [7,2,8,6,4,1,5,9,3, 1,1,1,1,1,1,1,1,1].
        // Without the hcContextArray fix, HC=7 (index 0) would rank ~15 among 18 elements
        // (nine 1-fill values crowd the low end). With the fix, rank is within the 9 played
        // holes only → rank 7.
        var g = GameData()
        // Directly set the padded 18-element array to match what normalizeShapes produces.
        g.courseHCToPass = [7,2,8,6,4,1,5,9,3, 1,1,1,1,1,1,1,1,1]
        g.isNineHoleMatch = true
        g.nineHoleStartingHole = 1   // nineHoleSequence = [0,1,2,3,4,5,6,7,8]

        XCTAssertEqual(g.hcForHole(0, player: 0), 7, "HC 7 → rank 7 in the 9-hole set")
        XCTAssertEqual(g.hcForHole(5, player: 0), 1, "HC 1 → rank 1 (hardest)")
        XCTAssertEqual(g.hcForHole(7, player: 0), 9, "HC 9 → rank 9 (easiest)")
    }

    // End-to-end: a player with 5 strokes on a 9-hole course in Play 9 mode
    // must receive exactly 5 strokes (one per rank 1–5), not 9.
    func testNassauPops_Play9_FiveStrokes_FiveHoles() {
        var g = GameData()
        g.courseHCToPass    = [7,2,8,6,4,1,5,9,3, 1,1,1,1,1,1,1,1,1]
        g.isNineHoleMatch   = true
        g.nineHoleStartingHole = 1

        var total = 0
        for hole in 0..<9 {
            let si   = g.hcForHole(hole, player: 0)
            let pops = NassauEngine.pops(for: 5, strokeIndex: si)
            total += pops
        }
        XCTAssertEqual(total, 5, "5 strokes on a 9-hole Play 9 round must go to exactly 5 holes")
    }
}
