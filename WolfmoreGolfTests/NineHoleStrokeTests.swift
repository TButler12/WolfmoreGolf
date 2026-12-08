import XCTest
@testable import WolfmoreGolf

// Verifies that hcForHole returns the 1-based rank of a hole within its HC array
// rather than the raw value, so NassauEngine.pops correctly allocates strokes on
// 9-hole courses that publish odd or even HC numbers from an 18-hole layout.
final class NineHoleStrokeTests: XCTestCase {

    func testHcForHole_NineHoleOddHC_ReturnsRank() {
        var g = GameData()
        // HC values [1,3,5,7,9,11,13,15,17] — front-nine odd set.
        // Rank: HC1→1, HC3→2, … HC11→6, … HC17→9.
        g.courseHCToPass = [1, 3, 5, 7, 9, 11, 13, 15, 17]

        XCTAssertEqual(g.hcForHole(0, player: 0), 1, "HC 1 → rank 1")
        XCTAssertEqual(g.hcForHole(1, player: 0), 2, "HC 3 → rank 2")
        XCTAssertEqual(g.hcForHole(4, player: 0), 5, "HC 9 → rank 5")
        XCTAssertEqual(g.hcForHole(5, player: 0), 6, "HC 11 → rank 6 (pre-fix: returned 11)")
        XCTAssertEqual(g.hcForHole(8, player: 0), 9, "HC 17 → rank 9")
    }

    func testHcForHole_NineHoleEvenHC_ReturnsRank() {
        var g = GameData()
        g.courseHCToPass = [2, 4, 6, 8, 10, 12, 14, 16, 18]

        XCTAssertEqual(g.hcForHole(0, player: 0), 1, "HC 2 → rank 1")
        XCTAssertEqual(g.hcForHole(4, player: 0), 5, "HC 10 → rank 5 (pre-fix: returned 10)")
        XCTAssertEqual(g.hcForHole(5, player: 0), 6, "HC 12 → rank 6")
        XCTAssertEqual(g.hcForHole(8, player: 0), 9, "HC 18 → rank 9")
    }

    func testHcForHole_StandardEighteenHole_ReturnsRawValue() {
        var g = GameData()
        g.courseHCToPass = Array(1...18)

        for hole in 0..<18 {
            XCTAssertEqual(g.hcForHole(hole, player: 0), hole + 1,
                           "standard HC set: hole \(hole) must still map rank == raw value")
        }
    }

    // End-to-end: 5 strokes on a 9-hole odd-HC course must land on 5 holes.
    func testNassauPops_NineHoleOddHC_FiveStrokes_FiveHoles() {
        var g = GameData()
        g.courseHCToPass = [1, 3, 5, 7, 9, 11, 13, 15, 17]

        var holesWithStroke = 0
        for hole in 0..<9 {
            let si   = g.hcForHole(hole, player: 0)
            let pops = NassauEngine.pops(for: 5, strokeIndex: si)
            holesWithStroke += pops
        }
        XCTAssertEqual(holesWithStroke, 5,
                       "5 strokes on a 9-hole odd-HC course must go to exactly 5 holes, not 3")
    }
}
