import XCTest
@testable import WolfmoreGolf

final class HandicapFieldTests: XCTestCase {

    // MARK: - displayString

    func testDisplayString_positive() {
        XCTAssertEqual(HandicapField.displayString(for: 14), "14")
    }

    func testDisplayString_zero() {
        XCTAssertEqual(HandicapField.displayString(for: 0), "0")
    }

    func testDisplayString_negative_showsPlusPrefix() {
        XCTAssertEqual(HandicapField.displayString(for: -2), "+2")
    }

    func testDisplayString_negTen() {
        XCTAssertEqual(HandicapField.displayString(for: -10), "+10")
    }

    func testDisplayString_highBoundary() {
        XCTAssertEqual(HandicapField.displayString(for: 54), "54")
    }

    // MARK: - parseValue

    func testParseValue_plusPrefix_storesAsNegative() {
        XCTAssertEqual(HandicapField.parseValue(from: "+2"), -2)
    }

    func testParseValue_integer() {
        XCTAssertEqual(HandicapField.parseValue(from: "12"), 12)
    }

    func testParseValue_zero() {
        XCTAssertEqual(HandicapField.parseValue(from: "0"), 0)
    }

    func testParseValue_plusZero() {
        XCTAssertEqual(HandicapField.parseValue(from: "+0"), 0)
    }

    func testParseValue_minusSyntax_storesDirectly() {
        XCTAssertEqual(HandicapField.parseValue(from: "-2"), -2)
    }

    func testParseValue_boundaryHigh() {
        XCTAssertEqual(HandicapField.parseValue(from: "54"), 54)
    }

    func testParseValue_boundaryLow_plusTen() {
        XCTAssertEqual(HandicapField.parseValue(from: "+10"), -10)
    }

    func testParseValue_outOfRangeHigh_returnsNil() {
        XCTAssertNil(HandicapField.parseValue(from: "55"))
    }

    func testParseValue_outOfRangeLow_plusEleven_returnsNil() {
        XCTAssertNil(HandicapField.parseValue(from: "+11"))
    }

    func testParseValue_nonNumeric_returnsNil() {
        XCTAssertNil(HandicapField.parseValue(from: "abc"))
    }

    func testParseValue_empty_returnsNil() {
        XCTAssertNil(HandicapField.parseValue(from: ""))
    }

    func testParseValue_whitespace_returnsNil() {
        XCTAssertNil(HandicapField.parseValue(from: "  "))
    }

    func testParseValue_plusWithLeadingSpaces() {
        XCTAssertEqual(HandicapField.parseValue(from: "  +2  "), -2)
    }

    // MARK: - toggleSign (via UITextField)

    func testToggleSign_addsPlus() {
        let tf = UITextField()
        tf.text = "14"
        HandicapField.toggleSign(in: tf)
        XCTAssertEqual(tf.text, "+14")
    }

    func testToggleSign_removesPlus() {
        let tf = UITextField()
        tf.text = "+14"
        HandicapField.toggleSign(in: tf)
        XCTAssertEqual(tf.text, "14")
    }

    func testToggleSign_zeroNoOp() {
        let tf = UITextField()
        tf.text = "0"
        HandicapField.toggleSign(in: tf)
        XCTAssertEqual(tf.text, "0")
    }

    func testToggleSign_emptyNoOp() {
        let tf = UITextField()
        tf.text = ""
        HandicapField.toggleSign(in: tf)
        XCTAssertEqual(tf.text, "")
    }

    // MARK: - Round-trip: displayString → parseValue

    func testRoundTrip_plusHandicap() {
        let stored = -2
        let display = HandicapField.displayString(for: stored)
        XCTAssertEqual(HandicapField.parseValue(from: display), stored)
    }

    func testRoundTrip_positiveHandicap() {
        let stored = 18
        let display = HandicapField.displayString(for: stored)
        XCTAssertEqual(HandicapField.parseValue(from: display), stored)
    }

    func testRoundTrip_zero() {
        let stored = 0
        let display = HandicapField.displayString(for: stored)
        XCTAssertEqual(HandicapField.parseValue(from: display), stored)
    }
}
