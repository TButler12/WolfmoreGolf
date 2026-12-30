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

    /// Returns the counting-day number (1 = Sat card, 2 = Sun card) for a given
    /// date, or nil when it is not a counting day for this tournament.
    /// Takes a date parameter so the logic is unit-testable.
    static func countingDay(countingRounds: String, date: Date = Date()) -> Int? {
        #if DEBUG
        if let overrideWeekday = UserDefaults.standard.object(forKey: "debug_weekday_override") as? Int {
            switch countingRounds {
            case "sat":  return overrideWeekday == 7 ? 1 : nil
            case "sun":  return overrideWeekday == 1 ? 1 : nil
            case "both": return overrideWeekday == 7 ? 1 : overrideWeekday == 1 ? 2 : nil
            default:     return nil
            }
        }
        #endif
        let weekday = Calendar.current.component(.weekday, from: date)
        // weekday: 1 = Sunday, 7 = Saturday
        switch countingRounds {
        case "sat":  return weekday == 7 ? 1 : nil
        case "sun":  return weekday == 1 ? 1 : nil
        case "both": return weekday == 7 ? 1 : weekday == 1 ? 2 : nil
        default:     return nil
        }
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

    static func countingRoundsDisplay(_ value: String) -> String {
        switch value {
        case "sat":  return "Saturday"
        case "sun":  return "Sunday"
        case "both": return "Saturday & Sunday"
        default:     return value
        }
    }
}
