// SupabaseService.swift
import Foundation
import Supabase

final class SupabaseService {
    static let shared = SupabaseService()

    let client: SupabaseClient
    private var holeScoreChannels: [String: RealtimeChannelV2] = [:]
    private var wolfSessionChannels: [String: RealtimeChannelV2] = [:]
    private var wolfEventChannels: [String: RealtimeChannelV2] = [:]

    private init() {
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        client = SupabaseClient(
            supabaseURL: SUPABASE_URL,
            supabaseKey: SUPABASE_ANON_KEY,
            options: .init(global: .init(headers: [
                "x-device-id":    DeviceID.id,
                "x-app-version":  buildNumber
            ]))
        )
        #if DEBUG
        print("DEBUG supabase URL: \(SUPABASE_URL)")
        #endif
    }

    // MARK: - Match creation
    // Chain .select().single() after .insert() and annotate the response
    // type so the compiler picks execute<T: Decodable> over execute<Void>.
    func createMatch(
        courseA: String,
        courseB: String,
        stake: Double,
        pressMode: NassauPressMode,
        trigger: Int,
        games: [String],
        playerName: String,
        parsA: [Int] = [],
        hcsA: [Int] = [],
        hostHc: Int = 0
    ) async throws -> MatchRecord {
        let code = generateCode()
        let nassau = GameManager.shared.currentGame?.nassauState
        let playerIncluded = nassau?.playerIncluded ?? Array(repeating: true, count: MAX_PLAYERS)

        var payload: [String: AnyJSON] = [
            "code":             AnyJSON.string(code),
            "course_a":         AnyJSON.string(courseA),
            "course_b":         AnyJSON.string(courseB),
            "stake":            AnyJSON.double(stake),
            "games":            AnyJSON.array(games.map { .string($0) }),
            "status":           AnyJSON.string("active"),
            "press_mode":       AnyJSON.string(pressMode.rawValue),
            "trigger":          AnyJSON.integer(trigger),
            "player_included":  AnyJSON.array(playerIncluded.map { .bool($0) }),
            "host_name":        AnyJSON.string(playerName)
        ]
        if !parsA.isEmpty { payload["pars_a"]  = .array(parsA.map  { .integer($0) }) }
        if !hcsA.isEmpty  { payload["hcs_a"]   = .array(hcsA.map   { .integer($0) }) }
        if hostHc > 0     { payload["host_hc"] = .integer(hostHc) }

        let response: PostgrestResponse<MatchRecord> = try await client
            .from("matches")
            .insert(payload)
            .select()
            .single()
            .execute()
        return response.value
    }

    // MARK: - Fetch match (read-only preview, no side effects)
    func fetchMatch(code: String) async throws -> MatchRecord {
        let response: PostgrestResponse<[MatchRecord]> = try await client
            .from("matches")
            .select()
            .eq("code", value: code.uppercased())
            .neq("status", value: "finished")
            .neq("status", value: "cancelled")
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
        guard let match = response.value.first else {
            throw NSError(domain: "WolfmoreGolf", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Could not find match."])
        }
        let knownPairingTags = Set(["pairing_v2"])
        let unknownPairingTags = (match.games ?? []).filter { $0.hasPrefix("pairing_") && !knownPairingTags.contains($0) }
        if !unknownPairingTags.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 426,
                          userInfo: [NSLocalizedDescriptionKey: "Update WolfMore to join this match."])
        }
        let knownPressTags = Set(["press_v2"])
        let unknownPressTags = (match.games ?? []).filter { $0.hasPrefix("press_") && !knownPressTags.contains($0) }
        if !unknownPressTags.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 426,
                          userInfo: [NSLocalizedDescriptionKey: "Update WolfMore to join this match."])
        }
        let knownBestBallTags = Set(["best_ball_v1"])
        let unknownBestBallTags = (match.games ?? []).filter { $0.hasPrefix("best_ball_") && !knownBestBallTags.contains($0) }
        if !unknownBestBallTags.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 426,
                          userInfo: [NSLocalizedDescriptionKey: "Update WolfMore to join this match."])
        }
        return match
    }

    // MARK: - Join match (applies host's Nassau settings to local state)
    func joinMatch(code: String, courseB: String = "", playerName: String = "",
                   parsB: [Int] = [], hcsB: [Int] = [], joinerHc: Int = 0) async throws -> MatchRecord {
        let response: PostgrestResponse<[MatchRecord]> = try await client
            .from("matches")
            .select()
            .eq("code", value: code.uppercased())
            .neq("status", value: "finished")
            .neq("status", value: "cancelled")
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
        guard let match = response.value.first else {
            throw NSError(domain: "WolfmoreGolf", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Could not find match."])
        }

        // Block if this match uses a pairing or press format this app version doesn't understand.
        let knownPairingTags = Set(["pairing_v2"])
        let unknownPairingTags = (match.games ?? []).filter { $0.hasPrefix("pairing_") && !knownPairingTags.contains($0) }
        if !unknownPairingTags.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 426,
                          userInfo: [NSLocalizedDescriptionKey: "Update WolfMore to join this match."])
        }
        let knownPressTags = Set(["press_v2"])
        let unknownPressTags = (match.games ?? []).filter { $0.hasPrefix("press_") && !knownPressTags.contains($0) }
        if !unknownPressTags.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 426,
                          userInfo: [NSLocalizedDescriptionKey: "Update WolfMore to join this match."])
        }
        if match.games?.contains("best_ball_v1") == true {
            throw NSError(domain: "WolfmoreGolf", code: 400,
                          userInfo: [NSLocalizedDescriptionKey: "This is a Best Ball match. Use \"Join Best Ball\" to join."])
        }

        let currentOpponents = match.opponentNames ?? []
        let myName = playerName.isEmpty ? (ProfileStore.name ?? "") : playerName
        let isRejoin = !myName.isEmpty &&
            currentOpponents.contains(where: { $0.lowercased() == myName.lowercased() })

        if !isRejoin {
            if currentOpponents.count >= 1 {
                throw NSError(domain: "WolfmoreGolf", code: 400,
                              userInfo: [NSLocalizedDescriptionKey: "This match is already in progress. Ask your opponent to start a new match."])
            }

            // Append joiner to opponent_names; record joiner's course for same-course detection.
            let newOpponents = currentOpponents + [myName]
            var updateFields: [String: AnyJSON] = [
                "opponent_name":  AnyJSON.string(myName),
                "opponent_names": AnyJSON.array(newOpponents.map { .string($0) })
            ]
            if !courseB.isEmpty { updateFields["course_b"] = AnyJSON.string(courseB) }
            if !parsB.isEmpty   { updateFields["pars_b"]   = .array(parsB.map  { .integer($0) }) }
            if !hcsB.isEmpty    { updateFields["hcs_b"]    = .array(hcsB.map   { .integer($0) }) }
            if joinerHc > 0     { updateFields["joiner_hc"] = .integer(joinerHc) }
            // Signal press_v2 capability so the DB trigger allows the join.
            if match.games?.contains("press_v2") == true {
                updateFields["joiner_capability"] = AnyJSON.string("press_v2")
            }

            // For v2 matches always include the pairing column in this same update.
            // The server trigger uses NEW.pairing IS NOT NULL as the v2-awareness signal:
            //   - New clients always write a non-null value (real pairs or [] for same-course).
            //   - Old clients (≤3.0.7) never include pairing → NEW.pairing stays NULL → blocked.
            if match.games?.contains("pairing_v2") == true {
                let effectiveCourseB = courseB.isEmpty ? (match.courseB ?? "") : courseB
                let computed: [[Int]]?
                if let pA = match.parsA, let hA = match.hcsA, !parsB.isEmpty, !hcsB.isEmpty,
                   !pA.isEmpty && !hA.isEmpty {
                    computed = RemoteNassauPairing.computePairingFromArrays(parsA: pA, hcsA: hA, parsB: parsB, hcsB: hcsB)
                } else if let aName = match.courseA, !aName.isEmpty, !effectiveCourseB.isEmpty {
                    computed = RemoteNassauPairing.computeStoredPairing(courseAName: aName, courseBName: effectiveCourseB)
                } else {
                    computed = nil
                }
                // [] is the same-course / unresolvable sentinel; IS NOT NULL, so trigger allows it.
                updateFields["pairing"] = .array((computed ?? []).map { .array($0.map { .integer($0) }) })
            }

            try await client
                .from("matches")
                .update(updateFields)
                .eq("id", value: match.id)
                .execute()
        }

        GameManager.shared.update { g in
            var state = g.nassauState ?? NassauState()
            if let stake   = match.stake                                         { state.settings.baseStake = stake }
            if let pm      = match.pressMode, let mode = NassauPressMode(rawValue: pm) {
                // Manual is not supported in remote Nassau; treat as auto.
                state.settings.pressMode = mode == .manual ? .auto : mode
            }
            if let trigger = match.trigger                                        { state.settings.autoPressTriggerDown = trigger }
            if let included = match.playerIncluded                               { state.playerIncluded = included }
            g.nassauState = state
        }

        // Rejoin path: store pairing if it was never written or was stored empty (e.g. first join was
        // an old client, or courses weren't in the library at join time).
        if isRejoin, match.games?.contains("pairing_v2") == true,
           match.pairing == nil || match.pairing?.isEmpty == true {
            let effectiveCourseB = courseB.isEmpty ? (match.courseB ?? "") : courseB
            if !parsB.isEmpty, !hcsB.isEmpty,
               let pA = match.parsA, let hA = match.hcsA, !pA.isEmpty, !hA.isEmpty {
                try? await storeMatchPairing(id: match.id,
                    pairing: RemoteNassauPairing.computePairingFromArrays(parsA: pA, hcsA: hA, parsB: parsB, hcsB: hcsB))
            } else {
                let effectiveCourseB2 = effectiveCourseB
                if let aName = match.courseA, !aName.isEmpty, !effectiveCourseB2.isEmpty,
                   let stored = RemoteNassauPairing.computeStoredPairing(courseAName: aName, courseBName: effectiveCourseB2) {
                    try? await storeMatchPairing(id: match.id, pairing: stored)
                }
            }
        }

        return match
    }

    // MARK: - Store pairing in match record
    func storeMatchPairing(id: String, pairing: [[Int]]) async throws {
        struct Payload: Encodable { let pairing: [[Int]] }
        try await client
            .from("matches")
            .update(Payload(pairing: pairing))
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Remote Best Ball match creation
    func createBestBallMatch(
        courseA:    String,
        stake:      Double,
        allowance:  Double,
        players:    [BestBallPlayer],
        hostName:   String,
        extraTags:  [String] = [],
        parsA:      [Int]? = nil,
        hcsA:       [Int]? = nil
    ) async throws -> MatchRecord {
        struct Insert: Encodable {
            let code, course_a, course_b, status, press_mode, host_name: String
            let stake, hc_allowance: Double
            let trigger: Int
            let games: [String]
            let players: [BestBallPlayer]
            let player_included: [Bool]
            let pars_a: [Int]?
            let hcs_a:  [Int]?
        }
        let row = Insert(
            code:            generateCode(),
            course_a:        courseA,
            course_b:        "",
            status:          "active",
            press_mode:      "off",
            host_name:       hostName,
            stake:           stake,
            hc_allowance:    allowance,
            trigger:         0,
            games:           ["best_ball_v1", "pairing_v2"] + extraTags,
            players:         players,
            player_included: Array(repeating: true, count: MAX_PLAYERS),
            pars_a:          parsA?.isEmpty == false ? parsA : nil,
            hcs_a:           hcsA?.isEmpty  == false ? hcsA  : nil
        )
        let response: PostgrestResponse<MatchRecord> = try await client
            .from("matches")
            .insert(row)
            .select()
            .single()
            .execute()
        return response.value
    }

    // MARK: - Remote Best Ball match join
    func joinBestBallMatch(
        code:     String,
        courseB:  String,
        players:  [BestBallPlayer],   // side "B" players
        parsB:    [Int]? = nil,
        hcsB:     [Int]? = nil
    ) async throws -> MatchRecord {
        let response: PostgrestResponse<[MatchRecord]> = try await client
            .from("matches")
            .select()
            .eq("code", value: code.uppercased())
            .neq("status", value: "finished")
            .neq("status", value: "cancelled")
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
        guard let match = response.value.first else {
            throw NSError(domain: "WolfmoreGolf", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Could not find match."])
        }
        guard match.games?.contains("best_ball_v1") == true else {
            throw NSError(domain: "WolfmoreGolf", code: 400,
                          userInfo: [NSLocalizedDescriptionKey: "This is not a Best Ball match."])
        }

        let existingPlayers = match.players ?? []
        let isRejoin = players.allSatisfy { p in
            existingPlayers.contains { $0.side == p.side && $0.team == p.team && $0.name == p.name }
        }

        if !isRejoin {
            let sideB = existingPlayers.filter { $0.side == "B" }
            if !sideB.isEmpty {
                throw NSError(domain: "WolfmoreGolf", code: 400,
                              userInfo: [NSLocalizedDescriptionKey: "This match is already in progress."])
            }

            let allPlayers = existingPlayers + players
            let pairing: [[Int]]
            if let pA = match.parsA, let hA = match.hcsA, let pB = parsB, let hB = hcsB,
               !pA.isEmpty && !hA.isEmpty && !pB.isEmpty && !hB.isEmpty {
                pairing = RemoteNassauPairing.computePairingFromArrays(parsA: pA, hcsA: hA, parsB: pB, hcsB: hB)
            } else {
                let aName = match.courseA ?? ""
                if !aName.isEmpty, !courseB.isEmpty,
                   let p = RemoteNassauPairing.computeStoredPairing(courseAName: aName, courseBName: courseB) {
                    pairing = p
                } else {
                    pairing = []
                }
            }

            struct JoinUpdate: Encodable {
                let course_b: String
                let players: [BestBallPlayer]
                let pairing: [[Int]]
                let opponent_name: String
                let opponent_names: [String]
                let pars_b: [Int]?
                let hcs_b:  [Int]?
            }
            let team1Joiner = players.first(where: { $0.team == "1" })?.name ?? ""
            let update = JoinUpdate(
                course_b:       courseB,
                players:        allPlayers,
                pairing:        pairing,
                opponent_name:  team1Joiner,
                opponent_names: (match.opponentNames ?? []) + [team1Joiner],
                pars_b:         parsB?.isEmpty == false ? parsB : nil,
                hcs_b:          hcsB?.isEmpty  == false ? hcsB  : nil
            )
            try await client
                .from("matches")
                .update(update)
                .eq("id", value: match.id)
                .execute()
        }

        return try await fetchMatch(id: match.id)
    }

    // MARK: - Fetch single match by UUID
    func fetchMatch(id: String) async throws -> MatchRecord {
        let response: PostgrestResponse<MatchRecord> = try await client
            .from("matches")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
        return response.value
    }

    // MARK: - Fetch active matches (last 24 hours only)
    func fetchActiveMatches() async throws -> [MatchRecord] {
        let cutoff = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-86400))
        let response: PostgrestResponse<[MatchRecord]> = try await client
            .from("matches")
            .select()
            .eq("status", value: "active")
            .gte("created_at", value: cutoff)
            .execute()
        return response.value
    }

    // MARK: - Archive match (hides it from fetchActiveMatches without hard-deleting)
    func archiveMatch(id: String) async throws {
        let response: PostgrestResponse<[MatchRecord]> = try await client
            .from("matches")
            .update(["status": "archived"])
            .eq("id", value: id)
            .select()
            .execute()
        if response.value.isEmpty {
            throw NSError(domain: "WolfmoreGolf", code: 403,
                          userInfo: [NSLocalizedDescriptionKey: "Could not delete match — check Supabase RLS policy on matches table"])
        }
    }

    // MARK: - Add player to match
    func addPlayer(
        matchId: String,
        name: String,
        handicap: Int,
        slot: Int
    ) async throws {
        try await client.from("players").insert([
            "match_id":  matchId,
            "name":      name,
            "handicap":  String(handicap),
            "slot":      String(slot)
        ]).execute()
    }

    // MARK: - Tournament per-hole scores
    // Writes one row per player per hole into hole_scores.
    // Conflict key: (match_id, tournament_code, player_name, hole) — fires regardless of Live Wolf status.
    func submitTournamentHoleScore(
        playerSlot: Int,
        playerName: String,
        hole: Int,
        grossScore: Int,
        netScore: Int,
        holeMoney: Double,
        totalMoney: Double,
        holeHc: Int? = nil,
        playerHc: Int? = nil,
        tournamentCode: String,
        groupCode: String,
        day: Int = 1,
        game_type: String = "wolf",
        skins_won: Int = 0
    ) async throws {
        let g = GameManager.shared.currentGame
        guard let matchId = g?.tournamentMatchId else {
            print("❌ submitTournamentHoleScore skipped — tournamentMatchId is nil (game not in a tournament)")
            return
        }
        let storedHole = hole + 1   // caller passes 0-based index; store as 1-based
        #if DEBUG
        print("🏆 submitTournamentHoleScore matchId=\(matchId) player=\(playerName) hole=\(storedHole) gross=\(grossScore) net=\(netScore) holeMoney=\(holeMoney) totalMoney=\(totalMoney) game_type=\(game_type)")
        #endif
        var payload: [String: AnyJSON] = [
            "match_id":        .string(matchId),
            "player_slot":     .string(String(playerSlot)),
            "player_name":     .string(playerName),
            "hole":            .string(String(storedHole)),
            "gross_score":     .string(String(grossScore)),
            "net_score":       .string(String(netScore)),
            "hole_money":      .double(holeMoney),
            "total_money":     .double(totalMoney),
            "tournament_code": .string(tournamentCode),
            "group_code":      .string(groupCode),
            "day":             .string(String(day)),
            "game_type":       .string(game_type),
            "skins_won":       .string(String(skins_won)),
        ]
        if let hc = holeHc   { payload["hole_hc"]   = .string(String(hc)) }
        if let hc = playerHc { payload["player_hc"] = .string(String(hc)) }
        try await client.from("hole_scores")
            .upsert(payload, onConflict: "match_id,tournament_code,player_name,hole,day,game_type")
            .execute()
    }

    // MARK: - Remote Nassau per-hole scores (remote_nassau_hole_scores table)
    // Upserts one hole at a time; conflict key is (match_id, side, team, hole).
    // team is always "" for Nassau rows; the new 4-column constraint handles both Nassau and Best Ball.
    func submitRemoteNassauHole(
        matchId:    String,
        side:       String,   // "A" = host, "B" = opponent
        hole:       Int,      // 1-based
        grossScore: Int,
        handicap:   Int,      // hole HC difficulty rank
        playerHc:   Int? = nil,
        playerName: String? = nil
    ) async throws {
        var payload: [String: String] = [
            "match_id":    matchId,
            "side":        side,
            "team":        "",
            "hole":        String(hole),
            "gross_score": String(grossScore),
            "handicap":    String(handicap)
        ]
        if let ph = playerHc   { payload["player_hc"]   = String(ph) }
        if let pn = playerName { payload["player_name"] = pn }
        try await client
            .from("remote_nassau_hole_scores")
            .upsert(payload, onConflict: "match_id,side,team,hole")
            .execute()
    }

    // MARK: - Remote Best Ball per-hole scores
    // Upserts two rows (team 1 + team 2) atomically for one hole on one side.
    // gross_score is nil and pick_up is true when a player lifted their ball.
    func submitBestBallHoles(
        matchId:  String,
        side:     String,   // "A" = host device, "B" = joiner device
        hole:     Int,      // 1-based
        team1:    BestBallHoleSubmission,
        team2:    BestBallHoleSubmission
    ) async throws {
        let rows = [team1, team2].map { s in
            BestBallHoleRow(
                match_id:    matchId,
                side:        side,
                team:        s.team,
                hole:        hole,
                gross_score: s.grossScore,
                pick_up:     s.pickUp,
                handicap:    s.handicap,
                player_hc:   s.playerHc,
                player_name: s.playerName
            )
        }
        try await client
            .from("remote_nassau_hole_scores")
            .upsert(rows, onConflict: "match_id,side,team,hole")
            .execute()
    }

    // Single-row variant used by LiveBestBallViewController (saves each player independently).
    func submitBestBallHole(
        matchId:    String,
        side:       String,
        hole:       Int,
        submission: BestBallHoleSubmission
    ) async throws {
        let row = BestBallHoleRow(
            match_id:    matchId,
            side:        side,
            team:        submission.team,
            hole:        hole,
            gross_score: submission.grossScore,
            pick_up:     submission.pickUp,
            handicap:    submission.handicap,
            player_hc:   submission.playerHc,
            player_name: submission.playerName
        )
        try await client
            .from("remote_nassau_hole_scores")
            .upsert([row], onConflict: "match_id,side,team,hole")
            .execute()
    }

    func clearBestBallHole(matchId: String, side: String, team: String, hole: Int) async throws {
        try await client
            .from("remote_nassau_hole_scores")
            .delete()
            .eq("match_id", value: matchId)
            .eq("side", value: side)
            .eq("team", value: team)
            .eq("hole", value: hole)
            .execute()
    }

    func fetchRemoteNassauHoles(matchId: String) async throws -> [RemoteNassauHoleScore] {
        let response: PostgrestResponse<[RemoteNassauHoleScore]> = try await client
            .from("remote_nassau_hole_scores")
            .select()
            .eq("match_id", value: matchId)
            .order("hole")
            .execute()
        let rows = response.value
        print("DEBUG fetch returned \(rows.count) rows")
        for r in rows { print("DEBUG row: side=\(r.side) hole=\(r.hole) score=\(String(describing: r.grossScore))") }
        return rows
    }

    func fetchRemoteBestBallHoles(matchId: String) async throws -> [RemoteNassauHoleScore] {
        let response: PostgrestResponse<[RemoteNassauHoleScore]> = try await client
            .from("remote_nassau_hole_scores")
            .select()
            .eq("match_id", value: matchId)
            .neq("team", value: "")
            .order("team")
            .order("hole")
            .execute()
        return response.value
    }

    // MARK: - Fetch raw hole scores
    func fetchHoleScores(matchId: String) async throws -> [HoleScoreRecord] {
        let response: PostgrestResponse<[HoleScoreRecord]> = try await client
            .from("hole_scores")
            .select()
            .eq("match_id", value: matchId)
            .execute()
        return response.value
    }

    // MARK: - Subscribe to hole scores (live opponent updates)
    // Channel stored internally so the VC can call unsubscribeFromHoleScores on dismiss.
    func subscribeToHoleScores(
        matchId: String,
        onScore: @escaping (HoleScoreRecord) -> Void
    ) {
        let channel = client.channel("scores-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["ins-\(matchId)"] = channel

        channel.onPostgresChange(
            InsertAction.self,
            schema: "public",
            table: "hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(
                as: HoleScoreRecord.self,
                decoder: JSONDecoder()
            ) {
                DispatchQueue.main.async { onScore(record) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
            } catch {
                print("ERROR hole_scores INSERT subscribe failed: \(error)")
            }
        }
    }

    // Score corrections come through as UPDATE events — separate channel required by SDK.
    func subscribeToHoleScoreUpdates(
        matchId: String,
        onScore: @escaping (HoleScoreRecord) -> Void
    ) {
        let channel = client.channel("scores-upd-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["upd-\(matchId)"] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(
                as: HoleScoreRecord.self,
                decoder: JSONDecoder()
            ) {
                DispatchQueue.main.async { onScore(record) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
            } catch {
                print("ERROR hole_scores UPDATE subscribe failed: \(error)")
            }
        }
    }

    func unsubscribeFromHoleScores(matchId: String) {
        for key in ["ins-\(matchId)", "upd-\(matchId)"] {
            if let ch = holeScoreChannels.removeValue(forKey: key) {
                Task { await ch.unsubscribe() }
            }
        }
    }

    // MARK: - Subscribe to remote Nassau hole scores (remote_nassau_hole_scores table)
    func subscribeToRemoteNassauHoles(
        matchId: String,
        onScore: @escaping (HoleScoreRecord) -> Void
    ) {
        let channel = client.channel("rni-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["rni-\(matchId)"] = channel

        channel.onPostgresChange(
            InsertAction.self,
            schema: "public",
            table: "remote_nassau_hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(as: RemoteNassauHoleScore.self, decoder: JSONDecoder()),
               let holeScore = record.toHoleScoreRecord() {
                DispatchQueue.main.async { onScore(holeScore) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
            } catch {
                print("ERROR remote_nassau_hole_scores INSERT subscribe failed: \(error)")
            }
        }
    }

    func subscribeToRemoteNassauHoleUpdates(
        matchId: String,
        onScore: @escaping (HoleScoreRecord) -> Void
    ) {
        let channel = client.channel("rnu-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["rnu-\(matchId)"] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "remote_nassau_hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(as: RemoteNassauHoleScore.self, decoder: JSONDecoder()),
               let holeScore = record.toHoleScoreRecord() {
                DispatchQueue.main.async { onScore(holeScore) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
            } catch {
                print("ERROR remote_nassau_hole_scores UPDATE subscribe failed: \(error)")
            }
        }
    }

    func unsubscribeFromRemoteNassauHoles(matchId: String) {
        for key in ["rni-\(matchId)", "rnu-\(matchId)"] {
            if let ch = holeScoreChannels.removeValue(forKey: key) {
                Task { await ch.unsubscribe() }
            }
        }
    }

    // MARK: - Subscribe to remote Best Ball hole scores
    // onReady is called on the main thread once the INSERT channel is fully subscribed.
    // LiveBestBallViewController uses this to re-fetch after the channel is live, closing
    // the race window between the initial fetch and channel activation.
    func subscribeToRemoteBestBallHoles(
        matchId: String,
        onScore: @escaping (RemoteNassauHoleScore) -> Void,
        onReady: (() -> Void)? = nil
    ) {
        let channel = client.channel("rbbi-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["rbbi-\(matchId)"] = channel

        channel.onPostgresChange(
            InsertAction.self,
            schema: "public",
            table: "remote_nassau_hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(as: RemoteNassauHoleScore.self, decoder: JSONDecoder()),
               !record.team.isEmpty {
                DispatchQueue.main.async { onScore(record) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
                await MainActor.run { onReady?() }
            } catch {
                print("ERROR remote best ball INSERT subscribe failed: \(error)")
            }
        }
    }

    func subscribeToRemoteBestBallHoleUpdates(
        matchId: String,
        onScore: @escaping (RemoteNassauHoleScore) -> Void
    ) {
        let channel = client.channel("rbbu-\(matchId)-\(UUID().uuidString)")
        holeScoreChannels["rbbu-\(matchId)"] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "remote_nassau_hole_scores",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(as: RemoteNassauHoleScore.self, decoder: JSONDecoder()),
               !record.team.isEmpty {
                DispatchQueue.main.async { onScore(record) }
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
            } catch {
                print("ERROR remote best ball UPDATE subscribe failed: \(error)")
            }
        }
    }

    func unsubscribeFromRemoteBestBallHoles(matchId: String) {
        for key in ["rbbi-\(matchId)", "rbbu-\(matchId)"] {
            if let ch = holeScoreChannels.removeValue(forKey: key) {
                Task { await ch.unsubscribe() }
            }
        }
    }

    // MARK: - Fetch resolved hole results
    func fetchResults(matchId: String) async throws -> [HoleResultRecord] {
        let response: PostgrestResponse<[HoleResultRecord]> = try await client
            .from("hole_results")
            .select()
            .eq("match_id", value: matchId)
            .execute()
        return response.value
    }

    // MARK: - Subscribe to hole results (live updates)
    // onPostgresChange is synchronous and returns RealtimeSubscription.
    // Only subscribe() is async — wrap it in Task {}.
    // decodeRecord requires an explicit decoder argument.
    @discardableResult
    func subscribeToResults(
        matchId: String,
        onResult: @escaping (HoleResultRecord) -> Void
    ) -> RealtimeSubscription {
        let channel = client.channel("match-\(matchId)")

        let subscription = channel.onPostgresChange(
            InsertAction.self,
            schema: "public",
            table: "hole_results",
            filter: "match_id=eq.\(matchId)"
        ) { action in
            if let record = try? action.decodeRecord(
                as: HoleResultRecord.self,
                decoder: JSONDecoder()
            ) {
                DispatchQueue.main.async { onResult(record) }
            }
        }

        Task { await channel.subscribe() }

        return subscription
    }

    // MARK: - Wolf Live session

    func createWolfSession(
        playerNames: [String],
        courseName: String,
        groupName: String? = nil,
        playerHandicaps: [Int] = [],
        nineHoleMatch: Bool = false,
        nineHoleStartingHole: Int = 1
    ) async throws -> (id: String, code: String, creatorToken: String) {
        let code     = generateCode()
        let hostName = ProfileStore.name ?? ""

        struct Params: Encodable {
            let p_code: String
            let p_host_name: String
            let p_player_names: [String]
            let p_course_name: String
            let p_player_handicaps: [Int]
            let p_nine_hole_match: Bool
            let p_nine_hole_starting_hole: Int
            let p_group_name: String?
        }
        let response: PostgrestResponse<[WolfSessionCreateResult]> = try await client
            .rpc("create_wolf_session", params: Params(
                p_code: code,
                p_host_name: hostName,
                p_player_names: playerNames,
                p_course_name: courseName,
                p_player_handicaps: playerHandicaps,
                p_nine_hole_match: nineHoleMatch,
                p_nine_hole_starting_hole: nineHoleStartingHole,
                p_group_name: groupName
            ))
            .execute()
        guard let result = response.value.first else {
            throw NSError(domain: "WolfmoreGolf", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Session creation returned no result."])
        }
        return (id: result.sessionId, code: code, creatorToken: result.creatorToken)
    }

    func submitWolfHole(
        sessionId: String,
        hole: Int,
        scores: [Int],
        wolfSlot: Int?,
        partnerSlot: Int?,
        wentAlone: Bool,
        teamWon: Bool,
        payouts: [Double],
        decision: String? = nil,
        hammerMultiplier: Int = 1,
        pressed: Int = 0,
        skinWinner: String? = nil,
        skinValue: Double? = nil,
        nassauStatus: String? = nil,
        skinCount: Int? = nil,
        skinTiedSeats: String? = nil,
        mpSeats: String? = nil
    ) async throws {
        let g = GameManager.shared.currentGame
        struct Payload: Encodable {
            var session_id: String
            var hole: Int
            var scores: [Int]
            var went_alone: Bool
            var team_won: Bool
            var money_deltas: [Double]
            var wolf_slot: Int?
            var partner_slot: Int?
            var decision: String?
            var hammer_multiplier: Int
            var wolf_player: Int  // repurposed: press active (1) / inactive (0); column is integer in DB
            var tournament_code: String?
            var group_code: String?
            var skin_winner: String?
            var skin_value: Double?
            var nassau_status: String?
            var skin_count: Int?
            var skin_tied_seats: String?
            var mp_seats: String?

            // mp_seats must use encodeIfPresent so nil omits the key entirely.
            // Sending "mp_seats": null to PostgREST fails until the column is added to the DB.
            private enum CodingKeys: String, CodingKey {
                case session_id, hole, scores, went_alone, team_won, money_deltas
                case wolf_slot, partner_slot, decision, hammer_multiplier, wolf_player
                case tournament_code, group_code, skin_winner, skin_value
                case nassau_status, skin_count, skin_tied_seats, mp_seats
            }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(session_id,        forKey: .session_id)
                try c.encode(hole,              forKey: .hole)
                try c.encode(scores,            forKey: .scores)
                try c.encode(went_alone,        forKey: .went_alone)
                try c.encode(team_won,          forKey: .team_won)
                try c.encode(money_deltas,      forKey: .money_deltas)
                try c.encode(wolf_slot,         forKey: .wolf_slot)
                try c.encode(partner_slot,      forKey: .partner_slot)
                try c.encode(decision,          forKey: .decision)
                try c.encode(hammer_multiplier, forKey: .hammer_multiplier)
                try c.encode(wolf_player,       forKey: .wolf_player)
                try c.encode(tournament_code,   forKey: .tournament_code)
                try c.encode(group_code,        forKey: .group_code)
                try c.encode(skin_winner,       forKey: .skin_winner)
                try c.encode(skin_value,        forKey: .skin_value)
                try c.encode(nassau_status,     forKey: .nassau_status)
                try c.encode(skin_count,        forKey: .skin_count)
                try c.encode(skin_tied_seats,   forKey: .skin_tied_seats)
                try c.encodeIfPresent(mp_seats, forKey: .mp_seats)
            }
        }
        let payload = Payload(
            session_id: sessionId,
            hole: hole,
            scores: scores,
            went_alone: wentAlone,
            team_won: teamWon,
            money_deltas: payouts,
            wolf_slot: wolfSlot,
            partner_slot: partnerSlot,
            decision: decision,
            hammer_multiplier: hammerMultiplier,
            wolf_player: pressed,
            tournament_code: g?.tournamentCode,
            group_code: g?.groupCode,
            skin_winner: skinWinner,
            skin_value: skinValue,
            nassau_status: nassauStatus,
            skin_count: skinCount,
            skin_tied_seats: skinTiedSeats,
            mp_seats: mpSeats
        )
        #if DEBUG
        print("🏆 submitWolfHole tournament_code=\(g?.tournamentCode ?? "nil") group_code=\(g?.groupCode ?? "nil")")
        print("DEBUG upsert payload: session=\(sessionId) hole=\(hole) scores=\(scores) wolfSlot=\(String(describing: wolfSlot)) partnerSlot=\(String(describing: partnerSlot)) wentAlone=\(wentAlone) teamWon=\(teamWon) moneyDeltas=\(payouts)")
        #endif
        try await client.from("wolf_hole_results")
            .upsert(payload, onConflict: "session_id,hole")
            .execute()
    }

    func archiveWolfSession(id: String) async throws {
        try await client
            .from("wolf_sessions")
            .update(["status": AnyJSON.string("archived")] as [String: AnyJSON])
            .eq("id", value: id)
            .execute()
    }

    func fetchWolfSession(id: String) async throws -> WolfSession {
        let response: PostgrestResponse<WolfSession> = try await client
            .from("wolf_sessions")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
        return response.value
    }

    func fetchWolfSessionByCode(code: String) async throws -> WolfSession {
        let response: PostgrestResponse<WolfSession> = try await client
            .from("wolf_sessions")
            .select()
            .eq("code", value: code.uppercased())
            .single()
            .execute()
        return response.value
    }

    func fetchWolfHoleResults(sessionId: String) async throws -> [WolfHoleResult] {
        let response: PostgrestResponse<[WolfHoleResult]> = try await client
            .from("wolf_hole_results")
            .select()
            .eq("session_id", value: sessionId)
            .order("hole")
            .execute()
        return response.value
    }

    // One onPostgresChange registration per channel before subscribe() — SDK requirement.
    func subscribeToWolfHoles(
        sessionId: String,
        onResult: @escaping (WolfHoleResult) -> Void
    ) {
        let channel = client.channel("wolf-holes-\(sessionId)-\(UUID().uuidString)")
        wolfSessionChannels["holes-\(sessionId)"] = channel

        channel.onPostgresChange(
            InsertAction.self,
            schema: "public",
            table: "wolf_hole_results",
            filter: "session_id=eq.\(sessionId)"
        ) { action in
            do {
                let record = try action.decodeRecord(as: WolfHoleResult.self, decoder: JSONDecoder())
                DispatchQueue.main.async { onResult(record) }
            } catch {
                print("ERROR wolf INSERT decodeRecord failed: \(error)")
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
                #if DEBUG
                print("DEBUG wolf INSERT channel subscribed for session \(sessionId)")
                #endif
            } catch {
                print("DEBUG wolf INSERT channel error: \(error)")
            }
        }
    }

    // Score corrections (UPDATE) get their own channel to avoid multi-registration.
    func subscribeToWolfHoleUpdates(
        sessionId: String,
        onResult: @escaping (WolfHoleResult) -> Void
    ) {
        let channel = client.channel("wolf-holes-upd-\(sessionId)-\(UUID().uuidString)")
        wolfSessionChannels["holes-upd-\(sessionId)"] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "wolf_hole_results",
            filter: "session_id=eq.\(sessionId)"
        ) { action in
            #if DEBUG
            print("DEBUG wolf UPDATE event received raw")
            #endif
            do {
                let record = try action.decodeRecord(as: WolfHoleResult.self, decoder: JSONDecoder())
                DispatchQueue.main.async { onResult(record) }
            } catch {
                print("ERROR wolf UPDATE decodeRecord failed: \(error)")
            }
        }

        Task {
            do {
                try await channel.subscribeWithError()
                #if DEBUG
                print("DEBUG wolf UPDATE channel subscribed for session \(sessionId)")
                #endif
            } catch {
                print("DEBUG wolf UPDATE channel error: \(error)")
            }
        }
    }

    func subscribeToWolfSession(
        sessionId: String,
        onUpdate: @escaping (WolfSession) -> Void
    ) {
        let channel = client.channel("wolf-session-\(sessionId)")
        wolfSessionChannels["session-\(sessionId)"] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "wolf_sessions",
            filter: "id=eq.\(sessionId)"
        ) { action in
            if let record = try? action.decodeRecord(as: WolfSession.self, decoder: JSONDecoder()) {
                DispatchQueue.main.async { onUpdate(record) }
            }
        }

        Task { await channel.subscribe() }
    }

    func unsubscribeFromWolfSession(sessionId: String) async {
        for key in ["holes-\(sessionId)", "holes-upd-\(sessionId)", "session-\(sessionId)"] {
            if let ch = wolfSessionChannels.removeValue(forKey: key) {
                await ch.unsubscribe()
            }
        }
    }

    // MARK: - Live Events

    func createLiveEvent(name: String, code: String) async throws -> LiveEventCreateResult {
        struct Params: Encodable {
            let p_name: String
            let p_code: String
        }
        let response: PostgrestResponse<[LiveEventCreateResult]> = try await client
            .rpc("create_live_event", params: Params(p_name: name, p_code: code))
            .execute()
        guard let result = response.value.first else {
            throw NSError(domain: "WolfmoreGolf", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Event creation returned no result."])
        }
        return result
    }

    func linkSessionToEvent(sessionId: String, creatorToken: String, eventCode: String) async throws {
        struct Params: Encodable {
            let p_session_id: String
            let p_creator_token: String
            let p_event_code: String
        }
        try await client.rpc("link_session_to_event", params: Params(
            p_session_id: sessionId,
            p_creator_token: creatorToken,
            p_event_code: eventCode.uppercased()
        )).execute()
    }

    func unlinkSessionFromEvent(sessionId: String, creatorToken: String) async throws {
        struct Params: Encodable {
            let p_session_id: String
            let p_creator_token: String
        }
        try await client.rpc("unlink_session_from_event", params: Params(
            p_session_id: sessionId,
            p_creator_token: creatorToken
        )).execute()
    }

    func publishMatchStatus(sessionId: String, creatorToken: String,
                            matchStatus: String, holesPlayed: Int) async throws {
        struct Params: Encodable {
            let p_session_id: String
            let p_creator_token: String
            let p_match_status: String
            let p_holes_played: Int
        }
        try await client.rpc("publish_match_status", params: Params(
            p_session_id: sessionId,
            p_creator_token: creatorToken,
            p_match_status: matchStatus,
            p_holes_played: holesPlayed
        )).execute()
    }

    func deleteLiveEvent(code: String, organizerToken: String) async throws {
        struct Params: Encodable {
            let p_code: String
            let p_organizer_token: String
        }
        try await client.rpc("delete_live_event", params: Params(
            p_code: code.uppercased(),
            p_organizer_token: organizerToken
        )).execute()
    }

    func fetchLiveEvent(code: String) async throws -> LiveEvent {
        let response: PostgrestResponse<LiveEvent> = try await client
            .from("live_events")
            .select()
            .eq("code", value: code.uppercased())
            .single()
            .execute()
        return response.value
    }

    func fetchEventSessions(eventCode: String) async throws -> [WolfSession] {
        let response: PostgrestResponse<[WolfSession]> = try await client
            .from("wolf_sessions")
            .select()
            .eq("event_code", value: eventCode.uppercased())
            .order("created_at")
            .execute()
        return response.value
    }

    func subscribeToEventSessions(eventCode: String, onUpdate: @escaping (WolfSession) -> Void) {
        let key = "event-sessions-\(eventCode.uppercased())"
        let channel = client.channel("wolf-event-\(eventCode.uppercased())-\(UUID().uuidString)")
        wolfEventChannels[key] = channel

        channel.onPostgresChange(
            UpdateAction.self,
            schema: "public",
            table: "wolf_sessions",
            filter: "event_code=eq.\(eventCode.uppercased())"
        ) { action in
            if let record = try? action.decodeRecord(as: WolfSession.self, decoder: JSONDecoder()) {
                DispatchQueue.main.async { onUpdate(record) }
            }
        }

        Task { await channel.subscribe() }
    }

    func unsubscribeFromEventSessions(eventCode: String) async {
        let key = "event-sessions-\(eventCode.uppercased())"
        if let ch = wolfEventChannels.removeValue(forKey: key) {
            await ch.unsubscribe()
        }
    }

    func generateEventCodePublic() -> String {
        let chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        return "E" + String((0..<6).map { _ in chars.randomElement()! })
    }

    // MARK: - Tee Games (tournaments table)

    func createTournament(
        name: String,
        gameType: String,
        scoringType: String,
        stake: Double?,
        potAmount: Double?,
        carryTies: Bool?,
        courseName: String,
        stablefordBaseline: String? = nil,
        stablefordTeamCount: Int? = nil,
        stablefordEnabled: Bool? = nil,
        stablefordMode: String? = nil,
        modifiedSfTable: ModifiedStablefordTable? = nil,
        teamTeeSettings: TeamTeeSettings? = nil,
        wolfVariant: String? = nil,
        wolfStake: Double? = nil
    ) async throws -> TournamentRecord {
        let code = generateCode()
        var payload: [String: AnyJSON] = [
            "code":        AnyJSON.string(code),
            "name":        AnyJSON.string(name),
            "game_type":   AnyJSON.string(gameType),
            "scoring":     AnyJSON.string(scoringType),
            "created_by":  AnyJSON.string(DeviceID.id),
            "course_name": AnyJSON.string(courseName)
        ]
        if let s = stake { payload["stake"] = AnyJSON.double(s) }
        if let p = potAmount { payload["pot_amount"] = AnyJSON.double(p) }
        if let c = carryTies { payload["carry_ties"] = AnyJSON.bool(c) }
        if let b = stablefordBaseline { payload["stableford_baseline"] = AnyJSON.string(b) }
        if let t = stablefordTeamCount { payload["stableford_team_count"] = AnyJSON.double(Double(t)) }
        if let se = stablefordEnabled, se { payload["stableford_enabled"] = AnyJSON.bool(true) }
        if let m = stablefordMode, m == "modified" {
            payload["stableford_mode"] = AnyJSON.string(m)
            if let t = modifiedSfTable {
                payload["modified_sf_double_eagle"] = AnyJSON.integer(t.doubleEagleOrBetter)
                payload["modified_sf_eagle"]        = AnyJSON.integer(t.eagleOrBetter)
                payload["modified_sf_birdie"]       = AnyJSON.integer(t.birdie)
                payload["modified_sf_par"]          = AnyJSON.integer(t.par)
                payload["modified_sf_bogey"]        = AnyJSON.integer(t.bogey)
                payload["modified_sf_double_bogey"] = AnyJSON.integer(t.doubleBogeyOrWorse)
            }
        }
        if let tt = teamTeeSettings, tt.isEnabled {
            payload["team_tee_enabled"]     = .bool(true)
            payload["team_tee_count_mode"]  = .string(tt.countMode.rawValue)
            payload["team_tee_fixed_count"] = .integer(tt.fixedCount)
            payload["team_tee_par3_count"]  = .integer(tt.par3Count)
            payload["team_tee_par4_count"]  = .integer(tt.par4Count)
            payload["team_tee_par5_count"]  = .integer(tt.par5Count)
        }
        if let variant = wolfVariant { payload["wolf_variant"] = .string(variant) }
        if let ws = wolfStake        { payload["wolf_stake"]   = .double(ws) }

        let response: PostgrestResponse<TournamentRecord> = try await client
            .from("tournaments")
            .insert(payload)
            .select()
            .single()
            .execute()
        return response.value
    }

    func updateTournamentSettings(
        code: String,
        carryTies: Bool,
        potAmount: Double?,
        stake: Double?,
        wolfStake: Double? = nil,
        scoring: String = "net",
        stablefordBaseline: StablefordBaseline? = nil,
        stablefordTeamCount: Int? = nil,
        wolfVariant: String? = nil,
        pressStyle: String? = nil,
        hammerStyle: String? = nil
    ) async throws {
        var payload: [String: AnyJSON] = [
            "carry_ties": .bool(carryTies),
            "scoring":    .string(scoring),
        ]
        payload["pot_amount"] = potAmount.map { .double($0) } ?? .null
        payload["stake"]      = stake.map      { .double($0) } ?? .null
        payload["wolf_stake"] = wolfStake.map  { .double($0) } ?? .null
        if let baseline = stablefordBaseline {
            payload["stableford_baseline"] = .string(baseline.rawValue)
        }
        if let teamCount = stablefordTeamCount {
            payload["stableford_team_count"] = .integer(teamCount)
        }
        if let variant = wolfVariant  { payload["wolf_variant"]  = .string(variant) }
        if let ps = pressStyle        { payload["press_style"]   = .string(ps) }
        if let hs = hammerStyle       { payload["hammer_style"]  = .string(hs) }
        try await client
            .from("tournaments")
            .update(payload)
            .eq("code", value: code)
            .execute()
    }

    func advanceTournamentDay(code: String) async throws {
        let records: [TournamentRecord] = try await client
            .from("tournaments")
            .select()
            .eq("code", value: code)
            .execute()
            .value
        guard let current = records.first?.currentDay else { return }
        try await client
            .from("tournaments")
            .update(["current_day": current + 1])
            .eq("code", value: code)
            .execute()
        // Clear all roster claims so players are available to be re-claimed on the new day
        try await client
            .from("tournament_roster")
            .update(["group_code": AnyJSON.null])
            .eq("tournament_code", value: code)
            .execute()
    }

    func endTournament(code: String) async throws {
        struct Params: Encodable { let p_code: String; let p_device_id: String }
        try await client
            .rpc("end_tournament", params: Params(p_code: code, p_device_id: DeviceID.id))
            .execute()
    }

    func fetchTournament(code: String) async throws -> TournamentRecord {
        let response: PostgrestResponse<TournamentRecord> = try await client
            .from("tournaments")
            .select()
            .eq("code", value: code.uppercased())
            .single()
            .execute()
        return response.value
    }

    func fetchTournamentHoleScores(code: String) async throws -> [TournamentHoleScoreRow] {
        let response: PostgrestResponse<[TournamentHoleScoreRow]> = try await client
            .from("hole_scores")
            .select("match_id, player_name, hole, gross_score, net_score, hole_money, total_money, day, game_type, skins_won")
            .eq("tournament_code", value: code.uppercased())
            .order("hole")
            .execute()
        return response.value
    }

    func fetchPlayerOffsets(code: String, day: Int) async throws -> [String: Double] {
        let rows: [PlayerOffsetRow] = try await client
            .from("player_offsets")
            .select()
            .eq("tournament_code", value: code)
            .eq("day", value: day)
            .execute()
            .value
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.playerName, $0.offsetAmount) })
    }

    // Fetches all offsets for a tournament across every day and sums them per player.
    // Used by the Tournament tab for all-days combined totals with manual overrides.
    func fetchAllPlayerOffsets(code: String) async throws -> [String: Double] {
        let rows: [PlayerOffsetRow] = try await client
            .from("player_offsets")
            .select()
            .eq("tournament_code", value: code)
            .execute()
            .value
        var result: [String: Double] = [:]
        for row in rows { result[row.playerName, default: 0] += row.offsetAmount }
        return result
    }

    func upsertPlayerOffset(code: String, day: Int, playerName: String, amount: Double) async throws {
        print("🟡 upsertPlayerOffset called: code=\(code) day=\(day) player=\(playerName) amount=\(amount)")
        struct PlayerOffsetInsert: Encodable {
            let tournament_code: String
            let day: Int
            let player_name: String
            let offset_amount: Double
        }
        try await client
            .from("player_offsets")
            .upsert(PlayerOffsetInsert(
                tournament_code: code,
                day: day,
                player_name: playerName,
                offset_amount: amount
            ))
            .execute()
    }

    // MARK: - Tournament Roster

    func fetchRoster(code: String) async throws -> [TournamentRosterEntry] {
        let rows: [TournamentRosterEntry] = try await client
            .from("tournament_roster")
            .select()
            .eq("tournament_code", value: code.uppercased())
            .order("canonical_name")
            .execute()
            .value
        return rows
    }

    func upsertRosterEntry(_ entry: TournamentRosterEntry) async throws {
        struct Payload: Encodable {
            let id: String
            let tournament_code: String
            let canonical_name: String
            let handicap: Int
            let added_by: String
            let group_code: String?
        }
        let payload = Payload(
            id: entry.id.uuidString,
            tournament_code: entry.tournamentCode.uppercased(),
            canonical_name: entry.canonicalName,
            handicap: entry.handicap,
            added_by: entry.addedBy,
            group_code: entry.groupCode)
        try await client
            .from("tournament_roster")
            .upsert(payload, onConflict: "id")
            .execute()
    }

    func clearRosterClaims(code: String) async throws {
        try await client
            .from("tournament_roster")
            .update(["group_code": AnyJSON.null])
            .eq("tournament_code", value: code)
            .execute()
    }

    func claimRosterEntry(id: UUID, groupCode: String) async throws {
        try await client
            .from("tournament_roster")
            .update(["group_code": AnyJSON.string(groupCode)])
            .eq("id", value: id.uuidString)
            .execute()
    }

    func unclaimRosterEntry(id: UUID) async throws {
        try await client
            .from("tournament_roster")
            .update(["group_code": AnyJSON.null])
            .eq("id", value: id.uuidString)
            .execute()
    }

    func deleteRosterEntry(id: UUID) async throws {
        try await client
            .from("tournament_roster")
            .delete()
            .eq("id", value: id.uuidString)
            .execute()
    }

    // MARK: - Co-organizer

    /// Generates a unique "ORG-XXXX" code, writes it to co_organizer_code, returns the code.
    func generateCoOrgCode(tournamentCode: String) async throws -> String {
        let code = "ORG-" + String((0..<4).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".randomElement()! })
        try await client
            .from("tournaments")
            .update(["co_organizer_code": AnyJSON.string(code)])
            .eq("code", value: tournamentCode)
            .execute()
        return code
    }

    /// Looks up a tournament by co_organizer_code, appends DeviceID.id to co_organizer_devices,
    /// and returns the updated record.
    func claimCoOrganizerAccess(coOrgCode: String) async throws -> TournamentRecord {
        let record: TournamentRecord = try await client
            .from("tournaments")
            .select()
            .eq("co_organizer_code", value: coOrgCode.uppercased())
            .single()
            .execute()
            .value

        var devices = record.coOrganizerDevices ?? []
        if !devices.contains(DeviceID.id) {
            devices.append(DeviceID.id)
            try await client
                .from("tournaments")
                .update(["co_organizer_devices": AnyJSON.array(devices.map { .string($0) })])
                .eq("code", value: record.code)
                .execute()
        }
        return record
    }

    // MARK: - Usage Telemetry

    func submitLocationTelemetry(country: String, region: String? = nil, state: String? = nil, zipCode: String?) async throws {
        struct Payload: Encodable {
            let country: String
            let region: String?
            let state: String?
            let zip_code: String?
            let app_version: String
            let submitted_at: String
        }
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "unknown"
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let payload = Payload(
            country: country,
            region: region,
            state: state,
            zip_code: zipCode,
            app_version: version,
            submitted_at: formatter.string(from: Date())
        )
        try await client.from("usage_telemetry").insert(payload).execute()
    }

    // MARK: - Pass Game (shared_games table)

    func uploadSharedGame(_ game: GameData) async throws -> String {
        let code = generateCode()
        let json = try JSONEncoder().encode(game)
        guard let jsonString = String(data: json, encoding: .utf8) else {
            throw NSError(domain: "WolfmoreGolf", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to encode game"])
        }
        try await client
            .from("shared_games")
            .insert(["code": AnyJSON.string(code), "game_data": AnyJSON.string(jsonString)])
            .execute()
        return code
    }

    func fetchSharedGame(code: String) async throws -> GameData {
        struct Row: Decodable { let game_data: String }
        let response: PostgrestResponse<Row> = try await client
            .from("shared_games")
            .select("game_data")
            .eq("code", value: code.uppercased())
            .single()
            .execute()
        guard let data = response.value.game_data.data(using: .utf8) else {
            throw NSError(domain: "WolfmoreGolf", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid game data"])
        }
        return try JSONDecoder().decode(GameData.self, from: data)
    }

    // MARK: - Helpers
    private func generateCode() -> String {
        let chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        return String((0..<6).map { _ in chars.randomElement()! })
    }

    func findOrCreateScrambleTeam(tournamentCode: String, teamName: String, playerNames: [String] = []) async throws -> TournamentRosterEntry {
        let trimmed     = teamName.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoded     = playerNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "|")
        let groupCode   = encoded.isEmpty ? nil : encoded

        let existing: [TournamentRosterEntry] = try await client
            .from("tournament_roster")
            .select()
            .eq("tournament_code", value: tournamentCode.uppercased())
            .execute()
            .value
        if let match = existing.first(where: {
            $0.canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            // Always update player names when provided so re-entry refreshes the roster.
            if groupCode != nil {
                let updated = TournamentRosterEntry(
                    id: match.id, tournamentCode: match.tournamentCode,
                    canonicalName: match.canonicalName, handicap: match.handicap,
                    addedBy: match.addedBy, groupCode: groupCode)
                try await upsertRosterEntry(updated)
                return updated
            }
            return match
        }
        let entry = TournamentRosterEntry(
            id: UUID(), tournamentCode: tournamentCode.uppercased(),
            canonicalName: trimmed, handicap: 0, addedBy: "scorer", groupCode: groupCode)
        try await upsertRosterEntry(entry)
        return entry
    }

    // MARK: - Club Events (tournament_events / tournament_players)

    func fetchClubEvent(code: String) async throws -> ClubEventRecord {
        let rows: [ClubEventRecord] = try await client
            .from("tournament_events")
            .select()
            .eq("code", value: code.uppercased())
            .limit(1)
            .execute()
            .value
        guard let first = rows.first else {
            throw NSError(domain: "ClubEvent", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Event not found. Check the code and try again."])
        }
        guard first.status != "finished" else {
            throw NSError(domain: "ClubEvent", code: 410,
                          userInfo: [NSLocalizedDescriptionKey: "This event has already ended."])
        }
        return first
    }

    func fetchClubEventRoster(tournamentId: UUID) async throws -> [ClubEventPlayer] {
        try await client
            .from("tournament_players")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .order("player_name")
            .execute()
            .value
    }

    struct SetupGroupParams: Encodable {
        struct Assignment: Encodable {
            let player_id: String
            let teams: [String]
        }
        struct WalkOn: Encodable {
            let name: String
            let handicap: Int
            let teams: [String]
        }
        let p_tournament_id: String
        let p_group_code:    String
        let p_starting_hole: Int
        let p_assignments:   [Assignment]
        let p_walkons:       [WalkOn]
    }

    func createClubEvent(
        name: String,
        courseName: String?,
        coursePars: [Int]? = nil,
        courseHandicaps: [Int]? = nil,
        courseSource: String = "builtin",
        numDays: Int,
        players: [(name: String, handicap: Double)],
        startDate: Date? = nil,
        handicapAllowance: Double = 1.0,
        grossLeaderboard: Bool = false,
        grossSkinsEnabled: Bool = true,
        netSkinsEnabled: Bool = true,
        skinsCarryover: Bool = false,
        teamPlacesPaid: Int = 3,
        allowDualTeam: Bool = false,
        payoutMode: String = "per_player",
        teamNetPerPlayer: Double = 0,
        teamGrossPerPlayer: Double = 0,
        grossSkinsPerPlayer: Double = 0,
        netSkinsPerPlayer: Double = 0,
        teamNetTotal: Double = 0,
        teamGrossTotal: Double = 0,
        grossSkinsTotal: Double = 0,
        netSkinsTotal: Double = 0,
        placePcts: [Double] = [50, 30, 20]
    ) async throws -> ClubEventRecord {
        struct Params: Encodable {
            struct Player: Encodable { let name: String; let handicap: Double }
            let p_name: String
            let p_organizer_device_id: String
            let p_course_name: String?
            let p_num_days: Int
            let p_players: [Player]
            let p_start_date: String?
            let p_course_pars: [Int]?
            let p_course_handicaps: [Int]?
            let p_course_source: String
        }
        struct RPCResult: Decodable { let id: UUID; let code: String }

        let dateString: String? = {
            guard let d = startDate else { return nil }
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .iso8601)
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(identifier: "UTC")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: d)
        }()

        let params = Params(
            p_name: name,
            p_organizer_device_id: DeviceID.id,
            p_course_name: courseName,
            p_num_days: numDays,
            p_players: players.map { .init(name: $0.name, handicap: $0.handicap) },
            p_start_date: dateString,
            p_course_pars: coursePars,
            p_course_handicaps: courseHandicaps,
            p_course_source: courseSource
        )
        let result: RPCResult = try await client
            .rpc("create_club_event", params: params)
            .execute()
            .value

        // Throws if the write fails — better to surface the error than silently create
        // an event with wrong settings.
        try await updateClubEventRules(
            tournamentId: result.id,
            handicapAllowance: handicapAllowance,
            grossLeaderboard: grossLeaderboard,
            grossSkinsEnabled: grossSkinsEnabled,
            netSkinsEnabled: netSkinsEnabled,
            skinsCarryover: skinsCarryover,
            teamPlacesPaid: teamPlacesPaid,
            allowDualTeam: allowDualTeam,
            payoutMode: payoutMode,
            teamNetPerPlayer: teamNetPerPlayer,
            teamGrossPerPlayer: teamGrossPerPlayer,
            grossSkinsPerPlayer: grossSkinsPerPlayer,
            netSkinsPerPlayer: netSkinsPerPlayer,
            teamNetTotal: teamNetTotal,
            teamGrossTotal: teamGrossTotal,
            grossSkinsTotal: grossSkinsTotal,
            netSkinsTotal: netSkinsTotal,
            placePcts: placePcts
        )

        return ClubEventRecord(
            id: result.id,
            code: result.code,
            name: name,
            organizerDeviceId: DeviceID.id,
            courseName: courseName,
            teeSet: nil,
            numDays: numDays,
            status: "active",
            coursePars: coursePars,
            courseHandicaps: courseHandicaps,
            courseSource: courseSource
        )
    }

    func fetchClubEventRules(tournamentId: UUID) async throws -> ClubEventRules? {
        let rows: [ClubEventRules] = try await client
            .from("tournament_rules")
            .select("handicap_allowance,gross_leaderboard,gross_skins_enabled,net_skins_enabled,skins_carryover,team_net_per_player,team_gross_per_player,gross_skins_per_player,net_skins_per_player,team_places_paid,place_pcts,allow_dual_team,payout_mode,team_net_total,team_gross_total,gross_skins_total,net_skins_total")
            .eq("tournament_id", value: tournamentId.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func addClubEventPlayer(tournamentId: UUID, name: String, handicap: Double) async throws -> ClubEventPlayer {
        struct Row: Encodable {
            let tournament_id: String
            let player_name:   String
            let handicap:      Double
        }
        struct InsertResult: Decodable { let id: UUID }
        let row = Row(tournament_id: tournamentId.uuidString,
                      player_name: name,
                      handicap: handicap)
        let result: InsertResult = try await client
            .from("tournament_players")
            .insert(row)
            .select("id")
            .single()
            .execute()
            .value
        return ClubEventPlayer(
            id: result.id,
            tournamentId: tournamentId,
            playerName: name,
            handicap: handicap
        )
    }

    func updateClubEventPlayer(id: UUID, name: String, handicap: Double) async throws {
        struct Row: Encodable {
            let player_name: String
            let handicap:    Double
        }
        try await client
            .from("tournament_players")
            .update(Row(player_name: name, handicap: handicap))
            .eq("id", value: id.uuidString)
            .execute()
    }

    func deleteClubEventPlayer(id: UUID) async throws {
        try await client
            .from("tournament_players")
            .delete()
            .eq("id", value: id.uuidString)
            .execute()
    }

    func batchAddClubEventPlayers(
        tournamentId: UUID,
        players: [(name: String, handicap: Double)]
    ) async throws {
        guard !players.isEmpty else { return }
        struct Row: Encodable {
            let tournament_id: String
            let player_name:   String
            let handicap:      Double
        }
        let rows = players.map {
            Row(tournament_id: tournamentId.uuidString,
                player_name: $0.name,
                handicap: $0.handicap)
        }
        try await client
            .from("tournament_players")
            .insert(rows)
            .execute()
    }

    func updateClubEventRules(
        tournamentId: UUID,
        handicapAllowance: Double,
        grossLeaderboard: Bool,
        grossSkinsEnabled: Bool,
        netSkinsEnabled: Bool,
        skinsCarryover: Bool,
        teamPlacesPaid: Int,
        allowDualTeam: Bool = false,
        payoutMode: String = "per_player",
        teamNetPerPlayer: Double = 0,
        teamGrossPerPlayer: Double = 0,
        grossSkinsPerPlayer: Double = 0,
        netSkinsPerPlayer: Double = 0,
        teamNetTotal: Double = 0,
        teamGrossTotal: Double = 0,
        grossSkinsTotal: Double = 0,
        netSkinsTotal: Double = 0,
        placePcts: [Double] = [50, 30, 20]
    ) async throws {
        struct Row: Encodable {
            let tournament_id:          String
            let handicap_allowance:     Double
            let gross_leaderboard:      Bool
            let gross_skins_enabled:    Bool
            let net_skins_enabled:      Bool
            let skins_carryover:        Bool
            let team_places_paid:       Int
            let allow_dual_team:        Bool
            let payout_mode:            String
            let team_net_per_player:    Double
            let team_gross_per_player:  Double
            let gross_skins_per_player: Double
            let net_skins_per_player:   Double
            let team_net_total:         Double
            let team_gross_total:       Double
            let gross_skins_total:      Double
            let net_skins_total:        Double
            let place_pcts:             [Double]
        }
        let row = Row(
            tournament_id:          tournamentId.uuidString,
            handicap_allowance:     handicapAllowance,
            gross_leaderboard:      grossLeaderboard,
            gross_skins_enabled:    grossSkinsEnabled,
            net_skins_enabled:      netSkinsEnabled,
            skins_carryover:        skinsCarryover,
            team_places_paid:       teamPlacesPaid,
            allow_dual_team:        allowDualTeam,
            payout_mode:            payoutMode,
            team_net_per_player:    teamNetPerPlayer,
            team_gross_per_player:  teamGrossPerPlayer,
            gross_skins_per_player: grossSkinsPerPlayer,
            net_skins_per_player:   netSkinsPerPlayer,
            team_net_total:         teamNetTotal,
            team_gross_total:       teamGrossTotal,
            gross_skins_total:      grossSkinsTotal,
            net_skins_total:        netSkinsTotal,
            place_pcts:             placePcts
        )
        try await client
            .from("tournament_rules")
            .upsert(row, onConflict: "tournament_id")
            .execute()
    }

    func submitClubEventCard(tournamentId: UUID, groupCode: String) async throws {
        struct Params: Encodable {
            let p_tournament_id: String
            let p_group_code:    String
        }
        try await groupScoringClient(groupCode: groupCode)
            .rpc("submit_club_event_card",
                 params: Params(p_tournament_id: tournamentId.uuidString,
                                p_group_code: groupCode))
            .execute()
    }

    func lockClubEvent(tournamentId: UUID) async throws {
        struct Row: Encodable { let status: String }
        try await client
            .from("tournament_events")
            .update(Row(status: "finished"))
            .eq("id", value: tournamentId.uuidString)
            .execute()
    }

    func deleteClubEvent(id: UUID) async throws {
        // tournament_players, tournament_rules, etc. cascade on delete from tournament_events
        try await client.from("tournament_events")
            .delete().eq("id", value: id.uuidString).execute()
    }

    func setupClubEventGroup(
        tournamentId: UUID,
        groupCode:    String,
        startingHole: Int,
        rosterPlayers: [(id: UUID, teams: [String])],
        walkOns:       [(name: String, handicap: Int, teams: [String])]
    ) async throws -> ClubEventSetupResult {
        let params = SetupGroupParams(
            p_tournament_id: tournamentId.uuidString,
            p_group_code:    groupCode,
            p_starting_hole: startingHole,
            p_assignments: rosterPlayers.map {
                SetupGroupParams.Assignment(player_id: $0.id.uuidString, teams: $0.teams)
            },
            p_walkons: walkOns.map {
                SetupGroupParams.WalkOn(name: $0.name, handicap: $0.handicap, teams: $0.teams)
            }
        )
        return try await client
            .rpc("setup_club_event_group", params: params)
            .execute()
            .value
    }

    // MARK: - Group Scorer Client

    private var groupScoringClients: [String: SupabaseClient] = [:]

    private func groupScoringClient(groupCode: String) -> SupabaseClient {
        if let c = groupScoringClients[groupCode] { return c }
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let c = SupabaseClient(
            supabaseURL: SUPABASE_URL,
            supabaseKey: SUPABASE_ANON_KEY,
            options: .init(global: .init(headers: [
                "x-device-id":    DeviceID.id,
                "x-group-code":   groupCode,
                "x-app-version":  buildNumber
            ]))
        )
        groupScoringClients[groupCode] = c
        return c
    }

    // MARK: - Release Player

    func releaseClubEventPlayer(playerId: UUID, groupCode: String?) async throws {
        struct Params: Encodable {
            let p_player_id:  String
            let p_group_code: String?
        }
        try await client
            .rpc("release_club_event_player",
                 params: Params(p_player_id: playerId.uuidString, p_group_code: groupCode))
            .execute()
    }

    // MARK: - Hole Scores

    func upsertClubEventHoleScore(
        tournamentId: UUID,
        playerId:     UUID,
        day:          Int,
        hole:         Int,
        gross:        Int?,
        pickedUp:     Bool,
        groupCode:    String
    ) async throws {
        struct Row: Encodable {
            let tournament_id:        String
            let tournament_player_id: String
            let day:                  Int
            let hole_number:          Int
            let gross_score:          Int?
            let net_score_type:       String?
            let points:               Int
        }
        let row = Row(
            tournament_id:        tournamentId.uuidString,
            tournament_player_id: playerId.uuidString,
            day:                  day,
            hole_number:          hole,
            gross_score:          gross,
            net_score_type:       pickedUp ? "picked_up" : nil,
            points:               0
        )
        try await groupScoringClient(groupCode: groupCode)
            .from("tournament_hole_scores")
            .upsert(row, onConflict: "tournament_player_id,day,hole_number")
            .execute()
    }

    func fetchClubEventGroupScores(
        tournamentId: UUID,
        playerIds:    [UUID]
    ) async throws -> [ClubEventHoleScore] {
        guard !playerIds.isEmpty else { return [] }
        return try await client
            .from("tournament_hole_scores")
            .select("tournament_player_id,day,hole_number,gross_score,net_score_type")
            .eq("tournament_id", value: tournamentId.uuidString)
            .in("tournament_player_id", values: playerIds.map { $0.uuidString })
            .execute()
            .value
    }

    func fetchClubEventAllScores(tournamentId: UUID) async throws -> [ClubEventHoleScore] {
        return try await client
            .from("tournament_hole_scores")
            .select("tournament_player_id,day,hole_number,gross_score,net_score_type")
            .eq("tournament_id", value: tournamentId.uuidString)
            .execute()
            .value
    }

    func fetchClubEventTeams(tournamentId: UUID) async throws -> [ClubEventTeam] {
        return try await client
            .from("tournament_teams")
            .select("id,team_name,tournament_id")
            .eq("tournament_id", value: tournamentId.uuidString)
            .execute()
            .value
    }

    func fetchClubEventTeamMemberships(teamIds: [UUID]) async throws -> [ClubEventTeamMembership] {
        guard !teamIds.isEmpty else { return [] }
        return try await client
            .from("tournament_team_players")
            .select("team_id,tournament_player_id")
            .in("team_id", values: teamIds.map { $0.uuidString })
            .execute()
            .value
    }

    // MARK: - Player changes (Replace / Withdraw / Remove)

    struct ReplacePlayerParams: Encodable {
        let p_tournament_id: String
        let p_old_player_id: String
        let p_new_player_id: String
        let p_group_code:    String?
    }

    @discardableResult
    func replaceClubEventPlayer(tournamentId: UUID, oldPlayerId: UUID,
                                newPlayerId: UUID, groupCode: String?) async throws -> [String: Int] {
        let params = ReplacePlayerParams(
            p_tournament_id: tournamentId.uuidString,
            p_old_player_id: oldPlayerId.uuidString,
            p_new_player_id: newPlayerId.uuidString,
            p_group_code:    groupCode)
        return try await client.rpc("replace_club_event_player", params: params).execute().value
    }

    struct WithdrawPlayerParams: Encodable {
        let p_tournament_id: String
        let p_player_id:     String
    }

    @discardableResult
    func withdrawClubEventPlayer(tournamentId: UUID, playerId: UUID) async throws -> [String: Int] {
        let params = WithdrawPlayerParams(
            p_tournament_id: tournamentId.uuidString,
            p_player_id:     playerId.uuidString)
        return try await client.rpc("withdraw_club_event_player", params: params).execute().value
    }

    struct RemovePlayerParams: Encodable {
        let p_tournament_id: String
        let p_player_id:     String
    }

    @discardableResult
    func removeClubEventPlayerScores(tournamentId: UUID, playerId: UUID) async throws -> [String: Int] {
        let params = RemovePlayerParams(
            p_tournament_id: tournamentId.uuidString,
            p_player_id:     playerId.uuidString)
        return try await client.rpc("remove_club_event_player_scores", params: params).execute().value
    }

    // MARK: - Event Settings

    struct UpdateSettingsParams: Encodable {
        let p_tournament_id:          String
        let p_name:                   String?
        let p_course_name:            String?
        let p_tee_set:                String?
        let p_handicap_allowance:     Double?
        let p_gross_leaderboard:      Bool?
        let p_gross_skins_enabled:    Bool?
        let p_net_skins_enabled:      Bool?
        let p_skins_carryover:        Bool?
        let p_team_net_per_player:    Double?
        let p_team_gross_per_player:  Double?
        let p_gross_skins_per_player: Double?
        let p_net_skins_per_player:   Double?
        let p_team_places_paid:       Int?
        let p_place_pcts:             [Double]?
        let p_allow_dual_team:        Bool?
        let p_payout_mode:            String?
        let p_team_net_total:         Double?
        let p_team_gross_total:       Double?
        let p_gross_skins_total:      Double?
        let p_net_skins_total:        Double?
    }

    func updateClubEventSettings(
        tournamentId: UUID,
        name: String? = nil,
        courseName: String? = nil,
        teeSet: String? = nil,
        handicapAllowance: Double? = nil,
        grossLeaderboard: Bool? = nil,
        grossSkinsEnabled: Bool? = nil,
        netSkinsEnabled: Bool? = nil,
        skinsCarryover: Bool? = nil,
        teamNetPerPlayer: Double? = nil,
        teamGrossPerPlayer: Double? = nil,
        grossSkinsPerPlayer: Double? = nil,
        netSkinsPerPlayer: Double? = nil,
        teamPlacesPaid: Int? = nil,
        placePcts: [Double]? = nil,
        allowDualTeam: Bool? = nil,
        payoutMode: String? = nil,
        teamNetTotal: Double? = nil,
        teamGrossTotal: Double? = nil,
        grossSkinsTotal: Double? = nil,
        netSkinsTotal: Double? = nil
    ) async throws {
        let params = UpdateSettingsParams(
            p_tournament_id:          tournamentId.uuidString,
            p_name:                   name,
            p_course_name:            courseName,
            p_tee_set:                teeSet,
            p_handicap_allowance:     handicapAllowance,
            p_gross_leaderboard:      grossLeaderboard,
            p_gross_skins_enabled:    grossSkinsEnabled,
            p_net_skins_enabled:      netSkinsEnabled,
            p_skins_carryover:        skinsCarryover,
            p_team_net_per_player:    teamNetPerPlayer,
            p_team_gross_per_player:  teamGrossPerPlayer,
            p_gross_skins_per_player: grossSkinsPerPlayer,
            p_net_skins_per_player:   netSkinsPerPlayer,
            p_team_places_paid:       teamPlacesPaid,
            p_place_pcts:             placePcts,
            p_allow_dual_team:        allowDualTeam,
            p_payout_mode:            payoutMode,
            p_team_net_total:         teamNetTotal,
            p_team_gross_total:       teamGrossTotal,
            p_gross_skins_total:      grossSkinsTotal,
            p_net_skins_total:        netSkinsTotal)
        try await client.rpc("update_club_event_settings", params: params).execute()
    }

    struct UpdateHandicapParams: Encodable {
        let p_tournament_id: String
        let p_player_id:     String
        let p_new_handicap:  Double
    }

    func updateClubEventPlayerHandicap(tournamentId: UUID, playerId: UUID,
                                       newHandicap: Double) async throws {
        let params = UpdateHandicapParams(
            p_tournament_id: tournamentId.uuidString,
            p_player_id:     playerId.uuidString,
            p_new_handicap:  newHandicap)
        try await client.rpc("update_club_event_player_handicap", params: params).execute()
    }

    // MARK: - Change Log

    func fetchClubEventChangeLog(tournamentId: UUID) async throws -> [ClubEventChangeLogEntry] {
        try await client
            .from("club_event_change_log")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .order("changed_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - Pick a Pro: Create, Join, Roster

    func createPickAProTournament(
        name: String,
        tourEventName: String,
        tourCourseName: String,
        tourPars: [Int],
        countingRounds: String,
        pointsScale: PickAProPointsScale,
        maxEntries: Int,
        playWindowStart: String?,
        playWindowEnd: String?,
        timeZone: String = TimeZone.current.identifier
    ) async throws -> ClubEventRecord {
        struct ScaleParams: Encodable {
            let bogey_or_worse: Int
            let par: Int
            let birdie: Int
            let eagle: Int
            let albatross: Int
        }
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_name: String
            let p_tour_event_name: String
            let p_tour_course_name: String
            let p_tour_pars: [Int]
            let p_counting_rounds: String
            let p_points_scale: ScaleParams
            let p_max_entries: Int
            let p_play_window_start: String?
            let p_play_window_end: String?
            let p_time_zone: String
        }
        let rows: [ClubEventRecord] = try await client
            .rpc("create_pick_a_pro_tournament", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_name: name,
                p_tour_event_name: tourEventName,
                p_tour_course_name: tourCourseName,
                p_tour_pars: tourPars,
                p_counting_rounds: countingRounds,
                p_points_scale: ScaleParams(
                    bogey_or_worse: pointsScale.bogeyOrWorse,
                    par: pointsScale.par,
                    birdie: pointsScale.birdie,
                    eagle: pointsScale.eagle,
                    albatross: pointsScale.albatross
                ),
                p_max_entries: maxEntries,
                p_play_window_start: playWindowStart,
                p_play_window_end: playWindowEnd,
                p_time_zone: timeZone
            ))
            .execute().value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Tournament creation failed."])
        }
        return record
    }

    func joinPickAProTournament(
        code: String,
        playerName: String,
        handicap: Double,
        homeCourseName: String,
        homeCoursePars: [Int],
        homeCourseHcs: [Int]
    ) async throws -> PickAProPlayerRecord {
        struct Params: Encodable {
            let p_code: String
            let p_player_device_id: String
            let p_player_name: String
            let p_handicap: Double
            let p_home_course_name: String
            let p_home_course_pars: [Int]
            let p_home_course_hcs: [Int]
        }
        let rows: [PickAProPlayerRecord] = try await client
            .rpc("join_pick_a_pro_tournament", params: Params(
                p_code: code.uppercased(),
                p_player_device_id: DeviceID.id,
                p_player_name: playerName,
                p_handicap: handicap,
                p_home_course_name: homeCourseName,
                p_home_course_pars: homeCoursePars,
                p_home_course_hcs: homeCourseHcs
            ))
            .execute().value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Join failed."])
        }
        return record
    }

    func fetchPickAProEvent(id: UUID) async throws -> ClubEventRecord {
        let rows: [ClubEventRecord] = try await client
            .from("tournament_events")
            .select()
            .eq("id", value: id.uuidString)
            .limit(1)
            .execute()
            .value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "Tournament not found."])
        }
        return record
    }

    func fetchPickAProRoster(tournamentId: UUID) async throws -> [PickAProPlayerRecord] {
        try await client
            .from("tournament_players")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .order("player_name")
            .execute()
            .value
    }

    func addPickAProMember(
        tournamentId: UUID,
        name: String,
        handicap: Double,
        homeCourseName: String? = nil,
        homeCoursePars: [Int]? = nil,
        homeCourseHcs: [Int]? = nil
    ) async throws -> PickAProPlayerRecord {
        struct Row: Encodable {
            let tournament_id: String
            let player_name: String
            let handicap: Double
            let home_course_name: String?
            let home_course_pars: [Int]?
            let home_course_hcs: [Int]?
        }
        let rows: [PickAProPlayerRecord] = try await client
            .from("tournament_players")
            .insert(Row(tournament_id: tournamentId.uuidString,
                        player_name: name,
                        handicap: handicap,
                        home_course_name: homeCourseName,
                        home_course_pars: homeCoursePars,
                        home_course_hcs: homeCourseHcs))
            .select()
            .execute()
            .value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Add member failed."])
        }
        return record
    }

    func removePickAProMember(playerId: UUID) async throws {
        try await client
            .from("tournament_players")
            .delete()
            .eq("id", value: playerId.uuidString)
            .execute()
    }

    func setPickAProGroup(playerId: UUID, group: String?) async throws {
        struct Update: Encodable { let pick_a_pro_group: String? }
        try await client
            .from("tournament_players")
            .update(Update(pick_a_pro_group: group))
            .eq("id", value: playerId.uuidString)
            .execute()
    }

    // MARK: - Pick a Pro Pros

    func fetchTournamentPros(tournamentId: UUID) async throws -> [TournamentPro] {
        try await client
            .from("tournament_pros")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .order("name")
            .execute()
            .value
    }

    func addTournamentPro(tournamentId: UUID, name: String) async throws -> TournamentPro {
        struct Row: Encodable {
            let tournament_id: String
            let name: String
        }
        let rows: [TournamentPro] = try await client
            .from("tournament_pros")
            .insert(Row(tournament_id: tournamentId.uuidString, name: name))
            .select()
            .execute()
            .value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Add pro failed."])
        }
        return record
    }

    func deleteTournamentPro(proId: UUID) async throws {
        try await client
            .from("tournament_pros")
            .delete()
            .eq("id", value: proId.uuidString)
            .execute()
    }

    // MARK: - Pick a Pro Pro Scores

    func fetchAllProScores(tournamentId: UUID) async throws -> [ProRoundScore] {
        try await client
            .from("tournament_pro_hole_scores")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .execute()
            .value
    }

    func fetchProRoundScores(tournamentId: UUID, proId: UUID, day: Int) async throws -> [ProRoundScore] {
        try await client
            .from("tournament_pro_hole_scores")
            .select()
            .eq("tournament_id", value: tournamentId.uuidString)
            .eq("pro_id",        value: proId.uuidString)
            .eq("day",           value: day)
            .order("hole_number")
            .execute()
            .value
    }

    // Authorization: upsert_pro_round_scores is SECURITY DEFINER; organizer_device_id
    // is verified server-side before writing any rows.
    func upsertProRoundScores(
        tournamentId: UUID,
        proId: UUID,
        day: Int,
        scores: [ProScoreSubmission],
        withdrewAfterHole: Int?
    ) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_pro_id: String
            let p_day: Int
            let p_scores: [ProScoreSubmission]
            let p_withdrew_after_hole: Int?
        }
        guard !scores.isEmpty else { return }
        try await client
            .rpc("upsert_pro_round_scores", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_pro_id: proId.uuidString,
                p_day: day,
                p_scores: scores,
                p_withdrew_after_hole: withdrewAfterHole
            ))
            .execute()
    }

    func fetchPickAProAllMemberScores(tournamentId: UUID) async throws -> [PickAProAllMemberScore] {
        try await client
            .from("tournament_hole_scores")
            .select("tournament_player_id,day,hole_number,gross_score,pick_up,points")
            .eq("tournament_id", value: tournamentId.uuidString)
            .execute()
            .value
    }

    // Authorization: update_pick_a_pro_play_window is SECURITY DEFINER.
    // The RPC verifies organizer_device_id before updating dates.
    func updatePickAProPlayWindow(tournamentId: UUID, start: Date, end: Date) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_window_start: String
            let p_window_end: String
        }
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withFullDate]
        try await client
            .rpc("update_pick_a_pro_play_window", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_window_start: fmt.string(from: start),
                p_window_end:   fmt.string(from: end)
            ))
            .execute()
    }

    // Authorization: update_pick_a_pro_tour_pars is SECURITY DEFINER.
    // The RPC verifies organizer_device_id and validates 18 pars in range 3–5.
    func updatePickAProTourPars(tournamentId: UUID, tourPars: [Int]) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_tour_pars: [Int]
        }
        try await client
            .rpc("update_pick_a_pro_tour_pars", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_tour_pars: tourPars
            ))
            .execute()
    }

    // Authorization: close_pick_a_pro_tournament is SECURITY DEFINER.
    // The RPC verifies organizer_device_id and blocks if already closed.
    func closePickAProTournament(tournamentId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
        }
        try await client
            .rpc("close_pick_a_pro_tournament", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString
            ))
            .execute()
    }

    func finalizeProScores(tournamentId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
        }
        try await client
            .rpc("finalize_pro_scores", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString
            ))
            .execute()
    }

    func unfinalizeProScores(tournamentId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
        }
        try await client
            .rpc("unfinalize_pro_scores", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString
            ))
            .execute()
    }

    // MARK: - Pick a Pro Assignments

    // Authorization: set_pick_a_pro_assignments is SECURITY DEFINER.
    // The RPC checks `organizer_device_id = p_organizer_device_id` on
    // tournament_events before updating any rows — an unauthorized device
    // receives "Not authorized or tournament not found." at the DB level.
    // DeviceID.id is passed as p_organizer_device_id; the x-device-id
    // global header is NOT used here (SECURITY DEFINER bypasses RLS).
    func saveAssignments(tournamentId: UUID, assignments: [UUID: UUID?]) async throws {
        struct Assignment: Encodable {
            let player_id: String
            let pro_id: String?
        }
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_assignments: [Assignment]
        }
        let list = assignments.map { Assignment(player_id: $0.key.uuidString, pro_id: $0.value?.uuidString) }
        guard !list.isEmpty else { return }
        try await client
            .rpc("set_pick_a_pro_assignments", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_assignments: list
            ))
            .execute()
    }

    func lockAssignments(tournamentId: UUID) async throws {
        struct Row: Encodable { let assignment_locked: Bool }
        try await client
            .from("tournament_events")
            .update(Row(assignment_locked: true))
            .eq("id", value: tournamentId.uuidString)
            .execute()
    }

    func unlockAssignments(tournamentId: UUID) async throws {
        struct Row: Encodable { let assignment_locked: Bool }
        try await client
            .from("tournament_events")
            .update(Row(assignment_locked: false))
            .eq("id", value: tournamentId.uuidString)
            .execute()
    }

    func updateMemberHandicap(tournamentId: UUID, playerId: UUID, handicap: Double) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_player_id: String
            let p_handicap: Double
        }
        try await client
            .rpc("update_member_handicap", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString,
                p_handicap: handicap
            ))
            .execute()
    }

    // MARK: - Pick a Pro Claim

    func submitPickAProClaim(tournamentId: UUID, playerId: UUID) async throws -> PickAProPlayerRecord {
        struct Params: Encodable {
            let p_tournament_id: String
            let p_player_id: String
            let p_device_id: String
        }
        let rows: [PickAProPlayerRecord] = try await client
            .rpc("submit_pick_a_pro_claim", params: Params(
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString,
                p_device_id: DeviceID.id
            ))
            .execute().value
        guard let record = rows.first else {
            throw NSError(domain: "PickAPro", code: 500,
                          userInfo: [NSLocalizedDescriptionKey: "Claim submission failed."])
        }
        return record
    }

    func approvePickAProClaim(tournamentId: UUID, playerId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_player_id: String
        }
        try await client
            .rpc("approve_pick_a_pro_claim", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString
            ))
            .execute()
    }

    func denyPickAProClaim(tournamentId: UUID, playerId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_player_id: String
        }
        try await client
            .rpc("deny_pick_a_pro_claim", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString
            ))
            .execute()
    }

    func unlinkPickAProDevice(tournamentId: UUID, playerId: UUID) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_player_id: String
        }
        try await client
            .rpc("unlink_pick_a_pro_device", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString
            ))
            .execute()
    }

    // MARK: - Pick a Pro Scorecards

    func fetchPickAProMemberCard(playerId: UUID, tournamentId: UUID, day: Int) async throws -> [PickAProMemberHoleScore] {
        try await client
            .from("tournament_hole_scores")
            .select("hole_number,gross_score,pick_up,points")
            .eq("tournament_player_id", value: playerId.uuidString)
            .eq("tournament_id", value: tournamentId.uuidString)
            .eq("day", value: day)
            .order("hole_number")
            .execute()
            .value
    }

    // Authorization: submit_pick_a_pro_card is SECURITY DEFINER.
    // The RPC checks player_device_id = p_player_device_id before writing any rows.
    // DeviceID.id is passed as p_player_device_id; x-device-id header is NOT used here.
    func submitPickAProCard(
        tournamentId: UUID,
        playerId: UUID,
        day: Int,
        scores: [PickAProScoreSubmission]
    ) async throws {
        struct Params: Encodable {
            let p_player_device_id: String
            let p_tournament_id: String
            let p_player_id: String
            let p_day: Int
            let p_scores: [PickAProScoreSubmission]
        }
        try await client
            .rpc("submit_pick_a_pro_card", params: Params(
                p_player_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString,
                p_day: day,
                p_scores: scores
            ))
            .execute()
    }

    // Authorization: unlock_pick_a_pro_card is SECURITY DEFINER.
    // The RPC checks organizer_device_id = p_organizer_device_id before writing.
    func unlockPickAProCard(tournamentId: UUID, playerId: UUID, day: Int) async throws {
        struct Params: Encodable {
            let p_organizer_device_id: String
            let p_tournament_id: String
            let p_player_id: String
            let p_day: Int
        }
        try await client
            .rpc("unlock_pick_a_pro_card", params: Params(
                p_organizer_device_id: DeviceID.id,
                p_tournament_id: tournamentId.uuidString,
                p_player_id: playerId.uuidString,
                p_day: day
            ))
            .execute()
    }

    // MARK: - Pick a Pro Tournaments (list)

    func fetchMyPickAProTournaments(deviceId: String) async throws -> [PickAProTournamentRow] {
        struct PlayerRef: Codable {
            let tournamentId: UUID
            let proId: UUID?
            enum CodingKeys: String, CodingKey {
                case tournamentId = "tournament_id"
                case proId        = "pro_id"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                tournamentId = try  c.decode(UUID.self, forKey: .tournamentId)
                proId        = try? c.decode(UUID.self, forKey: .proId)
            }
        }
        struct TinyEvent: Codable {
            let id: UUID
            let name: String
            let status: String
            let organizerDeviceId: String
            enum CodingKeys: String, CodingKey {
                case id, name, status
                case organizerDeviceId = "organizer_device_id"
            }
        }
        struct TinyPro: Codable {
            let id: UUID
            let name: String
        }

        // 1. My player registrations
        let playerRefs: [PlayerRef] = try await client
            .from("tournament_players")
            .select("tournament_id, pro_id")
            .eq("player_device_id", value: deviceId)
            .execute()
            .value

        let memberTournamentIds = playerRefs.map { $0.tournamentId.uuidString }

        // 2. Events where I'm organizer
        let organizerEvents: [TinyEvent] = try await client
            .from("tournament_events")
            .select("id, name, status, organizer_device_id")
            .eq("format", value: "pick_a_pro")
            .eq("organizer_device_id", value: deviceId)
            .execute()
            .value

        // 3. Events where I'm a player
        var memberEvents: [TinyEvent] = []
        if !memberTournamentIds.isEmpty {
            memberEvents = try await client
                .from("tournament_events")
                .select("id, name, status, organizer_device_id")
                .eq("format", value: "pick_a_pro")
                .in("id", values: memberTournamentIds)
                .execute()
                .value
        }

        // 4. Pro names for assigned pros
        let proIds = playerRefs.compactMap { $0.proId?.uuidString }
        var proNameById: [UUID: String] = [:]
        if !proIds.isEmpty {
            let pros: [TinyPro] = try await client
                .from("tournament_pros")
                .select("id, name")
                .in("id", values: proIds)
                .execute()
                .value
            for pro in pros { proNameById[pro.id] = pro.name }
        }

        var proIdByTournamentId: [UUID: UUID] = [:]
        for ref in playerRefs {
            if let proId = ref.proId { proIdByTournamentId[ref.tournamentId] = proId }
        }

        var seen: Set<UUID> = []
        var result: [PickAProTournamentRow] = []

        func add(_ event: TinyEvent, isOrganizer: Bool) {
            guard !seen.contains(event.id) else { return }
            seen.insert(event.id)
            let proId   = proIdByTournamentId[event.id]
            let proName = proId.flatMap { proNameById[$0] }
            result.append(PickAProTournamentRow(
                id: event.id,
                name: event.name,
                status: event.status,
                isOrganizer: isOrganizer,
                assignedProName: proName
            ))
        }

        for event in organizerEvents { add(event, isOrganizer: true) }
        for event in memberEvents    { add(event, isOrganizer: event.organizerDeviceId == deviceId) }

        return result.sorted { $0.name < $1.name }
    }
}

// Encodable payload for a single best-ball row upsert.
// snake_case property names map directly to Postgres column names.
private struct BestBallHoleRow: Encodable {
    let match_id:    String
    let side:        String
    let team:        String
    let hole:        Int
    let gross_score: Int?
    let pick_up:     Bool
    let handicap:    Int
    let player_hc:   Int?
    let player_name: String?
}
