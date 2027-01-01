import Foundation

enum PickAProValidator {

    // MARK: Create

    static func validateCreate(
        name: String,
        tourCourseName: String,
        tourPars: [Int]
    ) -> String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Event name is required."
        }
        if tourCourseName.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Tour course name is required."
        }
        if tourPars.count != 18 {
            return "Exactly 18 pars are required."
        }
        if tourPars.contains(where: { $0 < 3 || $0 > 5 }) {
            return "Each par must be 3, 4, or 5."
        }
        return nil
    }

    // MARK: Join

    static func validateJoin(
        playerName: String,
        handicap: Double,
        homeCoursePars: [Int],
        homeCourseHcs: [Int]
    ) -> String? {
        if playerName.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Player name is required."
        }
        if handicap < -10 || handicap > 54 {
            return "Handicap must be between −10 and 54."
        }
        if homeCoursePars.count != 18 {
            return "Home course requires exactly 18 pars."
        }
        if homeCourseHcs.count != 18 {
            return "Home course requires exactly 18 handicap values."
        }
        if homeCoursePars.contains(where: { $0 < 3 || $0 > 5 }) {
            return "Home course pars must all be 3, 4, or 5."
        }
        if Set(homeCourseHcs) != Set(1...18) {
            return "Home course handicaps must be exactly 1–18 with no duplicates."
        }
        return nil
    }

    // MARK: Capacity

    static func isAtCapacity(currentCount: Int, maxEntries: Int) -> Bool {
        currentCount >= maxEntries
    }

    // MARK: Groups

    static func groupSummary(
        from players: [PickAProPlayerRecord]
    ) -> [(name: String, count: Int)] {
        var tally: [String: Int] = [:]
        for p in players {
            guard let g = p.group, !g.isEmpty else { continue }
            tally[g, default: 0] += 1
        }
        return tally.map { ($0.key, $0.value) }.sorted { $0.name < $1.name }
    }

    // MARK: Random Draw

    /// Assigns unassigned members to pros, cycling through a fresh shuffled pool when
    /// the pool is exhausted (guarantees no pro is reused until every pro has been used once).
    /// Returns a merged map of all assignments — existing + newly drawn.
    static func randomDraw(
        members: [PickAProPlayerRecord],
        pros: [TournamentPro],
        existingAssignments: [UUID: UUID]
    ) -> [UUID: UUID] {
        let unassigned = members.filter { existingAssignments[$0.id] == nil }
        guard !pros.isEmpty && !unassigned.isEmpty else { return existingAssignments }

        var result = existingAssignments
        var pool = pros.map { $0.id }.shuffled()
        var poolIndex = 0

        for member in unassigned.shuffled() {
            if poolIndex >= pool.count {
                pool = pros.map { $0.id }.shuffled()
                poolIndex = 0
            }
            result[member.id] = pool[poolIndex]
            poolIndex += 1
        }
        return result
    }

    // MARK: Scorecards

    // "yyyy-MM-dd" formatter in the device's local time zone — shared by all helpers below.
    private static let ymdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM d"
        return f
    }()

    /// Returns the counting-day number (1 = Sat card, 2 = Sun card) for a given
    /// date, or nil when it is not a counting day for this tournament.
    /// Takes a date parameter so the logic is unit-testable.
    /// Note: this is used only for counting-day labeling; the submission gate
    /// is isWithinPlayWindow, not this function.
    static func countingDay(countingRounds: String, date: Date = Date()) -> Int? {
        let weekday = Calendar.current.component(.weekday, from: date)
        // weekday: 1 = Sunday, 7 = Saturday
        switch countingRounds {
        case "sat":  return weekday == 7 ? 1 : nil
        case "sun":  return weekday == 1 ? 1 : nil
        case "both": return weekday == 7 ? 1 : weekday == 1 ? 2 : nil
        default:     return nil
        }
    }

    /// True when today falls within the event's play window (inclusive of both endpoints).
    /// Uses the event's stored time zone so a Chicago organizer's "ends Tuesday" means
    /// Tuesday midnight Chicago time, not midnight UTC.
    /// Returns false when the window is not set (nil dates → window not configured yet).
    static func isWithinPlayWindow(date: Date = Date(), event: ClubEventRecord) -> Bool {
        guard let startStr = event.playWindowStart, let endStr = event.playWindowEnd else { return false }
        let tz    = event.timeZone.flatMap { TimeZone(identifier: $0) } ?? TimeZone(identifier: "UTC")!
        let today = ymdString(date, in: tz)
        return today >= startStr && today <= endStr
    }

    private static func ymdString(_ date: Date, in timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = timeZone
        return f.string(from: date)
    }

    /// Round numbers available for a given counting_rounds setting.
    /// 'sat' or 'sun' → [1]; 'both' → [1, 2].
    /// The round number is chosen by the member at submission time, independent of calendar day.
    static func availableRounds(for countingRounds: String) -> [Int] {
        countingRounds == "both" ? [1, 2] : [1]
    }

    /// Default play window for a new tournament: start = next Saturday (or Sunday for 'sun'),
    /// end = the following Tuesday. Organizers can override in the create/edit form.
    static func defaultPlayWindow(countingRounds: String, referenceDate: Date = Date()) -> (start: Date, end: Date) {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: referenceDate) // 1=Sun..7=Sat
        let daysToNextSat = weekday == 7 ? 7 : (7 - weekday + 7) % 7
        let nextSat  = cal.date(byAdding: .day, value: daysToNextSat, to: referenceDate)!
        let nextSun  = cal.date(byAdding: .day, value: 1, to: nextSat)!
        let tue      = cal.date(byAdding: .day, value: 3, to: nextSat)! // Sat+3 = Tue
        switch countingRounds {
        case "sun": return (start: nextSun, end: tue)
        default:    return (start: nextSat, end: tue)  // sat, both
        }
    }

    /// Formats a Date as "yyyy-MM-dd" for database storage.
    static func formatDate(_ date: Date) -> String { ymdFormatter.string(from: date) }

    /// Human-readable window string, e.g. "Sat Apr 11 – Tue Apr 14".
    /// Returns nil if either date string cannot be parsed.
    static func playWindowDisplay(start: String, end: String) -> String? {
        guard let s = ymdFormatter.date(from: start),
              let e = ymdFormatter.date(from: end) else { return nil }
        return "\(displayFormatter.string(from: s)) – \(displayFormatter.string(from: e))"
    }

    /// True when all 18 hole entries are non-pending (gross or pickup).
    static func isCardComplete(_ entries: [MemberHoleScore]) -> Bool {
        entries.count == 18 && !entries.contains(.pending)
    }

    /// True when the player's card for the given day has been submitted and locked.
    static func isCardLocked(player: PickAProPlayerRecord, day: Int) -> Bool {
        day == 1 ? player.cardSubmittedDay1 : player.cardSubmittedDay2
    }

    /// Maps raw GameData scores (0-indexed, slot 0, nil = not entered) to MemberHoleScore.
    /// Holes 0–17 map to Hole 1–18. Scores beyond index 17 are ignored.
    /// If the array is shorter than 18 the remaining holes become .pending.
    static func importLocalRound(_ scores: [Int?]) -> [MemberHoleScore] {
        (0..<18).map { i in
            guard i < scores.count, let g = scores[i] else { return .pending }
            return .gross(g)
        }
    }

    // MARK: Play window

    /// Returns an error string if the window is invalid, nil if OK.
    /// Mirrors the server-side guards in update_pick_a_pro_play_window.
    static func validatePlayWindow(start: Date, end: Date) -> String? {
        let cal  = Calendar.current
        let days = cal.dateComponents([.day], from: start, to: end).day ?? 0
        if days < 0  { return "Window end must be on or after window start." }
        if days > 30 { return "Play window cannot span more than 30 days." }
        return nil
    }

    // MARK: Member par grid

    /// Cycles a cell's par on successive taps: 3 → 4 → 5 → 3 (wraps).
    static func cycleMemberPar(_ current: Int) -> Int {
        current == 5 ? 3 : current + 1
    }

    // MARK: Pro score entry

    /// Cycles through the standard pro entry sequence on successive taps:
    /// pending → par → birdie → eagle → bogey → double → triple → par (wraps).
    static func cycleProScore(_ current: Int?, par: Int) -> Int {
        guard let g = current else { return par }
        switch g - par {
        case 0:  return par - 1  // par → birdie
        case -1: return par - 2  // birdie → eagle
        case -2: return par + 1  // eagle → bogey
        case 1:  return par + 2  // bogey → double bogey
        case 2:  return par + 3  // double → triple bogey
        default: return par      // triple (or unusual) → back to par
        }
    }

    /// Returns scores with WD holes (after withdrawnAfterHole) replaced by par.
    /// Passes through unchanged if withdrawnAfterHole is nil.
    static func proScoresWithWD(scores: [Int?], withdrawnAfterHole: Int?, pars: [Int]) -> [Int?] {
        guard let wd = withdrawnAfterHole, wd > 0 else { return scores }
        return (0..<18).map { i in
            let hole = i + 1
            if hole > wd { return pars.count > i ? pars[i] : 4 }
            return scores.count > i ? scores[i] : nil
        }
    }

    /// True when all 18 holes have scores and their gross sum differs from officialTotal.
    /// Returns false when officialTotal is nil (not entered) or any hole is pending.
    static func hasProRoundTotalMismatch(scores: [Int?], officialTotal: Int?) -> Bool {
        guard let official = officialTotal,
              !scores.contains(where: { $0 == nil }) else { return false }
        return scores.compactMap { $0 }.reduce(0, +) != official
    }

    /// Member names assigned to a given pro, in roster order.
    static func memberNamesForPro(_ proId: UUID, in roster: [PickAProPlayerRecord]) -> [String] {
        roster.filter { $0.proId == proId }.map { $0.playerName }
    }

    static func countingRoundsDisplay(_ value: String) -> String {
        switch value {
        case "sat":  return "Saturday"
        case "sun":  return "Sunday"
        case "both": return "Saturday & Sunday"
        default:     return value
        }
    }
}
