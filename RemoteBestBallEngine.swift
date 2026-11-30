// Pure match-play scoring for Remote Best Ball 2v2.
// No UIKit, no Supabase, no CourseLibrary.
//
// Each player plays their own full course handicap (no "off the low player").
// Holes are pre-paired by HC rank across the two courses; this engine only
// receives already-paired input.
//
// hc_allowance NULL → treat as 1.0 at the call site. The engine receives the
// pre-computed playingHc (= round(courseHC × allowance)) and does not re-apply
// any allowance factor.

enum RemoteBestBallEngine {

    // MARK: - Input

    /// One player's contribution to a single paired hole.
    struct PlayerInput {
        /// Effective playing HC; allowance already applied.
        let playingHc: Int
        /// HC rank of this specific hole on the player's own course (1–18).
        let holeHcRank: Int
        /// .notEntered = hole not yet scored (makes the whole pair pending).
        /// .pickedUp   = player lifted ball intentionally.
        /// .gross(n)   = strokes taken.
        let score: HoleScore
    }

    /// All four players' scores for one HC-rank slot.
    struct PairedHoleInput {
        let pairRank: Int           // 1–9 within the nine; display-only
        let team1CourseA: PlayerInput
        let team1CourseB: PlayerInput
        let team2CourseA: PlayerInput
        let team2CourseB: PlayerInput
    }

    // MARK: - Output

    struct PlayerResult {
        let score: HoleScore
        /// Strokes received on this hole (+) or given (−, plus handicap).
        let strokes: Int
        /// gross − strokes; nil when notEntered or pickedUp.
        let net: Int?
    }

    enum PlayerCourse { case a, b }

    struct TeamResult {
        let courseA: PlayerResult
        let courseB: PlayerResult
        /// Lower net of the two players; nil if both notEntered or both pickedUp.
        let bestNet: Int?
        /// Which player holds the counting ball; nil when bestNet is nil.
        let countingCourse: PlayerCourse?
        /// True only when BOTH players are .pickedUp (not .notEntered).
        let bothPickedUp: Bool
    }

    enum HoleStatus: Equatable {
        /// At least one player still .notEntered; excluded from running total.
        case pending
        case team1Wins
        case team2Wins
        case halved
    }

    struct PairedHoleResult {
        let pairRank: Int
        let team1: TeamResult
        let team2: TeamResult
        let status: HoleStatus
    }

    // MARK: - Public API

    /// Score an ordered slice of paired holes.
    /// Pass the front-9 slice for the front segment, back-9 for back, all 18 for overall.
    static func score(pairs: [PairedHoleInput]) -> [PairedHoleResult] {
        pairs.map { scorePair($0) }
    }

    /// Running status from team-1's perspective.
    /// +1 per hole team 1 wins, −1 per loss, 0 for a halved hole.
    /// Pending holes are skipped entirely.
    /// Returns one cumulative value per *completed* hole (may be fewer than pairs.count).
    static func runningStatus(from results: [PairedHoleResult]) -> [Int] {
        var current = 0
        var out: [Int] = []
        for r in results {
            switch r.status {
            case .pending:   continue
            case .team1Wins: current += 1
            case .team2Wins: current -= 1
            case .halved:    break
            }
            out.append(current)
        }
        return out
    }

    /// Money delta for one completed segment from team-1's perspective.
    /// Returns +stake if team 1 won, −stake if team 2 won, 0 if halved or segment incomplete.
    static func money(status: [Int], complete: Bool, stake: Double) -> Double {
        guard complete, let last = status.last else { return 0 }
        if last > 0 { return  stake }
        if last < 0 { return -stake }
        return 0
    }

    // MARK: - Private

    private static func scorePair(_ pair: PairedHoleInput) -> PairedHoleResult {
        let r1A = playerResult(pair.team1CourseA)
        let r1B = playerResult(pair.team1CourseB)
        let r2A = playerResult(pair.team2CourseA)
        let r2B = playerResult(pair.team2CourseB)

        let team1 = teamResult(a: r1A, b: r1B)
        let team2 = teamResult(a: r2A, b: r2B)

        return PairedHoleResult(pairRank: pair.pairRank,
                                team1: team1, team2: team2,
                                status: holeStatus(team1: team1, team2: team2))
    }

    private static func playerResult(_ input: PlayerInput) -> PlayerResult {
        let s = BestBallEngine.rawStrokes(effectiveHC: input.playingHc, holeRank: input.holeHcRank)
        switch input.score {
        case .notEntered:
            return PlayerResult(score: .notEntered, strokes: s, net: nil)
        case .pickedUp:
            return PlayerResult(score: .pickedUp,   strokes: s, net: nil)
        case .gross(let g):
            return PlayerResult(score: .gross(g),   strokes: s, net: g - s)
        }
    }

    private static func teamResult(a: PlayerResult, b: PlayerResult) -> TeamResult {
        let aIsPickedUp: Bool
        let bIsPickedUp: Bool
        if case .pickedUp = a.score { aIsPickedUp = true } else { aIsPickedUp = false }
        if case .pickedUp = b.score { bIsPickedUp = true } else { bIsPickedUp = false }

        if aIsPickedUp && bIsPickedUp {
            return TeamResult(courseA: a, courseB: b, bestNet: nil,
                              countingCourse: nil, bothPickedUp: true)
        }

        // Collect available nets (.gross scores only)
        var best: (net: Int, course: PlayerCourse)?
        if let n = a.net                     { best = (n, .a) }
        if let n = b.net, n < (best?.net ?? Int.max) { best = (n, .b) }

        return TeamResult(courseA: a, courseB: b,
                          bestNet: best?.net,
                          countingCourse: best?.course,
                          bothPickedUp: false)
    }

    private static func holeStatus(team1: TeamResult, team2: TeamResult) -> HoleStatus {
        // Pending if any player hasn't entered a score yet
        for t in [team1, team2] {
            for r in [t.courseA, t.courseB] {
                if case .notEntered = r.score { return .pending }
            }
        }

        // All 4 players have .gross or .pickedUp — compute result
        switch (team1.bestNet, team2.bestNet) {
        case (nil, nil):      return .halved      // both teams have no ball
        case (nil, _):        return .team2Wins
        case (_, nil):        return .team1Wins
        case let (n1?, n2?):
            if n1 < n2 { return .team1Wins }
            if n2 < n1 { return .team2Wins }
            return .halved
        }
    }
}
