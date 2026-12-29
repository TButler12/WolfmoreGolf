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

    static func countingRoundsDisplay(_ value: String) -> String {
        switch value {
        case "sat":  return "Saturday"
        case "sun":  return "Sunday"
        case "both": return "Saturday & Sunday"
        default:     return value
        }
    }
}
