import Foundation

// MARK: - Status

enum LeaderboardStatus: Equatable {
    case complete        // member submitted + all pro holes entered
    case proPending      // member submitted; pro scores not fully entered
    case waitingOnMember // member has not submitted a card
}

// MARK: - Single-round entry

struct PickAProLeaderboardEntry {
    let player: PickAProPlayerRecord
    let pro: TournamentPro?
    let day: Int
    // 18 elements (0-indexed) — nil means pending (not entered)
    let memberHolePoints: [Int?]
    let memberGross: [Int?]
    let memberNet: [Int?]
    let proHolePoints: [Int?]
    let proGross: [Int?]
    let status: LeaderboardStatus

    // MARK: Totals

    var memberTotal: Int? {
        guard !memberHolePoints.contains(where: { $0 == nil }) else { return nil }
        return memberHolePoints.compactMap { $0 }.reduce(0, +)
    }
    var proTotal: Int? {
        guard !proHolePoints.contains(where: { $0 == nil }) else { return nil }
        return proHolePoints.compactMap { $0 }.reduce(0, +)
    }
    var teamTotal: Int? {
        guard let m = memberTotal, let p = proTotal else { return nil }
        return m + p
    }
    var partialTeamTotal: Int {
        memberHolePoints.compactMap { $0 }.reduce(0, +)
        + proHolePoints.compactMap { $0 }.reduce(0, +)
    }

    // MARK: Per-hole team points

    var teamHolePoints: [Int?] {
        (0..<18).map { i in
            guard let m = memberHolePoints[i], let p = proHolePoints[i] else { return nil }
            return m + p
        }
    }

    // MARK: Tiebreaker helpers (complete values only)

    var completedTeamHolePoints: [Int]? {
        PickAProScoringEngine.completedHolePoints(teamHolePoints)
    }
}

// MARK: - Combined entry (for "both" overall leaderboard)

struct PickAProLeaderboardCombined {
    let player: PickAProPlayerRecord
    let pro: TournamentPro?
    let round1: PickAProLeaderboardEntry?
    let round2: PickAProLeaderboardEntry?

    var memberTotal: Int? {
        guard let m1 = round1?.memberTotal, let m2 = round2?.memberTotal else { return nil }
        return m1 + m2
    }
    var proTotal: Int? {
        guard let p1 = round1?.proTotal, let p2 = round2?.proTotal else { return nil }
        return p1 + p2
    }
    var teamTotal: Int? {
        guard let m = memberTotal, let p = proTotal else { return nil }
        return m + p
    }
    var partialTeamTotal: Int {
        (round1?.partialTeamTotal ?? 0) + (round2?.partialTeamTotal ?? 0)
    }
    var status: LeaderboardStatus {
        let s1 = round1?.status ?? .waitingOnMember
        let s2 = round2?.status ?? .waitingOnMember
        if s1 == .complete && s2 == .complete { return .complete }
        if s1 == .waitingOnMember || s2 == .waitingOnMember { return .waitingOnMember }
        return .proPending
    }
    // Tiebreaker uses the final counting round (round 2 for "both")
    var completedTeamHolePoints: [Int]? { round2?.completedTeamHolePoints }
}

// MARK: - Display row (powers the table regardless of mode)

struct LeaderboardDisplayRow {
    let playerName: String
    let proName: String?
    let group: String?
    let memberTotal: Int?
    let proTotal: Int?
    let teamTotal: Int?
    let partialTeamTotal: Int
    let status: LeaderboardStatus
    let completedTeamHolePoints: [Int]?
    let detailEntries: [PickAProLeaderboardEntry]
}

// MARK: - Engine

enum PickAProLeaderboardEngine {

    // MARK: Build a single entry

    static func buildEntry(
        player: PickAProPlayerRecord,
        pro: TournamentPro?,
        day: Int,
        memberScores: [PickAProAllMemberScore],
        proScores: [ProRoundScore],
        tourPars: [Int]
    ) -> PickAProLeaderboardEntry {
        let submitted = day == 1 ? player.cardSubmittedDay1 : player.cardSubmittedDay2
        let hcInt     = Int(player.handicap.rounded())
        let homePars  = player.homeCoursePars ?? Array(repeating: 4, count: 18)
        let homeHcs   = player.homeCourseHcs  ?? Array(1...18)

        // Member side
        var memberHolePoints: [Int?] = Array(repeating: nil, count: 18)
        var memberGross:      [Int?] = Array(repeating: nil, count: 18)
        var memberNet:        [Int?] = Array(repeating: nil, count: 18)

        if submitted {
            let playerHoles = memberScores.filter { $0.playerId == player.id && $0.day == day }
            for s in playerHoles where s.holeNumber >= 1 && s.holeNumber <= 18 {
                let i   = s.holeNumber - 1
                let par = homePars[i]
                let hc  = homeHcs[i]
                if s.pickUp {
                    memberGross[i]       = nil
                    memberNet[i]         = nil
                    memberHolePoints[i]  = 0
                } else if let g = s.grossScore {
                    let strokes          = PickAProScoringEngine.memberStrokes(memberHC: hcInt, holeHCRank: hc)
                    memberGross[i]       = g
                    memberNet[i]         = g - strokes
                    memberHolePoints[i]  = PickAProScoringEngine.memberHolePoints(
                        .gross(g), par: par, memberHC: hcInt, holeHCRank: hc)
                }
            }
        }

        // Pro side
        let wd = pro?.withdrewAfterHole
        var rawProScores: [Int?] = Array(repeating: nil, count: 18)
        for s in proScores where s.proId == pro?.id && s.day == day
                                 && s.holeNumber >= 1 && s.holeNumber <= 18 {
            rawProScores[s.holeNumber - 1] = s.grossScore
        }
        let filledPro = PickAProValidator.proScoresWithWD(
            scores: rawProScores, withdrawnAfterHole: wd, pars: tourPars)

        var proHolePoints: [Int?] = Array(repeating: nil, count: 18)
        var proGross:      [Int?] = Array(repeating: nil, count: 18)
        for i in 0..<18 {
            let par    = tourPars[i]
            let holeNum = i + 1
            let isWD   = wd.map { holeNum > $0 } ?? false
            if isWD {
                proGross[i]      = par
                proHolePoints[i] = PickAProScoringEngine.proHolePoints(.withdrawn, par: par)
            } else if let g = filledPro[i] {
                proGross[i]      = g
                proHolePoints[i] = PickAProScoringEngine.proHolePoints(.gross(g), par: par)
            }
        }

        // Status
        let status: LeaderboardStatus
        if !submitted {
            status = .waitingOnMember
        } else if proHolePoints.contains(where: { $0 == nil }) {
            status = .proPending
        } else {
            status = .complete
        }

        return PickAProLeaderboardEntry(
            player: player, pro: pro, day: day,
            memberHolePoints: memberHolePoints,
            memberGross: memberGross,
            memberNet: memberNet,
            proHolePoints: proHolePoints,
            proGross: proGross,
            status: status
        )
    }

    // MARK: Build all entries for one day

    static func buildAllEntries(
        roster: [PickAProPlayerRecord],
        pros: [TournamentPro],
        day: Int,
        memberScores: [PickAProAllMemberScore],
        proScores: [ProRoundScore],
        tourPars: [Int]
    ) -> [PickAProLeaderboardEntry] {
        roster.map { player in
            let pro = pros.first { $0.id == player.proId }
            return buildEntry(player: player, pro: pro, day: day,
                              memberScores: memberScores, proScores: proScores, tourPars: tourPars)
        }
    }

    // MARK: Build combined (for "both" overall)

    static func buildAllCombined(
        roster: [PickAProPlayerRecord],
        pros: [TournamentPro],
        memberScores: [PickAProAllMemberScore],
        proScores: [ProRoundScore],
        tourPars: [Int]
    ) -> [PickAProLeaderboardCombined] {
        roster.map { player in
            let pro = pros.first { $0.id == player.proId }
            let e1 = buildEntry(player: player, pro: pro, day: 1,
                                memberScores: memberScores, proScores: proScores, tourPars: tourPars)
            let e2 = buildEntry(player: player, pro: pro, day: 2,
                                memberScores: memberScores, proScores: proScores, tourPars: tourPars)
            return PickAProLeaderboardCombined(player: player, pro: pro, round1: e1, round2: e2)
        }
    }

    // MARK: Rank entries

    static func rank(_ entries: [PickAProLeaderboardEntry]) -> [LeaderboardDisplayRow] {
        let rows = entries.map { e in
            LeaderboardDisplayRow(
                playerName: e.player.playerName,
                proName:    e.pro?.name,
                group:      e.player.group,
                memberTotal: e.memberTotal,
                proTotal:    e.proTotal,
                teamTotal:   e.teamTotal,
                partialTeamTotal: e.partialTeamTotal,
                status:      e.status,
                completedTeamHolePoints: e.completedTeamHolePoints,
                detailEntries: [e]
            )
        }
        return sortRows(rows)
    }

    static func rankCombined(_ combined: [PickAProLeaderboardCombined]) -> [LeaderboardDisplayRow] {
        let rows = combined.map { c in
            LeaderboardDisplayRow(
                playerName: c.player.playerName,
                proName:    c.pro?.name,
                group:      c.player.group,
                memberTotal: c.memberTotal,
                proTotal:    c.proTotal,
                teamTotal:   c.teamTotal,
                partialTeamTotal: c.partialTeamTotal,
                status:      c.status,
                completedTeamHolePoints: c.completedTeamHolePoints,
                detailEntries: [c.round1, c.round2].compactMap { $0 }
            )
        }
        return sortRows(rows)
    }

    // MARK: Private sort

    /// When the event is closed, members who never submitted a card ("No card") are
    /// segregated below all other rows, including incomplete teams.
    static func applyClosedSort(_ rows: [LeaderboardDisplayRow]) -> [LeaderboardDisplayRow] {
        let noCard = rows.filter { $0.status == .waitingOnMember }
        let rest   = rows.filter { $0.status != .waitingOnMember }
        return rest + noCard
    }

    private static func sortRows(_ rows: [LeaderboardDisplayRow]) -> [LeaderboardDisplayRow] {
        let complete   = rows.filter { $0.status == .complete }
        let incomplete = rows.filter { $0.status != .complete }

        let sortedComplete = complete.sorted { a, b in
            let at = a.teamTotal ?? 0, bt = b.teamTotal ?? 0
            if at != bt { return at > bt }
            // Tiebreaker using the existing PickAProScoringEngine
            if let ah = a.completedTeamHolePoints, let bh = b.completedTeamHolePoints {
                let result = PickAProScoringEngine.tieBreakResult(aHolePoints: ah, bHolePoints: bh)
                if result != 0 { return result > 0 }
            }
            return a.playerName < b.playerName
        }

        let sortedIncomplete = incomplete.sorted { $0.partialTeamTotal > $1.partialTeamTotal }

        return sortedComplete + sortedIncomplete
    }
}
