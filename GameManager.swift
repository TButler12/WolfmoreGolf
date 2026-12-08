// GameManager.swift
import Foundation

// MARK: - Notification Names
extension Notification.Name {
    static let reloadUI          = Notification.Name("ReloadUI")
    static let snapshotSaved     = Notification.Name("SnapshotSaved")
    static let gameStateDidChange = Notification.Name("GameStateDidChange")
}

// MARK: - GameManager

    
final class GameManager {
    static let shared = GameManager()
    // ...
    var canRandomizeTeams = false   // Only true right after a Reset
    var randomizeUnlocked: Bool = false   // locked by default

    private init() {
        performSlotMigrationIfNeeded()
        performTournamentToLocalMigrationIfNeeded()
    }

    // Persistence keys
    private let currentKey    = "currentGame_v1"
    private let tournamentKey = "tournamentGame_v1"
    private let migrationKey  = "slotMigration_v1"

    // In-memory model
    var currentGame: GameData?
    var hasActiveGame: Bool { return currentGame != nil }

    enum ActiveSlot { case local, tournament }
    var activeSlot: ActiveSlot = .local

    // One-time migration: if the legacy currentGame_v1 was a tournament game, copy it to
    // tournamentGame_v1 so the two-slot model starts with correct data distribution.
    private func performSlotMigrationIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }
        defer { UserDefaults.standard.set(true, forKey: migrationKey) }
        guard let raw = UserDefaults.standard.data(forKey: currentKey),
              let g = try? JSONDecoder().decode(GameData.self, from: GameData.migrate(raw)),
              g.tournamentCode != nil else { return }
        UserDefaults.standard.set(raw, forKey: tournamentKey)
    }
    
    // MARK: - Create / Load / Save
    
    /// Create a brand-new game with defaults, save, and notify once.
    func startNewGame(name: String = "New Game") {
        if let sessionId = currentGame?.liveSessionId {
            Task { try? await SupabaseService.shared.archiveWolfSession(id: sessionId) }
        }
        if let oldID = currentGame?.historyGameID {
            RoundStore.shared.deleteUncountedRows(gameID: oldID)
        }
        activeSlot = .local
        var g = baselineNewGame(named: name)
        currentGame = g
        saveCurrent()
        requestReload()
    }
    
    
    /// Save current game to UserDefaults (no notify here). Routes to the active slot.
    func saveCurrent() {
        guard let g = currentGame else { return }
        do {
            let data = try JSONEncoder().encode(g)
            let key = activeSlot == .tournament ? tournamentKey : currentKey
            UserDefaults.standard.set(data, forKey: key)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .gameStateDidChange, object: nil)
            }
        } catch {
            print("💾 Save failed:", error)
        }
    }
    
    /// Load the local slot into currentGame and set activeSlot = .local.
    @discardableResult
    func loadLastOpened(notify: Bool = true) -> Bool {
        guard let raw = UserDefaults.standard.data(forKey: currentKey) else { return false }
        do {
            var g = try JSONDecoder().decode(GameData.self, from: GameData.migrate(raw))
            normalizeShapes(&g)
            currentGame = g
            activeSlot = .local
            if notify { requestReload() }
            return true
        } catch {
            // Rescue the raw bytes before startNewGame() can overwrite this key.
            let rescueKey = currentKey + "_rescue"
            if UserDefaults.standard.data(forKey: rescueKey) == nil {
                UserDefaults.standard.set(raw, forKey: rescueKey)
            }
            print("📦 Load failed (raw bytes rescued to \(rescueKey)):", error)
            return false
        }
    }

    /// Load the tournament slot into currentGame and set activeSlot = .tournament.
    @discardableResult
    func loadTournamentSlot(notify: Bool = false) -> Bool {
        guard let raw = UserDefaults.standard.data(forKey: tournamentKey) else { return false }
        do {
            var g = try JSONDecoder().decode(GameData.self, from: GameData.migrate(raw))
            normalizeShapes(&g)
            currentGame = g
            activeSlot = .tournament
            if notify { requestReload() }
            return true
        } catch {
            let rescueKey = tournamentKey + "_rescue"
            if UserDefaults.standard.data(forKey: rescueKey) == nil {
                UserDefaults.standard.set(raw, forKey: rescueKey)
            }
            print("📦 Load tournament slot failed (raw bytes rescued to \(rescueKey)):", error)
            return false
        }
    }

    /// Local-slot game data read fresh from UserDefaults — no side-effects on currentGame/activeSlot.
    var localGameData: GameData? {
        guard let raw = UserDefaults.standard.data(forKey: currentKey),
              var g = try? JSONDecoder().decode(GameData.self, from: GameData.migrate(raw)) else { return nil }
        normalizeShapes(&g)
        return g
    }

    /// Tournament-slot game data read fresh from UserDefaults — no side-effects.
    var tournamentGameData: GameData? {
        guard let raw = UserDefaults.standard.data(forKey: tournamentKey),
              var g = try? JSONDecoder().decode(GameData.self, from: GameData.migrate(raw)) else { return nil }
        normalizeShapes(&g)
        return g
    }

    /// Remove the tournament slot entirely. Never touches currentGame_v1 or round history.
    func clearTournamentSlot() {
        UserDefaults.standard.removeObject(forKey: tournamentKey)
    }

    /// Clears all tournament fields from the current local game.
    func detachTournament() {
        guard currentGame?.tournamentCode != nil else { return }
        update { g in
            g.tournamentCode        = nil
            g.tournamentName        = nil
            g.tournamentGameType    = nil
            g.tournamentScoringType = nil
            g.tournamentDay         = 1
            g.tournamentIsOrganizer = false
            g.tournamentIsCreator   = false
            g.tournamentMatchId     = nil
            g.groupCode             = nil
            g.tournamentPotAmount   = nil
            g.tournamentCarryTies   = nil
            g.tournamentStablefordEnabled = nil
        }
        saveCurrent()
        NotificationCenter.default.post(name: .reloadUI, object: nil)
    }

    /// One-time migration from the old two-slot model to the new single-slot model.
    /// If a tournament slot exists with a tournament code, either moves it to the local slot
    /// (if local is empty) or saves it to Restore (if local already has a round).
    func performTournamentToLocalMigrationIfNeeded() {
        let key = "tournamentToLocalMigration_v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        defer { UserDefaults.standard.set(true, forKey: key) }

        // Only migrate if tournament slot exists and has a tournament code
        guard let tData = UserDefaults.standard.data(forKey: tournamentKey),
              let tGame = try? JSONDecoder().decode(GameData.self, from: GameData.migrate(tData)),
              tGame.tournamentCode != nil else { return }

        let localHasRound = UserDefaults.standard.data(forKey: currentKey)
            .flatMap { try? JSONDecoder().decode(GameData.self, from: GameData.migrate($0)) } != nil

        if localHasRound {
            // Only save to Restore if the tournament game has actual progress; otherwise discard silently.
            if tGame.holeCommitted.contains(true) {
                ResetSnapshotStore.shared.save(tGame)
            }
        } else {
            // Local slot empty — move tournament game into local slot
            UserDefaults.standard.set(tData, forKey: currentKey)
        }
        UserDefaults.standard.removeObject(forKey: tournamentKey)
    }

    /// Mutate and re-persist the tournament slot without touching activeSlot or currentGame.
    /// Safe to call from background tasks — never disrupts an in-progress local round.
    func patchTournamentSlot(_ mutate: (inout GameData) -> Void) {
        guard let raw = UserDefaults.standard.data(forKey: tournamentKey),
              var g = try? JSONDecoder().decode(GameData.self, from: GameData.migrate(raw)) else { return }
        mutate(&g)
        if let newData = try? JSONEncoder().encode(g) {
            UserDefaults.standard.set(newData, forKey: tournamentKey)
        }
    }
    
    // MARK: - Mutations
    
    /// For typing/continuous edits. No save, no notify.
    func updateDuringEditing(_ mutate: (inout GameData) -> Void) {
        guard var g = currentGame else { return }
        mutate(&g)
        currentGame = g
    }
    
    /// Persist immediately (no auto-reload). Call requestReload() yourself if needed.
    func update(_ mutate: (inout GameData) -> Void) {
        guard var g = currentGame else { return }
        mutate(&g)
        currentGame = g
        saveCurrent()
    }
    
    /// Mutate, save, then repaint once.
    func updateAndReload(_ mutate: (inout GameData) -> Void) {
        update(mutate)
        requestReload()
    }
    
    // MARK: - Course Application

    /// Apply a course profile to the current game, handling 9-hole vs 18-hole layout.
    /// Call after the user has confirmed Play 9 or Play 18 (twice around).
    func applyCourse(_ picked: CourseProfile, playAsEighteen: Bool) {
        if picked.isNineHole {
            let nineP = Array(picked.pars.prefix(9))
            let nineH = Array(picked.hcs.prefix(9))
            if playAsEighteen {
                let (pars18, hcs18) = CourseProfile.expandToEighteen(pars: nineP, hcs: nineH)
                update { g in
                    g.isNineHoleMatch      = false
                    g.course.pars          = pars18
                    g.course.holeHandicaps = hcs18
                    g.course.name          = picked.name
                    g.course.id            = picked.id
                    g.course.teeSets       = []
                    for i in g.playerTeeSetIndex.indices { g.playerTeeSetIndex[i] = 0 }
                }
            } else {
                update { g in
                    g.isNineHoleMatch      = true
                    g.nineHoleStartingHole = 1
                    g.course.pars          = nineP
                    g.course.holeHandicaps = nineH
                    g.course.name          = picked.name
                    g.course.id            = picked.id
                    g.course.teeSets       = picked.teeSets ?? []
                    let setCount = g.course.teeSets.count
                    for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                        g.playerTeeSetIndex[i] = 0
                    }
                }
            }
        } else {
            update { g in
                g.isNineHoleMatch      = false
                g.course.pars          = Array(picked.pars.prefix(STANDARD_HOLES))
                g.course.holeHandicaps = Array(picked.hcs.prefix(STANDARD_HOLES))
                g.course.name          = picked.name
                g.course.id            = picked.id
                g.course.teeSets       = picked.teeSets ?? []
                let setCount = g.course.teeSets.count
                for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                    g.playerTeeSetIndex[i] = 0
                }
            }
        }
        CourseLibrary.shared.selectedCourseID = picked.id
    }

    // MARK: - Round Reset (keep course & roster)
    
    /// Start a fresh round but keep: course (pars/HC), roster (names/HC/active), rosterNames.
    func resetForNewRoundPreservingCourseAndRoster() {
        guard let old = currentGame else { return }
        if let sessionId = old.liveSessionId {
            Task { try? await SupabaseService.shared.archiveWolfSession(id: sessionId) }
        }
        if let oldID = old.historyGameID {
            RoundStore.shared.deleteUncountedRows(gameID: oldID)
        }

        let keepCoursePar   = old.courseParToPass
        let keepCourseHC    = old.courseHCToPass
        let keepCourse      = old.course
        let keepNames       = old.playerNames
        let keepHCs         = old.hcPlayers
        let keepActives     = old.playerActivated
        let keepRosterList  = old.rosterNames
        let keepTeeSetIndex = old.playerTeeSetIndexOpt
        var fresh = baselineNewGame(named: old.gameName)
        fresh.course             = keepCourse
        fresh.courseParToPass    = keepCoursePar
        fresh.courseHCToPass     = keepCourseHC
        fresh.playerNames        = keepNames
        fresh.hcPlayers          = keepHCs
        fresh.playerActivated    = keepActives
        fresh.rosterNames        = keepRosterList
        fresh.playerTeeSetIndexOpt = keepTeeSetIndex

        // Carry base stake forward so the new round starts at the same stake the user configured.
        fresh.baseGameStake = old.baseGameStake
        let inheritedStake = Double(old.baseGameStake)
        fresh.gameHoleDollarsArray = Array(repeating: inheritedStake, count: STANDARD_HOLES)
        fresh.holeBaseAmount       = Array(repeating: inheritedStake, count: STANDARD_HOLES)
        // Preserve tournament linkage when scorer is mid-tournament (multi-day support).
        if let code = old.tournamentCode {
            fresh.tournamentCode        = code
            fresh.tournamentName        = old.tournamentName
            fresh.tournamentGameType    = old.tournamentGameType
            fresh.tournamentScoringType = old.tournamentScoringType
            fresh.tournamentDay         = old.tournamentDay
            fresh.tournamentIsOrganizer = old.tournamentIsOrganizer
            fresh.tournamentIsCreator   = old.tournamentIsCreator
            fresh.groupCode             = old.groupCode
            fresh.tournamentMatchId     = old.tournamentMatchId
            fresh.tournamentPotAmount          = old.tournamentPotAmount
            fresh.tournamentCarryTies          = old.tournamentCarryTies
            fresh.tournamentStablefordEnabled  = old.tournamentStablefordEnabled
            fresh.stablefordBaselineOpt        = old.stablefordBaselineOpt
            fresh.stablefordCountingPlayersOpt = old.stablefordCountingPlayersOpt
            // Preserve organizer-set game type and wolf styles so scorers keep the
            // tournament's configured variant across multi-round resets.
            fresh.gameType    = old.gameType
            fresh.pressStyle  = old.pressStyle
            fresh.hammerStyle = old.hammerStyle
            fresh.wolfStake   = old.wolfStake
            fresh.gameHoleDollarsArray = old.gameHoleDollarsArray
        }
        // If you want to keep the existing per-hole stakes, uncomment:
        // fresh.gameHoleDollarsArray = old.gameHoleDollarsArray
        activeSlot = .local
        currentGame = fresh
        saveCurrent()
        requestReload()
    }
    
    // MARK: - Roster helper
    
    /// Add a name to the persisted roster if not already present (case-insensitive).
    func addNameToRoster(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        update { g in
            let exists = g.rosterNames.contains { $0.compare(name, options: .caseInsensitive) == .orderedSame }
            if !exists { g.rosterNames.append(name) }
        }
    }
    
    // MARK: - Notify
    
    /// Explicitly tell the UI to repaint (main thread).
    func requestReload() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .reloadUI, object: nil)
        }
    }
    
    // MARK: - Bootstrap helpers
    
    /// If `currentGame` exists, normalize shapes and save.
    func normalizeCurrentIfNeeded() {
        guard var g = currentGame else { return }
        normalizeShapes(&g)
        currentGame = g
        saveCurrent()
    }
    
    
    func resetCurrentGame(keepCourse: Bool = true, defaultBet: Double = 2.0) {
        guard var g = currentGame else { return }
        
        // Preserve course-related values
        let savedCourse = g.course
        let savedPars   = g.courseParToPass
        let savedHCs    = g.courseHCToPass
        
        // Round-only reset
        g.hole = 0
        g.scores               = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        g.playerMoney          = Array(repeating: Array(repeating: 0.0, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        g.rollApplied          = Array(repeating: false, count: STANDARD_HOLES)
        g.rerollApplied        = Array(repeating: false, count: STANDARD_HOLES)
        g.rerollBaseAmount     = Array(repeating: 0.0, count: STANDARD_HOLES)
        g.aloneApplied         = Array(repeating: false, count: STANDARD_HOLES)
        g.pressLevel           = Array(repeating: 0, count: STANDARD_HOLES)
        g.pressInitiatedHole   = nil
        g.proxWinnerPerHole    = Array(repeating: nil, count: STANDARD_HOLES)
        g.wolfButtonStatus     = Array(repeating: Array(repeating: false, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        g.gameHoleDollarsArray = Array(repeating: defaultBet, count: STANDARD_HOLES)
        g.holeBaseAmount       = Array(repeating: defaultBet, count: STANDARD_HOLES)

        // ✅ NEW: Wolf/Hammer state reset (safe defaults)
        g.hammerCountPerHole   = Array(repeating: 0, count: STANDARD_HOLES)
        g.wolfPlayerPerHole    = Array(repeating: nil, count: STANDARD_HOLES)
        g.wolfWentAlonePerHole = Array(repeating: false, count: STANDARD_HOLES)
        
        if keepCourse {
            g.course          = savedCourse
            g.courseParToPass = savedPars
            g.courseHCToPass  = savedHCs
        }
        activeSlot = .local
        currentGame = g
        saveCurrent()
        NotificationCenter.default.post(name: .reloadUI, object: nil)
    }
    
    
    // MARK: - Private builders / normalizers
    
    /// Build a fresh game with all arrays sized and defaults filled.
    private func baselineNewGame(named name: String) -> GameData {
        var g = GameData()
        
        // Game type default (keeps  current behavior)
        g.gameType = .sixPointScotch
        
        // Hammer/Wolf storage
        g.hammerCountPerHole   = Array(repeating: 0,   count: STANDARD_HOLES)
        g.wolfPlayerPerHole    = Array(repeating: nil, count: STANDARD_HOLES)
        g.wolfWentAlonePerHole = Array(repeating: false, count: STANDARD_HOLES)
        
        g.gameName = name
        g.hole = 0
        
        // Seats
        g.playerNames     = Array(repeating: "",    count: WOLF_MAX_PLAYERS)
        g.hcPlayers       = Array(repeating: 0,     count: WOLF_MAX_PLAYERS)
        g.playerActivated = Array(repeating: false, count: WOLF_MAX_PLAYERS)

        // Course (18)
        // g.courseParToPass = Array(repeating: 4, count: STANDARD_HOLES)
        // g.courseHCToPass  = Array(1...STANDARD_HOLES)

        // Stakes per hole
        g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES)

        // Wolf buttons (WOLF_MAX_PLAYERS×18) & Prox (seat 0…n or nil)
        g.wolfButtonStatus  = Array(repeating: Array(repeating: false, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        g.proxWinnerPerHole = Array(repeating: nil, count: STANDARD_HOLES)

        // Scores & per-player payouts (WOLF_MAX_PLAYERS×18)
        g.scores      = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        g.playerMoney = Array(repeating: Array(repeating: 0,   count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
        
        // Press / previous press flags
        g.pressedPushedToggleArray         = Array(repeating: false, count: STANDARD_HOLES)
        g.previousPressedPushedToggleArray = Array(repeating: false, count: STANDARD_HOLES)
        
        // Stable ID used to upsert history records for this game session
        g.historyGameID = UUID()

        // Roster picker list
        g.rosterNames = []
        
        // Nassau defaults
        g.nassauState = NassauEngine.makeDefaultState(
            playerNames: g.playerNames,
            activeFlags: g.playerActivated
        )
        
        return g
    }
    
    /// Ensure an old save has all fields with correct sizes/defaults.
    private func normalizeShapes(_ g: inout GameData) {
        g.normalize()   // handles gameType + hammer/wolf arrays

        let h = g.totalHoles  // 18 for normal rounds, 36 for match play 36-hole

        // Seats — pad up to WOLF_MAX_PLAYERS; never truncate below (old saves have fewer)
        if g.playerNames.count < WOLF_MAX_PLAYERS     { g.playerNames     = pad(g.playerNames,     to: WOLF_MAX_PLAYERS, fill: "") }
        if g.hcPlayers.count < WOLF_MAX_PLAYERS       { g.hcPlayers       = pad(g.hcPlayers,       to: WOLF_MAX_PLAYERS, fill: 0) }
        if g.playerActivated.count < WOLF_MAX_PLAYERS { g.playerActivated = pad(g.playerActivated, to: WOLF_MAX_PLAYERS, fill: false) }
        while g.playerUUIDs.count < WOLF_MAX_PLAYERS  { g.playerUUIDs.append(UUID()) }

        // Course data always stays at STANDARD_HOLES (18-hole course repeated for 36-hole rounds)
        if g.courseParToPass.count != STANDARD_HOLES { g.courseParToPass = pad(g.courseParToPass, to: STANDARD_HOLES, fill: 4) }
        if g.courseHCToPass.count  != STANDARD_HOLES { g.courseHCToPass  = pad(g.courseHCToPass,  to: STANDARD_HOLES, fill: 1) }

        // Per-hole arrays use g.totalHoles so 36-hole saves survive a reload
        if g.gameHoleDollarsArray.count != h {
            let baseStake = Double(g.baseGameStake)
            g.gameHoleDollarsArray = pad(g.gameHoleDollarsArray, to: h, fill: baseStake)
        }
        // Expand wolfButtonStatus to WOLF_MAX_PLAYERS rows without losing existing state;
        // reset entirely only when the hole count changes.
        if g.wolfButtonStatus.first?.count != h {
            g.wolfButtonStatus = Array(repeating: Array(repeating: false, count: h), count: WOLF_MAX_PLAYERS)
        } else if g.wolfButtonStatus.count < WOLF_MAX_PLAYERS {
            let empty = Array(repeating: false, count: h)
            while g.wolfButtonStatus.count < WOLF_MAX_PLAYERS { g.wolfButtonStatus.append(empty) }
        }
        if g.proxWinnerPerHole.count != h {
            g.proxWinnerPerHole = Array(repeating: nil, count: h)
        }
        // Expand scores/playerMoney to WOLF_MAX_PLAYERS rows; pad each row to h holes.
        while g.scores.count < WOLF_MAX_PLAYERS {
            g.scores.append(Array(repeating: nil, count: h))
        }
        for i in 0..<g.scores.count { if g.scores[i].count != h { g.scores[i] = pad(g.scores[i], to: h, fill: nil) } }

        while g.playerMoney.count < WOLF_MAX_PLAYERS {
            g.playerMoney.append(Array(repeating: 0.0, count: h))
        }
        for i in 0..<g.playerMoney.count { if g.playerMoney[i].count != h { g.playerMoney[i] = pad(g.playerMoney[i], to: h, fill: 0.0) } }
        if g.pressedPushedToggleArray.count != h {
            g.pressedPushedToggleArray = pad(g.pressedPushedToggleArray, to: h, fill: false)
        }
        if g.previousPressedPushedToggleArray.count != h {
            g.previousPressedPushedToggleArray = pad(g.previousPressedPushedToggleArray, to: h, fill: false)
        }

        // Ensure holeBaseAmount is sized correctly and not stale.
        // For any hole with no active multipliers, the pure base equals what's displayed in
        // gameHoleDollarsArray. Old saves defaulted holeBaseAmount to 2.0 regardless of
        // baseGameStake, so sync it here on every load to keep recomputeHoleAmount correct.
        if g.holeBaseAmount.count != h {
            g.holeBaseAmount = pad(g.holeBaseAmount, to: h, fill: Double(g.baseGameStake))
        }
        for i in 0..<h {
            let noMultipliers = !(g.rollApplied[safe: i] ?? false)
                             && !(g.rerollApplied[safe: i] ?? false)
                             && !(g.aloneApplied[safe: i] ?? false)
                             && (g.pressLevel[safe: i] ?? 0) == 0
            if noMultipliers, let displayed = g.gameHoleDollarsArray[safe: i], displayed > 0 {
                g.holeBaseAmount[i] = displayed
            }
        }

        // Roster list ok even if empty
        if g.rosterNames.isEmpty { g.rosterNames = [] }

        // Ensure legacy saves get a stable history ID
        if g.historyGameID == nil { g.historyGameID = UUID() }

        // Clamp current hole to valid range
        g.hole = max(0, min(h - 1, g.hole))
    }
    
    
    private func pad<T>(_ a: [T], to n: Int, fill: T) -> [T] {
        a.count >= n ? Array(a.prefix(n)) : a + Array(repeating: fill, count: n - a.count)
    }
    
    
    
    func saveCurrentRoundAsLastRound() {
        guard let g = currentGame else { return }
        
        let profileName = (ProfileStore.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let playerName = profileName.isEmpty ? (g.playerNames.first ?? "Player") : profileName
        
        let myIndex = g.playerNames.firstIndex {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(playerName) == .orderedSame
        } ?? 0
        
        let scores: [Int?] = myIndex < g.scores.count
        ? Array(g.scores[myIndex].prefix(STANDARD_HOLES))
        : Array(repeating: nil, count: STANDARD_HOLES)
        
        let pars = Array(g.course.pars.prefix(STANDARD_HOLES))
        
        let fairways: [Bool?] = myIndex < g.fairwayHit.count
        ? Array(g.fairwayHit[myIndex].prefix(STANDARD_HOLES))
        : Array(repeating: nil, count: STANDARD_HOLES)
        
        let girs: [Bool?] = myIndex < g.girHit.count
        ? Array(g.girHit[myIndex].prefix(STANDARD_HOLES))
        : Array(repeating: nil, count: STANDARD_HOLES)
        
        let putts: [Int?] = myIndex < g.puttsPerHole.count
        ? Array(g.puttsPerHole[myIndex].prefix(STANDARD_HOLES))
        : Array(repeating: nil, count: STANDARD_HOLES)
        
        let totalScore = scores.compactMap { $0 }.reduce(0, +)
        let totalPutts = putts.compactMap { $0 }.reduce(0, +)
        let fairwaysHitCount = fairways.compactMap { $0 }.filter { $0 }.count
        let girCount = girs.compactMap { $0 }.filter { $0 }.count
        
        let completed = CompletedRound(
            date: Date(),
            courseName: g.course.name,
            playerName: playerName,
            holeScores: scores,
            pars: pars,
            fairwaysHit: fairways,
            girs: girs,
            putts: putts,
            totalScore: totalScore,
            totalPutts: totalPutts,
            fairwaysHitCount: fairwaysHitCount,
            girCount: girCount
        )
        
        RoundHistoryStore.shared.saveLastRound(completed)
    }
}


extension GameManager {

    /// For the current game, pre-fill every hole for each ACTIVE player with the
    /// course par as their score, but only if that score is currently nil.
    /// (We never overwrite scores that are already set.)
    func seedScoresWithParsForActivePlayers() {
        // Work on a mutable copy of the game
        guard var game = self.currentGame else { return }

        // Use totalHoles so 36-hole match play rounds seed all 36 holes.
        let holeCount = game.totalHoles
        let pars = game.courseParToPass
        guard holeCount > 0, !pars.isEmpty else { return }

        // Seats visible on the Game screen
        let seatsRange = 0 ..< min(WOLF_MAX_PLAYERS,
                                   min(game.playerNames.count,
                                       game.playerActivated.count))

        // Ensure scores is shaped as [player][hole] and has a row per seat
        if game.scores.count < seatsRange.endIndex {
            for _ in game.scores.count ..< seatsRange.endIndex {
                game.scores.append(Array(repeating: nil, count: holeCount))
            }
        }

        // Fill nil scores with par for every active player, every hole.
        // For 36-hole rounds, holes 18-35 replay the same course, so wrap the par index.
        for seat in seatsRange where game.playerActivated[seat] {

            // Make sure this player’s row has a slot for each hole
            if game.scores[seat].count < holeCount {
                game.scores[seat] += Array(
                    repeating: nil,
                    count: holeCount - game.scores[seat].count
                )
            }

            for hole in 0..<holeCount {
                if game.scores[seat][hole] == nil {
                    game.scores[seat][hole] = game.parForHole(hole % STANDARD_HOLES, player: seat)
                }
            }
        }

        // Write back to the singleton
        self.currentGame = game
    }
}
extension GameManager {

    /// True if the local slot has a saved game (does not consider the tournament slot).
    var hasSavedGame: Bool {
        return UserDefaults.standard.data(forKey: currentKey) != nil
    }
}
