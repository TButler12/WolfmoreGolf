import Foundation

enum StablefordBaseline: String, Codable {
    case par, bogey
}

enum StablefordMode: String, Codable {
    case standard
    case modified
}

struct ModifiedStablefordTable: Codable, Equatable {
    var doubleEagleOrBetter: Int =  8
    var eagleOrBetter:       Int =  4
    var birdie:              Int =  2
    var par:                 Int =  0
    var bogey:               Int = -1
    var doubleBogeyOrWorse:  Int = -3

    init(doubleEagleOrBetter: Int = 8, eagleOrBetter: Int = 4, birdie: Int = 2,
         par: Int = 0, bogey: Int = -1, doubleBogeyOrWorse: Int = -3) {
        self.doubleEagleOrBetter = doubleEagleOrBetter
        self.eagleOrBetter       = eagleOrBetter
        self.birdie              = birdie
        self.par                 = par
        self.bogey               = bogey
        self.doubleBogeyOrWorse  = doubleBogeyOrWorse
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        doubleEagleOrBetter = (try? c.decode(Int.self, forKey: .doubleEagleOrBetter)) ?? 8
        eagleOrBetter       = (try? c.decode(Int.self, forKey: .eagleOrBetter))       ?? 4
        birdie              = (try? c.decode(Int.self, forKey: .birdie))              ?? 2
        par                 = (try? c.decode(Int.self, forKey: .par))                 ?? 0
        bogey               = (try? c.decode(Int.self, forKey: .bogey))               ?? -1
        doubleBogeyOrWorse  = (try? c.decode(Int.self, forKey: .doubleBogeyOrWorse))  ?? -3
    }
}

enum HammerStyle: String, Codable {
    case doubling  // traditional Wolf: ×2, ×4, ×8...
    case additive  // TGL style: stake grows linearly (+base each tap)
}

enum LoneWolfTeamScore: String, Codable {
    case ghostPartner
    case doubleScore
}

struct GameData: Codable {
    var holeStatsPromptMuted: Bool = false
    var scorePerHole: [[Int?]] = []
    var umbrellaMode: Bool = false
    var baseGameStake: Int = 2
    var holeCommitted: [Bool] = Array(repeating: false, count: STANDARD_HOLES)

    var nassauState: NassauState?
    var skinsState: SkinsState?
    var teamTeeSettings: TeamTeeSettings?

    // Stable UUID for history upsert — generated once per game session, nil on legacy saves
    var historyGameID: UUID? = nil

    // Supabase live match identifier (nil = local/text-based flow)
    var remoteMatchId: String? = nil
    // All remote match IDs created/joined during this game session
    var remoteMatchIds: [String] = []
    // "A" if this player created the match, "B" if they joined — determines remote_nassau_hole_scores side
    var remoteNassauSide: String? = nil
    // Per-match side map (matchId → "A"/"B"). nil on old saves; migrate from remoteNassauSide at read time.
    var remoteNassauSideMap: [String: String]? = nil
    // Per-match local player slot (matchId → seat index). nil on old saves; falls back to myPlayerIndex.
    var remoteNassauLocalSlotMap: [String: Int]? = nil
    // Stable UUIDs for each player slot — parallel to playerNames/hcPlayers/playerActivated.
    // Generated once per slot by normalizeShapes; never reset. Survives sort/reorder.
    var playerUUIDs: [UUID] = []
    // Per Best Ball match: maps player UUID string → team ("1" or "2") for local players.
    // Key = matchId, inner key = UUID.uuidString, inner value = "1" or "2"
    var remoteBestBallTeamMap: [String: [String: String]] = [:]
    // Wolf Live session ID and shareable code (nil = not broadcasting)
    var liveSessionId: String? = nil
    var liveSessionCode: String? = nil
    var liveCreatorToken: String? = nil
    var liveSessionGroupName: String? = nil
    var liveLinkedEventCode: String? = nil
    var liveEventId: String? = nil
    var liveEventCode: String? = nil
    var liveEventOrganizerToken: String? = nil

    // Tee Game (tournament group) code and group code (nil = not in a tee game)
    var tournamentCode: String? = nil
    var groupCode: String? = nil
    // Stable UUID used as match_id for all tournament hole_score rows in this group session
    var tournamentMatchId: String? = nil
    // Display metadata cached from TournamentRecord at join/create time
    var tournamentName: String? = nil
    var tournamentGameType: String? = nil      // "wolf", "skins", "stableford"
    var tournamentScoringType: String? = nil   // "gross", "net"
    var tournamentDay: Int = 1
    var tournamentIsOrganizer: Bool = false
    var tournamentIsCreator: Bool   = false
    // Tournament pot — separate from skinsState.settings.potAmount (which is the LOCAL pot).
    // Written at join/rejoin time; read by the tournament batch calc in GameViewController.
    var tournamentPotAmount: Double? = nil
    var tournamentCarryTies: Bool?   = nil
    // Optional so old saves (missing these keys) decode safely; use computed wrappers below.
    var stablefordBaselineOpt: StablefordBaseline? = nil
    var stablefordCountingPlayersOpt: Int? = nil
    var stablefordModeOpt: StablefordMode?       = nil
    var modifiedStablefordTable: ModifiedStablefordTable? = nil
    // When true, Stableford rows are co-submitted alongside the primary money format (hybrid).
    var tournamentStablefordEnabled: Bool? = nil
    // Scramble: the team name this scorer is submitting for (nil = not in a scramble tournament).
    var scrambleTeamName: String? = nil

    // NEW (optional so old saves decode safely)
    var gameTypePerHole: [GameType] = Array(repeating: .sixPointScotch, count: STANDARD_HOLES)

    var gameType: GameType?
    var hammerCountPerHole: [Int]?
    var hammerStyle: HammerStyle = .additive
    var pressStyle: HammerStyle = .doubling
    var loneWolfTeamScore: LoneWolfTeamScore? = nil
    var wolfStake: Double? = nil
    var wolfPlayerPerHole: [Int?]?
    var wolfWentAlonePerHole: [Bool]?

    // Convenience so your existing code can stay mostly unchanged
    var resolvedGameType: GameType { gameType ?? .sixPointScotch }

    // MARK: - Wolf stats per hole
    var umbieWonPerHole: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var wolfCalledPerHole: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var wolfTeamWonPerHole: [Bool] = Array(repeating: false, count: STANDARD_HOLES)

    // MARK: - Core game state
    var startHole: Int? = nil
    var course: Course = .default
    var gameName: String = "New Game"
    var popsTable: [[Int]] = []

    var pressedPushedToggleArray: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var previousPressedPushedToggleArray: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var gameHoleDollarsArray: [Double] = Array(repeating: 2.0, count: STANDARD_HOLES)

    // WOLF_MAX_PLAYERS × 18 holes; nil = no score entered yet
    var scores: [[Int?]] = Array(
        repeating: Array(repeating: nil, count: STANDARD_HOLES),
        count: WOLF_MAX_PLAYERS
    )

    // Per-player payout per hole
    var playerMoney: [[Double]] = Array(
        repeating: Array(repeating: 0, count: STANDARD_HOLES),
        count: WOLF_MAX_PLAYERS
    )

    var rosterNames: [String] = []
    var proxWinnerPerHole: [Int?] = Array(repeating: nil, count: STANDARD_HOLES)

    var pressLevel: [Int] = Array(repeating: 0, count: STANDARD_HOLES)
    var pressInitiatedHole: Int? = nil
    var pressBaseDollars: [Double] = Array(repeating: 0.0, count: STANDARD_HOLES)
    var pressBaseAmount: [Double] = Array(repeating: 0.0, count: STANDARD_HOLES)

    var rollBaseAmount: [Double] = Array(repeating: 0.0, count: STANDARD_HOLES)
    var rollApplied: [Bool] = Array(repeating: false, count: STANDARD_HOLES)

    var rerollApplied: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var rerollBaseAmount: [Double] = Array(repeating: 0.0, count: STANDARD_HOLES)

    var aloneApplied: [Bool] = Array(repeating: false, count: STANDARD_HOLES)
    var aloneBaseAmount: [Double] = Array(repeating: 0.0, count: STANDARD_HOLES)

    // Per-hole Reverse flag: multiplies final payout by -1 (winners pay, losers collect).
    var holeReversed: [Bool] = Array(repeating: false, count: STANDARD_HOLES)

    // Pure stake per hole before any hole-scoped multipliers (roll/reroll/alone/press).
    // Only written by explicit stake adjustments; never by multiplier toggles.
    var holeBaseAmount: [Double] = Array(repeating: 2.0, count: STANDARD_HOLES)

    var wolfButtonStatus: [[Bool]] = Array(
        repeating: Array(repeating: false, count: STANDARD_HOLES),
        count: 9
    )

    // Match Play fixed team assignments (optional so old saves decode safely)
    var matchPlayTeamA: [Int]? = nil
    var matchPlayTeamB: [Int]? = nil
    // Second simultaneous match (dual 1v1 within the foursome)
    var matchPlayTeamA2: [Int]? = nil
    var matchPlayTeamB2: [Int]? = nil
    // Match Play 36-hole round: plays the same 18-hole course twice back-to-back
    var matchPlay36Holes: Bool = false
    // 9-Hole Match: confined to one half of the course, starting hole determines front/back
    var isNineHoleMatchOpt: Bool? = nil
    var nineHoleStartingHoleOpt: Int? = nil

    var totalHoles: Int {
        if isNineHoleMatch  { return 9 }
        return matchPlay36Holes ? 36 : STANDARD_HOLES
    }

    /// 0-based course hole indices in playing order for a 9-hole match.
    var nineHoleSequence: [Int] {
        let start = max(1, min(STANDARD_HOLES, nineHoleStartingHole))
        let isFront = start <= 9
        let base = isFront ? 1 : 10
        return (0..<9).map { i in base + (start - base + i) % 9 - 1 }
    }

    /// Maps a 0-based match position to the 0-based course hole index for par/HC/yardage lookups.
    func courseHoleIndex(for matchHole: Int) -> Int {
        if isNineHoleMatch {
            return nineHoleSequence[safe: matchHole] ?? (matchHole % STANDARD_HOLES)
        }
        return matchHole % STANDARD_HOLES
    }

    var isDualMatch: Bool {
        guard resolvedGameType.isMatchPlay,
              let a2 = matchPlayTeamA2, let b2 = matchPlayTeamB2 else { return false }
        return !a2.isEmpty && !b2.isEmpty
    }

    var playerNames: [String] = Array(repeating: "", count: WOLF_MAX_PLAYERS)
    var hcPlayers: [Int] = Array(repeating: 0, count: WOLF_MAX_PLAYERS)
    var playerActivated: [Bool] = Array(repeating: false, count: WOLF_MAX_PLAYERS)
    // Index into course.teeSets; 0 = course default, 1+ = course.teeSets[index-1]
    var playerTeeSetIndexOpt: [Int]? = nil

    var hole: Int = 0
    var tournamentStartHole: Int = 0  // 0 = front nine (hole 1), 9 = back nine (hole 10)

    var isUmbrella: Bool = false
    var isPressOn: Bool = false
    var isRollOn: Bool = false
    var isRerollOn: Bool = false
    var isAlone: Bool = false

    var fairwayHit: [[Bool?]] = Array(
        repeating: Array(repeating: nil, count: STANDARD_HOLES),
        count: WOLF_MAX_PLAYERS
    )

    var girHit: [[Bool?]] = Array(
        repeating: Array(repeating: nil, count: STANDARD_HOLES),
        count: WOLF_MAX_PLAYERS
    )

    var puttsPerHole: [[Int?]] = Array(
        repeating: Array(repeating: nil, count: STANDARD_HOLES),
        count: WOLF_MAX_PLAYERS
    )

    // MARK: - Course passthrough
    var courseParToPass: [Int] {
        get { course.pars }
        set { course.pars = Array(newValue.prefix(STANDARD_HOLES)) }
    }

    var courseHCToPass: [Int] {
        get { course.holeHandicaps }
        set {
            let fixed = newValue.prefix(STANDARD_HOLES).map { v in
                let x = (v == 0 ? STANDARD_HOLES : v)
                return max(1, min(STANDARD_HOLES, x))
            }
            course.holeHandicaps = Array(fixed)
        }
    }

    /// Pads (or truncates) every per-hole array to match `totalHoles`.
    /// Call immediately after changing `matchPlay36Holes`.
    mutating func extendToTotalHoles() {
        let target = totalHoles
        func padHole<T>(_ arr: inout [T], fill: T) {
            if arr.count < target { arr += Array(repeating: fill, count: target - arr.count) }
            else if arr.count > target { arr = Array(arr.prefix(target)) }
        }
        let defaultStake = gameHoleDollarsArray.first ?? 2.0
        let defaultBase  = holeBaseAmount.first  ?? 2.0
        padHole(&holeCommitted,                  fill: false)
        padHole(&gameTypePerHole,                fill: GameType.sixPointScotch)
        padHole(&umbieWonPerHole,                fill: false)
        padHole(&wolfCalledPerHole,              fill: false)
        padHole(&wolfTeamWonPerHole,             fill: false)
        padHole(&pressedPushedToggleArray,       fill: false)
        padHole(&previousPressedPushedToggleArray, fill: false)
        padHole(&gameHoleDollarsArray,           fill: defaultStake)
        padHole(&proxWinnerPerHole,              fill: nil)
        padHole(&pressLevel,                     fill: 0)
        padHole(&pressBaseDollars,               fill: 0.0)
        padHole(&pressBaseAmount,                fill: 0.0)
        padHole(&rollBaseAmount,                 fill: 0.0)
        padHole(&rollApplied,                    fill: false)
        padHole(&rerollApplied,                  fill: false)
        padHole(&rerollBaseAmount,               fill: 0.0)
        padHole(&aloneApplied,                   fill: false)
        padHole(&aloneBaseAmount,                fill: 0.0)
        padHole(&holeReversed,                   fill: false)
        padHole(&holeBaseAmount,                 fill: defaultBase)
        for i in 0..<scores.count      { padHole(&scores[i],      fill: nil as Int?) }
        for i in 0..<playerMoney.count { padHole(&playerMoney[i], fill: 0.0) }
        for i in 0..<fairwayHit.count  { padHole(&fairwayHit[i],  fill: nil as Bool?) }
        for i in 0..<girHit.count      { padHole(&girHit[i],      fill: nil as Bool?) }
        for i in 0..<puttsPerHole.count { padHole(&puttsPerHole[i], fill: nil as Int?) }
        for i in 0..<wolfButtonStatus.count { padHole(&wolfButtonStatus[i], fill: false) }
    }

    mutating func normalize(holes: Int = STANDARD_HOLES) {
        if gameType == nil { gameType = .sixPointScotch }
        if hammerCountPerHole == nil { hammerCountPerHole = Array(repeating: 0, count: holes) }
        if wolfPlayerPerHole == nil { wolfPlayerPerHole = Array(repeating: nil, count: holes) }
        if wolfWentAlonePerHole == nil { wolfWentAlonePerHole = Array(repeating: false, count: holes) }

        func pad<T>(_ arr: inout [T], with value: T) {
            if arr.count < holes { arr += Array(repeating: value, count: holes - arr.count) }
            if arr.count > holes { arr = Array(arr.prefix(holes)) }
        }

        pad(&hammerCountPerHole!, with: 0)
        pad(&wolfPlayerPerHole!, with: nil as Int?)
        pad(&wolfWentAlonePerHole!, with: false)

        if skinsState == nil {
            skinsState = SkinsEngine.makeDefaultState()
        }
    }
}

extension GameData {
    /// Recomputes `gameHoleDollarsArray[h]` from the pure base × press multiplier × active hole-scoped flags.
    /// Call this after toggling rollApplied, rerollApplied, or aloneApplied on or off.
    mutating func recomputeHoleAmount(hole h: Int) {
        guard h >= 0, h < STANDARD_HOLES else { return }
        if holeBaseAmount.count != STANDARD_HOLES { holeBaseAmount = Array(repeating: 2.0, count: STANDARD_HOLES) }
        if gameHoleDollarsArray.count != STANDARD_HOLES { gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }

        var amount = holeBaseAmount[h] <= 0 ? 2.0 : holeBaseAmount[h]

        let pl = pressLevel[safe: h] ?? 0
        if pl > 0 {
            amount *= pressStyle == .additive ? Double(pl + 1) : Double(1 << pl)
        }

        if rollApplied[safe: h]   ?? false { amount *= 2.0 }
        if rerollApplied[safe: h] ?? false { amount *= 2.0 }
        if aloneApplied[safe: h]  ?? false { amount *= 2.0 }

        gameHoleDollarsArray[h] = max(1.0, (amount * 2.0).rounded() / 2.0)
    }

    func hammerMultiplier(for hole: Int) -> Double {
        let c = max(0, hammerCountPerHole?[safe: hole] ?? 0)
        switch hammerStyle {
        case .doubling: return Double(1 << c)   // 1×, 2×, 4×, 8×…
        case .additive: return Double(c + 1)    // 1×, 2×, 3×, 4×… (linear)
        }
    }
}

extension GameData {
    var stablefordBaseline: StablefordBaseline {
        get { stablefordBaselineOpt ?? .par }
        mutating set { stablefordBaselineOpt = newValue }
    }
    var stablefordCountingPlayers: Int {
        get { stablefordCountingPlayersOpt ?? 3 }
        mutating set { stablefordCountingPlayersOpt = newValue }
    }
    var stablefordMode: StablefordMode {
        get { stablefordModeOpt ?? .standard }
        mutating set { stablefordModeOpt = newValue }
    }
    var isNineHoleMatch: Bool {
        get { isNineHoleMatchOpt ?? false }
        mutating set { isNineHoleMatchOpt = newValue }
    }
    var nineHoleStartingHole: Int {
        get { nineHoleStartingHoleOpt ?? 1 }
        mutating set { nineHoleStartingHoleOpt = newValue }
    }
    var playerTeeSetIndex: [Int] {
        get { playerTeeSetIndexOpt ?? Array(repeating: 0, count: WOLF_MAX_PLAYERS) }
        mutating set { playerTeeSetIndexOpt = newValue }
    }

    /// Maximum number of players that may be activated for this game type.
    var activePlayerLimit: Int {
        resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension GameData {
    // MARK: - Forward-compatibility migration
    //
    // Swift's synthesized Decodable treats every non-optional stored property as a *required* JSON
    // key — default values in the struct body are ignored by the decoder.  Any time we add a new
    // non-optional field we must patch older saves before decoding, or the entire load fails and
    // the user loses their round.
    //
    // Rule: add an entry here whenever a non-optional property is added to GameData.
    //   * holeReversed  — added in 3.2.0 (commit 3b7e3ce); absent from all 3.1.5 saves.
    //   * gameTypePerHole — predates 3.1.5 but patched here defensively (comment in source
    //     incorrectly called it "optional").
    //
    // The function only touches keys that are absent; existing values are never modified.
    // The original bytes on disk are never written here — callers decide when to persist.
    static func migrate(_ data: Data) -> Data {
        guard var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return data
        }
        var dirty = false

        if json["holeReversed"] == nil {
            json["holeReversed"] = Array(repeating: false, count: STANDARD_HOLES)
            dirty = true
        }
        if json["gameTypePerHole"] == nil {
            json["gameTypePerHole"] = Array(repeating: "sixPointScotch", count: STANDARD_HOLES)
            dirty = true
        }

        guard dirty,
              let patched = try? JSONSerialization.data(withJSONObject: json) else { return data }
        return patched
    }

    // Par for a hole considering the player's assigned tee set (0 = course default).
    func parForHole(_ hole: Int, player: Int) -> Int {
        let idx = playerTeeSetIndex[safe: player] ?? 0
        if idx > 0, let ts = course.teeSets[safe: idx - 1], hole < ts.pars.count {
            return ts.pars[hole]
        }
        return courseParToPass[safe: hole] ?? 4
    }

    // Stroke index (1-based rank, 1 = hardest) for a hole considering the player's tee set.
    // For standard HC sets (1…n) rank == raw value.
    // For extended 9-hole sets (odd or even, e.g. 1,3,5…17) rank is the sorted position
    // within the array, so a player with 5 strokes always gets them on the 5 hardest holes.
    func hcForHole(_ hole: Int, player: Int) -> Int {
        let idx = playerTeeSetIndex[safe: player] ?? 0
        if idx > 0, let ts = course.teeSets[safe: idx - 1], hole < ts.hcs.count {
            let raw     = ts.hcs[hole]
            let context = hcContextArray(from: ts.hcs)
            return Self.hcRank(of: raw == 0 ? STANDARD_HOLES : raw, in: context)
        }
        let hcs     = courseHCToPass
        let raw     = hcs[safe: hole] ?? STANDARD_HOLES
        let context = hcContextArray(from: hcs)
        return Self.hcRank(of: raw == 0 ? STANDARD_HOLES : raw, in: context)
    }

    // In 9-hole mode, rank strokes within the 9 played holes only.
    // This prevents the GameManager-padded HC=1 fill values (holes 10-18) from
    // corrupting the rank of real HC values on the played nine.
    private func hcContextArray(from hcs: [Int]) -> [Int] {
        guard isNineHoleMatch else { return hcs }
        return nineHoleSequence.compactMap { hcs[safe: $0] }.filter { $0 > 0 }
    }

    // Converts a raw HC value to its 1-based rank within the array (1 = hardest / lowest value).
    // Returns STANDARD_HOLES as a safe fallback for missing/phantom values.
    static func hcRank(of raw: Int, in hcs: [Int]) -> Int {
        let sorted = hcs.filter { $0 > 0 }.sorted()
        return sorted.firstIndex(of: raw).map { $0 + 1 } ?? STANDARD_HOLES
    }

    // True when the player is using a non-default tee set.
    func isUsingAltTee(player: Int) -> Bool {
        (playerTeeSetIndex[safe: player] ?? 0) > 0
    }
}
