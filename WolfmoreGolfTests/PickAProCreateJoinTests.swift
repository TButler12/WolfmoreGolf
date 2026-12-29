import XCTest
@testable import WolfmoreGolf

final class PickAProCreateJoinTests: XCTestCase {

    // MARK: - Create validation

    func testCreate_missingEventName_fails() {
        let err = PickAProValidator.validateCreate(
            name: "",
            tourCourseName: "Augusta National",
            tourPars: Array(repeating: 4, count: 18)
        )
        XCTAssertNotNil(err)
    }

    func testCreate_missingTourCourse_fails() {
        let err = PickAProValidator.validateCreate(
            name: "Club Classic",
            tourCourseName: "  ",
            tourPars: Array(repeating: 4, count: 18)
        )
        XCTAssertNotNil(err)
    }

    func testCreate_wrongParCount_fails() {
        let err = PickAProValidator.validateCreate(
            name: "Club Classic",
            tourCourseName: "Augusta",
            tourPars: Array(repeating: 4, count: 9)
        )
        XCTAssertNotNil(err)
        XCTAssert(err!.contains("18"))
    }

    func testCreate_parOutOfRange_fails() {
        var pars = Array(repeating: 4, count: 18)
        pars[0] = 2
        let err = PickAProValidator.validateCreate(
            name: "Club Classic",
            tourCourseName: "Augusta",
            tourPars: pars
        )
        XCTAssertNotNil(err)
    }

    func testCreate_validParams_passes() {
        let pars = [4,4,3,5,4,3,4,5,4, 4,5,3,4,4,5,3,4,4]
        XCTAssertEqual(pars.count, 18)
        let err = PickAProValidator.validateCreate(
            name: "Club Classic",
            tourCourseName: "Augusta National",
            tourPars: pars
        )
        XCTAssertNil(err)
    }

    // MARK: - Join validation

    private let validPars = [4,4,3,5,4,3,4,5,4, 4,5,3,4,4,5,3,4,4]
    private let validHcs  = [1,5,15,3,13,17,7,11,9, 2,6,16,4,14,18,8,12,10]

    func testJoin_missingName_fails() {
        let err = PickAProValidator.validateJoin(
            playerName: "", handicap: 10, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNotNil(err)
    }

    func testJoin_handicapTooLow_fails() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: -15, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNotNil(err)
    }

    func testJoin_handicapTooHigh_fails() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: 55, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNotNil(err)
    }

    func testJoin_wrongParCount_fails() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: 10, homeCoursePars: Array(repeating: 4, count: 9), homeCourseHcs: validHcs)
        XCTAssertNotNil(err)
    }

    func testJoin_wrongHcCount_fails() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: 10, homeCoursePars: validPars, homeCourseHcs: Array(1...9))
        XCTAssertNotNil(err)
    }

    func testJoin_duplicateHcs_fails() {
        var badHcs = validHcs
        badHcs[0] = badHcs[1]  // duplicate
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: 10, homeCoursePars: validPars, homeCourseHcs: badHcs)
        XCTAssertNotNil(err)
    }

    func testJoin_validPlusHandicap_passes() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: -5, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNil(err)
    }

    func testJoin_validScratchHandicap_passes() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom", handicap: 0, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNil(err)
    }

    func testJoin_valid_passes() {
        let err = PickAProValidator.validateJoin(
            playerName: "Tom Butler", handicap: 12, homeCoursePars: validPars, homeCourseHcs: validHcs)
        XCTAssertNil(err)
    }

    // MARK: - Max entries / capacity

    func testCapacity_notFull() {
        XCTAssertFalse(PickAProValidator.isAtCapacity(currentCount: 59, maxEntries: 60))
    }

    func testCapacity_exactlyFull() {
        XCTAssertTrue(PickAProValidator.isAtCapacity(currentCount: 60, maxEntries: 60))
    }

    func testCapacity_overFull() {
        XCTAssertTrue(PickAProValidator.isAtCapacity(currentCount: 61, maxEntries: 60))
    }

    func testCapacity_zero() {
        XCTAssertFalse(PickAProValidator.isAtCapacity(currentCount: 0, maxEntries: 1))
    }

    func testCapacity_singleSlot_full() {
        XCTAssertTrue(PickAProValidator.isAtCapacity(currentCount: 1, maxEntries: 1))
    }

    // MARK: - Groups

    private func makePlayer(id: UUID = UUID(), name: String, group: String?) -> PickAProPlayerRecord {
        PickAProPlayerRecord(
            id: id,
            tournamentId: UUID(),
            playerName: name,
            handicap: 10,
            group: group
        )
    }

    func testGroupSummary_noGroups_isEmpty() {
        let players = [makePlayer(name: "A", group: nil), makePlayer(name: "B", group: nil)]
        XCTAssertTrue(PickAProValidator.groupSummary(from: players).isEmpty)
    }

    func testGroupSummary_twoGroups_correctCounts() {
        let players = [
            makePlayer(name: "A", group: "A Flight"),
            makePlayer(name: "B", group: "A Flight"),
            makePlayer(name: "C", group: "B Flight"),
            makePlayer(name: "D", group: nil),
        ]
        let summary = PickAProValidator.groupSummary(from: players)
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary.first(where: { $0.name == "A Flight" })?.count, 2)
        XCTAssertEqual(summary.first(where: { $0.name == "B Flight" })?.count, 1)
    }

    func testGroupSummary_sortedAlphabetically() {
        let players = [
            makePlayer(name: "X", group: "Z Flight"),
            makePlayer(name: "Y", group: "A Flight"),
        ]
        let names = PickAProValidator.groupSummary(from: players).map { $0.name }
        XCTAssertEqual(names, ["A Flight", "Z Flight"])
    }

    func testGroupAssignment_mutatesCorrectly() {
        var players = [
            makePlayer(name: "Alice", group: nil),
            makePlayer(name: "Bob",   group: nil),
        ]
        players[0].group = "A Flight"
        XCTAssertEqual(players[0].group, "A Flight")
        XCTAssertNil(players[1].group)
    }

    func testGroupClear_setsNil() {
        var player = makePlayer(name: "Alice", group: "A Flight")
        XCTAssertEqual(player.group, "A Flight")
        player.group = nil
        XCTAssertNil(player.group)
    }

    // MARK: - Counting rounds display

    func testCountingDisplay_sat() {
        XCTAssertEqual(PickAProValidator.countingRoundsDisplay("sat"), "Saturday")
    }

    func testCountingDisplay_sun() {
        XCTAssertEqual(PickAProValidator.countingRoundsDisplay("sun"), "Sunday")
    }

    func testCountingDisplay_both() {
        XCTAssertEqual(PickAProValidator.countingRoundsDisplay("both"), "Saturday & Sunday")
    }

    // MARK: - Field screen join code

    func testFieldScreen_codeSection_firstRowShowsJoinCode() {
        let code = "K7P2QX"
        let event = ClubEventRecord(
            id: UUID(), code: code, name: "Test Tournament", organizerDeviceId: "device-test",
            numDays: 1, status: "setup", format: "pick_a_pro"
        )
        let vc = PickAProFieldViewController(event: event)
        vc.loadViewIfNeeded()
        // Call the data source directly — no window needed for configuration checks.
        let cell = vc.tableView(vc.tableView, cellForRowAt: IndexPath(row: 0, section: 0))
        guard let cfg = cell.contentConfiguration as? UIListContentConfiguration else {
            XCTFail("Code cell should use UIListContentConfiguration"); return
        }
        XCTAssertEqual(cfg.text, code, "First row of join-code section must display the tournament code")
    }
}
