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

    private func makePlayer(
        id: UUID = UUID(), name: String, group: String?,
        cardSubmittedDay1: Bool = false, cardSubmittedDay2: Bool = false
    ) -> PickAProPlayerRecord {
        PickAProPlayerRecord(
            id: id,
            tournamentId: UUID(),
            playerName: name,
            handicap: 10,
            group: group,
            cardSubmittedDay1: cardSubmittedDay1,
            cardSubmittedDay2: cardSubmittedDay2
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

    // MARK: - Random draw

    private func makePro(name: String) -> TournamentPro {
        TournamentPro(id: UUID(), tournamentId: UUID(), name: name)
    }

    func testRandomDraw_allMembersAssigned() {
        let pros    = ["Scheffler", "McIlroy", "Fleetwood"].map { makePro(name: $0) }
        let members = ["A", "B", "C", "D", "E"].map { makePlayer(name: $0, group: nil) }
        let result  = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: [:])
        XCTAssertEqual(result.count, members.count)
        for m in members { XCTAssertNotNil(result[m.id]) }
    }

    func testRandomDraw_allProIDsValid() {
        let pros    = ["Pro A", "Pro B"].map { makePro(name: $0) }
        let members = (0..<5).map { makePlayer(name: "M\($0)", group: nil) }
        let proIds  = Set(pros.map { $0.id })
        let result  = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: [:])
        for (_, proId) in result { XCTAssertTrue(proIds.contains(proId)) }
    }

    func testRandomDraw_equalCounts_eachProUsedOnce() {
        let pros    = ["A", "B", "C"].map { makePro(name: $0) }
        let members = ["X", "Y", "Z"].map { makePlayer(name: $0, group: nil) }
        let result  = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: [:])
        let assignedIds = result.values.map { $0 }
        XCTAssertEqual(Set(assignedIds).count, 3, "With equal count, each pro used exactly once")
    }

    func testRandomDraw_preservesExistingAssignments() {
        let pros    = ["Pro1", "Pro2", "Pro3"].map { makePro(name: $0) }
        let members = ["A", "B", "C"].map { makePlayer(name: $0, group: nil) }
        let existing: [UUID: UUID] = [members[0].id: pros[0].id]
        let result  = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: existing)
        XCTAssertEqual(result[members[0].id], pros[0].id, "Existing assignment must be preserved")
        XCTAssertNotNil(result[members[1].id])
        XCTAssertNotNil(result[members[2].id])
    }

    func testRandomDraw_emptyPros_returnsExisting() {
        let members = ["A", "B"].map { makePlayer(name: $0, group: nil) }
        let result  = PickAProValidator.randomDraw(members: members, pros: [], existingAssignments: [:])
        XCTAssertTrue(result.isEmpty)
    }

    func testRandomDraw_emptyMembers_returnsExisting() {
        let pros   = ["Pro"].map { makePro(name: $0) }
        let result = PickAProValidator.randomDraw(members: [], pros: pros, existingAssignments: [:])
        XCTAssertTrue(result.isEmpty)
    }

    func testRandomDraw_moreMemsThanPros_noExcessiveReuse() {
        // 2 pros, 6 members → each pro used exactly 3 times
        let pros    = ["Pro1", "Pro2"].map { makePro(name: $0) }
        let members = (0..<6).map { makePlayer(name: "M\($0)", group: nil) }
        let result  = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: [:])
        var countByPro: [UUID: Int] = [:]
        for (_, proId) in result { countByPro[proId, default: 0] += 1 }
        for (_, count) in countByPro {
            XCTAssertLessThanOrEqual(count, 3, "With 2 pros and 6 members, each pro used at most 3 times")
        }
    }

    // MARK: - Step 6: Scorecards

    // ── Counting day ──────────────────────────────────────────────────

    private func makeSaturday() -> Date {
        // Find the next Saturday from a known Sunday baseline (2026-01-04 is a Sunday).
        var comps = DateComponents(); comps.year = 2026; comps.month = 1; comps.day = 10
        return Calendar.current.date(from: comps)!  // Saturday 2026-01-10
    }
    private func makeSunday() -> Date {
        var comps = DateComponents(); comps.year = 2026; comps.month = 1; comps.day = 11
        return Calendar.current.date(from: comps)!  // Sunday 2026-01-11
    }
    private func makeMonday() -> Date {
        var comps = DateComponents(); comps.year = 2026; comps.month = 1; comps.day = 12
        return Calendar.current.date(from: comps)!  // Monday 2026-01-12
    }

    func testCountingDay_sat_onSaturday_isDay1() {
        XCTAssertEqual(PickAProValidator.countingDay(countingRounds: "sat", date: makeSaturday()), 1)
    }

    func testCountingDay_sat_onSunday_isNil() {
        XCTAssertNil(PickAProValidator.countingDay(countingRounds: "sat", date: makeSunday()))
    }

    func testCountingDay_sat_onWeekday_isNil() {
        XCTAssertNil(PickAProValidator.countingDay(countingRounds: "sat", date: makeMonday()))
    }

    func testCountingDay_sun_onSunday_isDay1() {
        XCTAssertEqual(PickAProValidator.countingDay(countingRounds: "sun", date: makeSunday()), 1)
    }

    func testCountingDay_sun_onSaturday_isNil() {
        XCTAssertNil(PickAProValidator.countingDay(countingRounds: "sun", date: makeSaturday()))
    }

    func testCountingDay_both_satIsDay1() {
        XCTAssertEqual(PickAProValidator.countingDay(countingRounds: "both", date: makeSaturday()), 1)
    }

    func testCountingDay_both_sunIsDay2() {
        XCTAssertEqual(PickAProValidator.countingDay(countingRounds: "both", date: makeSunday()), 2)
    }

    func testCountingDay_both_weekdayIsNil() {
        XCTAssertNil(PickAProValidator.countingDay(countingRounds: "both", date: makeMonday()))
    }

    // ── Card completeness ─────────────────────────────────────────────

    func testCardComplete_allGross_isComplete() {
        let entries = Array(repeating: MemberHoleScore.gross(4), count: 18)
        XCTAssertTrue(PickAProValidator.isCardComplete(entries))
    }

    func testCardComplete_onePending_isIncomplete() {
        var entries = Array(repeating: MemberHoleScore.gross(4), count: 18)
        entries[7] = .pending
        XCTAssertFalse(PickAProValidator.isCardComplete(entries))
    }

    func testCardComplete_pickupIsAllowed() {
        // Pickup is an explicit entered score (0 pts) — card is still complete.
        var entries = Array(repeating: MemberHoleScore.gross(4), count: 18)
        entries[0] = .pickup
        entries[17] = .pickup
        XCTAssertTrue(PickAProValidator.isCardComplete(entries))
    }

    func testCardComplete_wrongCount_isIncomplete() {
        let entries = Array(repeating: MemberHoleScore.gross(4), count: 17)  // only 17 holes
        XCTAssertFalse(PickAProValidator.isCardComplete(entries))
    }

    // ── Card lock state ───────────────────────────────────────────────

    func testCardLocked_submittedDay1() {
        let player = makePlayer(name: "P", group: nil, cardSubmittedDay1: true)
        XCTAssertTrue(PickAProValidator.isCardLocked(player: player, day: 1))
        XCTAssertFalse(PickAProValidator.isCardLocked(player: player, day: 2))
    }

    func testCardLocked_notSubmitted_isUnlocked() {
        let player = makePlayer(name: "P", group: nil)
        XCTAssertFalse(PickAProValidator.isCardLocked(player: player, day: 1))
        XCTAssertFalse(PickAProValidator.isCardLocked(player: player, day: 2))
    }

    func testOrganizerUnlock_clearsDay1Lock() {
        // Simulates organizer clearing the submission flag (SupabaseService call + local mutation).
        var player = makePlayer(name: "P", group: nil, cardSubmittedDay1: true)
        XCTAssertTrue(PickAProValidator.isCardLocked(player: player, day: 1))
        player.cardSubmittedDay1 = false
        XCTAssertFalse(PickAProValidator.isCardLocked(player: player, day: 1))
    }

    // ── Import from local round ───────────────────────────────────────

    func testImport_mapsHoles1to18() {
        let raw: [Int?] = (1...18).map { $0 }  // [1, 2, ..., 18]
        let result = PickAProValidator.importLocalRound(raw)
        XCTAssertEqual(result.count, 18)
        XCTAssertEqual(result[0],  .gross(1))
        XCTAssertEqual(result[17], .gross(18))
    }

    func testImport_nilScoreStaysPending() {
        var raw = Array(repeating: Optional<Int>.some(4), count: 18)
        raw[8] = nil
        let result = PickAProValidator.importLocalRound(raw)
        XCTAssertEqual(result[8], .pending)
        XCTAssertEqual(result[0], .gross(4))
    }

    func testImport_shorterArray_remainderPending() {
        // If the local game has fewer than 18 scores, missing holes become .pending.
        let raw: [Int?] = Array(repeating: 5, count: 9)  // only 9 holes scored
        let result = PickAProValidator.importLocalRound(raw)
        XCTAssertEqual(result.count, 18)
        XCTAssertEqual(result[0], .gross(5))
        XCTAssertEqual(result[9], .pending)
    }

    func testImport_moreScoresThan18_onlyFirst18Used() {
        let raw: [Int?] = Array(repeating: Optional<Int>.some(4), count: 20)
        let result = PickAProValidator.importLocalRound(raw)
        XCTAssertEqual(result.count, 18)
    }

    // ── Pickup = 0 points ─────────────────────────────────────────────

    func testPickup_zeroPoints_cardContext() {
        // In a full card, a pickup hole scores 0 — it's included but contributes nothing.
        let pts = PickAProScoringEngine.memberHolePoints(.pickup, par: 4, memberHC: 10, holeHCRank: 3)
        XCTAssertEqual(pts, 0)
        XCTAssertNotNil(pts, "Pickup must return 0, not nil — it is an entered score")
    }

    // MARK: - Play Window

    private func makeEventWithWindow(start: String, end: String, counting: String = "sat") -> ClubEventRecord {
        ClubEventRecord(
            id: UUID(), code: "TESTXX", name: "Test", organizerDeviceId: "dev",
            numDays: 1, status: "active", format: "pick_a_pro",
            countingRounds: counting,
            playWindowStart: start, playWindowEnd: end
        )
    }

    private func makeDate(year: Int, month: Int, day: Int) -> Date {
        var c = DateComponents(); c.year = year; c.month = month; c.day = day
        return Calendar.current.date(from: c)!
    }

    func testPlayWindow_insideWindow() {
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13")
        let tuesday = makeDate(year: 2026, month: 1, day: 12)
        XCTAssertTrue(PickAProValidator.isWithinPlayWindow(date: tuesday, event: event))
    }

    func testPlayWindow_beforeWindow() {
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13")
        let friday = makeDate(year: 2026, month: 1, day: 9)
        XCTAssertFalse(PickAProValidator.isWithinPlayWindow(date: friday, event: event))
    }

    func testPlayWindow_afterWindow() {
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13")
        let wednesday = makeDate(year: 2026, month: 1, day: 14)
        XCTAssertFalse(PickAProValidator.isWithinPlayWindow(date: wednesday, event: event))
    }

    func testPlayWindow_nilWindow_returnsFalse() {
        let event = ClubEventRecord(
            id: UUID(), code: "TESTXX", name: "Test", organizerDeviceId: "dev",
            numDays: 1, status: "active", format: "pick_a_pro"
        )
        XCTAssertFalse(PickAProValidator.isWithinPlayWindow(date: makeSaturday(), event: event))
    }

    func testPlayWindow_onStartDate_isInside() {
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13")
        let startDay = makeDate(year: 2026, month: 1, day: 10)
        XCTAssertTrue(PickAProValidator.isWithinPlayWindow(date: startDay, event: event))
    }

    func testPlayWindow_onEndDate_isInside() {
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13")
        let endDay = makeDate(year: 2026, month: 1, day: 13)
        XCTAssertTrue(PickAProValidator.isWithinPlayWindow(date: endDay, event: event))
    }

    // ── Available rounds ─────────────────────────────────────────────

    func testAvailableRounds_sat_isOne() {
        XCTAssertEqual(PickAProValidator.availableRounds(for: "sat"), [1])
    }

    func testAvailableRounds_sun_isOne() {
        XCTAssertEqual(PickAProValidator.availableRounds(for: "sun"), [1])
    }

    func testAvailableRounds_both_isTwo() {
        XCTAssertEqual(PickAProValidator.availableRounds(for: "both"), [1, 2])
    }

    func testTwoCards_bothCounting() {
        // 'both' events should offer exactly Round 1 and Round 2
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13", counting: "both")
        XCTAssertEqual(PickAProValidator.availableRounds(for: event.countingRounds ?? "sat"), [1, 2])
    }

    func testRoundPairing_independentOfPlayDate() {
        // Round number is a property of counting_rounds, not the calendar day submission occurs on.
        // A member submitting on Tuesday in a Sat window still submits Round 1.
        let event = makeEventWithWindow(start: "2026-01-10", end: "2026-01-13", counting: "sat")
        let tuesday = makeDate(year: 2026, month: 1, day: 12) // a Tuesday
        XCTAssertTrue(PickAProValidator.isWithinPlayWindow(date: tuesday, event: event),
                      "Tuesday is inside the window so Round 1 is submittable")
        XCTAssertEqual(PickAProValidator.availableRounds(for: event.countingRounds ?? "sat"), [1],
                       "Only Round 1 regardless of play date")
    }

    // ── Window display ───────────────────────────────────────────────

    func testPlayWindowDisplay_formatsCorrectly() {
        let result = PickAProValidator.playWindowDisplay(start: "2026-04-11", end: "2026-04-14")
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.contains("Apr"), "Display should include month abbreviation")
    }

    func testPlayWindowDisplay_nilOnBadInput() {
        XCTAssertNil(PickAProValidator.playWindowDisplay(start: "not-a-date", end: "2026-04-14"))
    }

    // ── Field screen join code ─────────────────────────────────────────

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
