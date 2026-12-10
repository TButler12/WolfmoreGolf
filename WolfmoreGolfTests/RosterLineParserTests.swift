import XCTest
@testable import WolfmoreGolf

final class RosterLineParserTests: XCTestCase {

    // MARK: - parseHandicap

    func testParseHandicap_plain_integer() {
        XCTAssertEqual(RosterLineParser.parseHandicap("12"), 12)
    }

    func testParseHandicap_negative_integer() {
        XCTAssertEqual(RosterLineParser.parseHandicap("-3"), -3)
    }

    func testParseHandicap_plus_prefix_stored_as_negative() {
        XCTAssertEqual(RosterLineParser.parseHandicap("+2"), -2)
    }

    func testParseHandicap_plus_zero_stored_as_zero() {
        XCTAssertEqual(RosterLineParser.parseHandicap("+0"), 0)
    }

    func testParseHandicap_plus_ten_stored_as_neg_ten() {
        XCTAssertEqual(RosterLineParser.parseHandicap("+10"), -10)
    }

    func testParseHandicap_non_numeric_returns_nil() {
        XCTAssertNil(RosterLineParser.parseHandicap("abc"))
    }

    // MARK: - parseLine: plus handicap end-to-end

    func testParseLine_commaFormat_plusHandicap() {
        let row = RosterLineParser.parseLine("John Smith, +2")
        XCTAssertTrue(row?.isValid == true, "'+2' should parse as valid")
        XCTAssertEqual(row?.name, "John Smith")
        XCTAssertEqual(row?.handicap, -2)
    }

    func testParseLine_spaceFormat_plusHandicap() {
        let row = RosterLineParser.parseLine("Alice Jones +3")
        XCTAssertTrue(row?.isValid == true)
        XCTAssertEqual(row?.handicap, -3)
    }

    func testParseLine_lastFirstComma_plusHandicap() {
        let row = RosterLineParser.parseLine("Jones, Alice, +1")
        XCTAssertTrue(row?.isValid == true)
        XCTAssertEqual(row?.handicap, -1)
    }

    // MARK: - Range −10 to 54

    func testParseLine_negTen_validBoundary() {
        let row = RosterLineParser.parseLine("Tom B, -10")
        XCTAssertTrue(row?.isValid == true)
        XCTAssertEqual(row?.handicap, -10)
    }

    func testParseLine_negEleven_invalidRange() {
        let row = RosterLineParser.parseLine("Tom B, -11")
        XCTAssertFalse(row?.isValid == true)
        XCTAssertNotNil(row?.error)
    }

    func testParseLine_fifty4_validBoundary() {
        let row = RosterLineParser.parseLine("Tom B, 54")
        XCTAssertTrue(row?.isValid == true)
        XCTAssertEqual(row?.handicap, 54)
    }

    func testParseLine_fifty5_invalidRange() {
        let row = RosterLineParser.parseLine("Tom B, 55")
        XCTAssertFalse(row?.isValid == true)
        XCTAssertNotNil(row?.error)
    }

    func testParseLine_plusEleven_invalidRange() {
        // "+11" → stored as -11 → out of range
        let row = RosterLineParser.parseLine("Tom B, +11")
        XCTAssertFalse(row?.isValid == true)
        XCTAssertNotNil(row?.error)
    }

    func testParseLine_plusTen_validBoundary() {
        // "+10" → stored as -10 → valid lower bound
        let row = RosterLineParser.parseLine("Tom B, +10")
        XCTAssertTrue(row?.isValid == true)
        XCTAssertEqual(row?.handicap, -10)
    }

    // MARK: - Error messages mention new range

    func testParseLine_outOfRange_errorMessage() {
        let row = RosterLineParser.parseLine("Tom B, 55")
        XCTAssertTrue(row?.error?.contains("−10") == true || row?.error?.contains("-10") == true,
                      "error should mention -10 lower bound")
        XCTAssertTrue(row?.error?.contains("54") == true)
    }

    // MARK: - Header row skip

    func testParse_skips_nameHandicap_header() {
        let text = "Name,Handicap\nJohn Smith, 14\nTom Jones, 7"
        let rows = RosterLineParser.parse(text: text)
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.allSatisfy { $0.isValid })
    }

    func testParse_skips_header_containing_name() {
        let text = "Player Name, HC\nAlice Hall, 12"
        let rows = RosterLineParser.parse(text: text)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].name, "Alice Hall")
    }

    func testParse_skips_header_containing_handicap_caseInsensitive() {
        let text = "HANDICAP INDEX,NAME\nBob Smith, 5"
        let rows = RosterLineParser.parse(text: text)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].handicap, 5)
    }

    func testParse_does_not_skip_valid_first_line() {
        let text = "John Smith, 7\nTom Jones, 5"
        let rows = RosterLineParser.parse(text: text)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].name, "John Smith")
    }

    func testParse_does_not_skip_first_line_without_name_or_handicap_keyword() {
        // "Date,Score" is not a player line but doesn't match the skip keyword — kept as error row
        let text = "Date,Score\nJohn Smith, 7"
        let rows = RosterLineParser.parse(text: text)
        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(rows[0].isValid) // "Date,Score" parses as name="Date", HC="Score" → error
        XCTAssertTrue(rows[1].isValid)
    }

    // MARK: - Three formats

    func testParseLine_firstLastHC_commaFormat() {
        let row = RosterLineParser.parseLine("John Smith, 14")
        XCTAssertEqual(row?.name, "John Smith")
        XCTAssertEqual(row?.handicap, 14)
        XCTAssertTrue(row?.isValid == true)
    }

    func testParseLine_lastFirstHC_reverses_name() {
        let row = RosterLineParser.parseLine("Smith, John, 14")
        XCTAssertEqual(row?.name, "John Smith")
        XCTAssertEqual(row?.handicap, 14)
        XCTAssertTrue(row?.isValid == true)
    }

    func testParseLine_spaceFormat() {
        let row = RosterLineParser.parseLine("John Smith 14")
        XCTAssertEqual(row?.name, "John Smith")
        XCTAssertEqual(row?.handicap, 14)
        XCTAssertTrue(row?.isValid == true)
    }

    func testParseLine_emptyLine_returnsNil() {
        XCTAssertNil(RosterLineParser.parseLine(""))
        XCTAssertNil(RosterLineParser.parseLine("   "))
    }

    func testParseLine_missingHandicap_returnsError() {
        let row = RosterLineParser.parseLine("John Smith")
        XCTAssertFalse(row?.isValid == true)
        XCTAssertNotNil(row?.error)
    }
}
