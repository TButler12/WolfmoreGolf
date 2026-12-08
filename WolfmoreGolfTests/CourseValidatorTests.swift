import XCTest
@testable import WolfmoreGolf

final class CourseValidatorTests: XCTestCase {

    // MARK: - Helpers

    private static let validPars18: [Int] = [4,4,3,5,4,4,3,5,4, 4,4,3,5,4,4,3,5,4]
    private static let validHcs18: [Int]  = [1,3,15,5,11,7,17,9,13, 2,4,16,6,12,8,18,10,14]

    // MARK: - Happy path

    func testValidCoursePassesValidation() {
        XCTAssertNil(CourseValidator.validate(pars: Self.validPars18, handicaps: Self.validHcs18))
    }

    func testPar3And6AreAccepted() {
        var pars = Self.validPars18
        pars[0] = 3
        pars[1] = 6
        XCTAssertNil(CourseValidator.validate(pars: pars, handicaps: Self.validHcs18))
    }

    func testPar7IsAccepted() {
        var pars = Self.validPars18
        pars[0] = 7
        XCTAssertNil(CourseValidator.validate(pars: pars, handicaps: Self.validHcs18),
                     "par 7 is a valid (if unusual) value and must not be rejected")
    }

    func testPar7TriggersHighParWarning() {
        var pars = Self.validPars18
        pars[5] = 7
        let ws = CourseValidator.warnings(pars: pars, handicaps: Self.validHcs18)
        XCTAssertTrue(ws.contains(.highPar),
                      "par 7 must produce a highPar warning so accidental typos get a second look")
    }

    func testPar6TriggersHighParWarning() {
        var pars = Self.validPars18
        pars[0] = 6
        let ws = CourseValidator.warnings(pars: pars, handicaps: Self.validHcs18)
        XCTAssertTrue(ws.contains(.highPar), "par 6 must also produce a highPar warning")
    }

    func testNoParsOver5ProducesNoHighParWarning() {
        let ws = CourseValidator.warnings(pars: Self.validPars18, handicaps: Self.validHcs18)
        XCTAssertFalse(ws.contains(.highPar))
    }

    // MARK: - Par validation

    func testPar2IsRejected() {
        var pars = Self.validPars18
        pars[4] = 2
        let err = CourseValidator.validate(pars: pars, handicaps: Self.validHcs18)
        XCTAssertEqual(err, .invalidPar(hole: 5, par: 2))
    }

    func testPar8IsRejected() {
        var pars = Self.validPars18
        pars[0] = 8
        let err = CourseValidator.validate(pars: pars, handicaps: Self.validHcs18)
        XCTAssertEqual(err, .invalidPar(hole: 1, par: 8),
                       "par 8 must be rejected — valid range is 3–7")
    }

    // MARK: - Handicap validation

    func testDuplicateHandicapIsRejected() {
        var hcs = Self.validHcs18
        hcs[1] = hcs[0]  // duplicate
        let err = CourseValidator.validate(pars: Self.validPars18, handicaps: hcs)
        XCTAssertEqual(err, .duplicateHandicap(value: hcs[0]))
    }

    func testHandicapZeroIsRejected() {
        var hcs = Self.validHcs18
        hcs[0] = 0
        let err = CourseValidator.validate(pars: Self.validPars18, handicaps: hcs)
        XCTAssertEqual(err, .handicapOutOfRange(hole: 1, value: 0, max: 18))
    }

    func testHandicap19On18HoleCourseIsRejected() {
        var hcs = Self.validHcs18
        hcs[0] = 19
        let err = CourseValidator.validate(pars: Self.validPars18, handicaps: hcs)
        XCTAssertEqual(err, .handicapOutOfRange(hole: 1, value: 19, max: 18))
    }

    // MARK: - Hole count

    func testWrongHoleCountIsRejected() {
        let pars = Array(Self.validPars18.prefix(9))
        let err = CourseValidator.validate(pars: pars, handicaps: Self.validHcs18)
        XCTAssertEqual(err, .wrongHoleCount(got: 18, expected: 9))
    }

    func testNineHoleCourseIsValid() {
        let pars = Array(Self.validPars18.prefix(9))
        let hcs: [Int] = [1,3,5,7,9,2,4,6,8]  // valid 1–9 unique handicaps
        XCTAssertNil(CourseValidator.validate(pars: pars, handicaps: hcs))
    }

    // MARK: - 9-hole odd/even HC sets (Bob-O-Link style)

    // Some 9-hole courses publish handicap numbers from their 18-hole layout:
    // the front nine uses odd numbers (1,3,5,7,9,11,13,15,17) and the back nine
    // uses even numbers (2,4,6,8,10,12,14,16,18).  Values up to 18 are accepted;
    // relative rank is what matters for stroke allocation and remote-match pairing.

    func testNineHoleCourseOddHandicaps() {
        // {1,3,5,7,9,11,13,15,17} — 9 unique values, all ≤18
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,3,5,7,9,11,13,15,17]
        XCTAssertNil(CourseValidator.validate(pars: pars, handicaps: hcs),
            "odd HC set for 9-hole course must be accepted")
    }

    func testNineHoleCourseEvenHandicaps() {
        // {2,4,6,8,10,12,14,16,18} — 9 unique values, all ≤18
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [2,4,6,8,10,12,14,16,18]
        XCTAssertNil(CourseValidator.validate(pars: pars, handicaps: hcs),
            "even HC set for 9-hole course must be accepted")
    }

    func testNineHoleCourseOddHandicapsTriggersWarning() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,3,5,7,9,11,13,15,17]
        let warnings = CourseValidator.warnings(pars: pars, handicaps: hcs)
        XCTAssertEqual(warnings, [.nonStandardNineHoleHandicaps],
            "odd HC set must produce a nonStandardNineHoleHandicaps warning")
    }

    func testNineHoleCourseEvenHandicapsTriggersWarning() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [2,4,6,8,10,12,14,16,18]
        let warnings = CourseValidator.warnings(pars: pars, handicaps: hcs)
        XCTAssertEqual(warnings, [.nonStandardNineHoleHandicaps],
            "even HC set must produce a nonStandardNineHoleHandicaps warning")
    }

    func testNineHoleCourseStandardHandicapsNoWarning() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,2,3,4,5,6,7,8,9]
        let warnings = CourseValidator.warnings(pars: pars, handicaps: hcs)
        XCTAssertTrue(warnings.isEmpty,
            "standard 1–9 HC set must produce no warnings")
    }

    func testNineHoleOddHandicapDuplicateStillRejected() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        var hcs:  [Int] = [1,3,5,7,9,11,13,15,17]
        hcs[1] = hcs[0]  // duplicate
        let err = CourseValidator.validate(pars: pars, handicaps: hcs)
        XCTAssertEqual(err, .duplicateHandicap(value: hcs[0]),
            "duplicate HCs must still be rejected even in odd/even sets")
    }

    func testNineHoleHandicap19Rejected() {
        // Values above 18 are never valid, even for 9-hole courses
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,3,5,7,9,11,13,15,19]
        let err = CourseValidator.validate(pars: pars, handicaps: hcs)
        XCTAssertEqual(err, .handicapOutOfRange(hole: 9, value: 19, max: 18),
            "HC value 19 must be rejected for 9-hole courses")
    }

    func testBuildArraysNineHoleOddHandicaps() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,3,5,7,9,11,13,15,17]
        let holes: [OpenGolfHoleData] = (1...9).map { i in
            makeFakeHole(number: i, par: pars[i-1], hc: hcs[i-1])
        }
        switch CourseValidator.buildArrays(from: holes) {
        case .success(let (builtPars, builtHcs)):
            XCTAssertEqual(builtPars, pars, "pars must be preserved as-is")
            XCTAssertEqual(builtHcs,  hcs,  "odd HC values must be preserved for display")
        case .failure(let err):
            XCTFail("Expected success, got \(err)")
        }
    }

    func testBuildArraysNineHoleEvenHandicaps() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [2,4,6,8,10,12,14,16,18]
        let holes: [OpenGolfHoleData] = (1...9).map { i in
            makeFakeHole(number: i, par: pars[i-1], hc: hcs[i-1])
        }
        switch CourseValidator.buildArrays(from: holes) {
        case .success(let (builtPars, builtHcs)):
            XCTAssertEqual(builtPars, pars, "pars must be preserved as-is")
            XCTAssertEqual(builtHcs,  hcs,  "even HC values must be preserved for display")
        case .failure(let err):
            XCTFail("Expected success, got \(err)")
        }
    }

    // MARK: - buildArrays

    func testBuildArraysSuccess() {
        let holes: [OpenGolfHoleData] = (1...18).map { i in
            makeFakeHole(number: i,
                         par: Self.validPars18[i-1],
                         hc:  Self.validHcs18[i-1])
        }
        switch CourseValidator.buildArrays(from: holes) {
        case .success(let (pars, hcs)):
            XCTAssertEqual(pars, Self.validPars18)
            XCTAssertEqual(hcs,  Self.validHcs18)
        case .failure(let err):
            XCTFail("Expected success, got \(err)")
        }
    }

    func testBuildArraysMissingHandicapFails() {
        var holes: [OpenGolfHoleData] = (1...18).map { i in
            makeFakeHole(number: i, par: Self.validPars18[i-1], hc: Self.validHcs18[i-1])
        }
        holes[3] = makeFakeHole(number: 4, par: 4, hc: nil)
        switch CourseValidator.buildArrays(from: holes) {
        case .success:   XCTFail("Expected failure")
        case .failure(let err): XCTAssertEqual(err, .missingHandicaps)
        }
    }

    func testBuildArraysWrongCount() {
        // 7 holes is not 9 or 18 — should return noHoleData
        let holes: [OpenGolfHoleData] = (1...7).map { i in
            makeFakeHole(number: i, par: 4, hc: i)
        }
        switch CourseValidator.buildArrays(from: holes) {
        case .success:   XCTFail("Expected failure")
        case .failure(let err): XCTAssertEqual(err, .noHoleData)
        }
    }

    func testBuildArraysZeroHolesReturnsNoHoleData() {
        switch CourseValidator.buildArrays(from: []) {
        case .success:   XCTFail("Expected failure")
        case .failure(let err): XCTAssertEqual(err, .noHoleData)
        }
    }

    func testBuildArraysNineHoleValid() {
        let pars: [Int] = [4,3,5,4,4,3,5,4,4]
        let hcs:  [Int] = [1,9,3,7,5,2,8,4,6]
        let holes: [OpenGolfHoleData] = (1...9).map { i in
            makeFakeHole(number: i, par: pars[i-1], hc: hcs[i-1])
        }
        switch CourseValidator.buildArrays(from: holes) {
        case .success(let (builtPars, builtHcs)):
            XCTAssertEqual(builtPars, pars)
            XCTAssertEqual(builtHcs, hcs)
        case .failure(let err):
            XCTFail("Expected success, got \(err)")
        }
    }

    // MARK: - Helpers

    private func makeFakeHole(number: Int, par: Int, hc: Int?) -> OpenGolfHoleData {
        let json = """
        {"number":\(number),"par":\(par)\(hc.map { ",\"handicap_index\":\($0)" } ?? "")}
        """.data(using: .utf8)!
        return try! JSONDecoder().decode(OpenGolfHoleData.self, from: json)
    }
}
