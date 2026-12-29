import UIKit

// MARK: - Match Board history (persisted in UserDefaults)

struct SavedMatchBoard: Codable {
    let code: String
    let name: String
    let createdAt: TimeInterval
    var organizerToken: String?   // nil for boards joined/watched by others
}

enum MatchBoardStore {
    static let key = "createdMatchBoards"

    static func all() -> [SavedMatchBoard] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let boards = try? JSONDecoder().decode([SavedMatchBoard].self, from: data)
        else { return [] }
        return boards
    }

    static func recent(withinDays days: Int = 30) -> [SavedMatchBoard] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970
        return all().filter { $0.createdAt >= cutoff }
    }

    static func save(code: String, name: String, organizerToken: String? = nil) {
        var current = all()
        current.removeAll { $0.code == code }
        current.insert(SavedMatchBoard(code: code, name: name,
                                       createdAt: Date().timeIntervalSince1970,
                                       organizerToken: organizerToken), at: 0)
        if let data = try? JSONEncoder().encode(Array(current.prefix(50))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func remove(code: String) {
        var current = all()
        current.removeAll { $0.code == code }
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func todaysBoard() -> SavedMatchBoard? {
        all().first { Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0.createdAt)) }
    }
}

// MARK: - Hidden Remote Nassau Matches (local-only list, never touches server)

enum HiddenMatchStore {
    private static let key = "hiddenRemoteMatchIds"

    static func hiddenIds() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func hide(id: String) {
        var ids = Array(hiddenIds())
        guard !ids.contains(id) else { return }
        ids.append(id)
        UserDefaults.standard.set(ids, forKey: key)
    }
}

private var _jebDelegateKey: UInt8 = 0

private final class _JoinEventBoardDelegate: NSObject, UITextFieldDelegate {
    var onReturn: (() -> Void)?
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onReturn?()
        return false
    }
}

enum WolfActions {

    // DB constraint wolf_sessions_group_name_len: char_length(group_name) <= 20
    private static let maxGroupNameLen = 20

    private static func makeGroupName(firstName: String, course: String) -> String {
        let suffixes = ["Country Club", "Golf Club", "Golf Course", " CC", " GC"]
        var shortCourse = course
        for suffix in suffixes {
            if shortCourse.hasSuffix(suffix) {
                shortCourse = String(shortCourse.dropLast(suffix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        let full = "\(firstName) · \(shortCourse)"
        if full.count <= maxGroupNameLen { return full }
        // Trim whitespace first, then cut, then strip any dangling " ·" or trailing space
        let cut = String(full.trimmingCharacters(in: .whitespaces).prefix(maxGroupNameLen))
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"\s*·\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? "\(firstName)'s group" : cut
    }

    // MARK: - Remote Nassau

    static func presentRemoteNassau(from presenter: UIViewController) {
        let pm = PremiumManager.shared
        guard pm.canUse(.remoteNassau) else {
            presenter.present(PaywallViewController(feature: .remoteNassau), animated: true)
            return
        }
        pm.recordUse(.remoteNassau)
        pm.nudgeIfNeeded(for: .remoteNassau, from: presenter)
        let ac = UIAlertController(title: "Remote Match", message: nil, preferredStyle: .actionSheet)

        ac.addAction(UIAlertAction(title: "▶ Start Remote Match", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            startRemoteMatch(from: presenter)
        })
        ac.addAction(UIAlertAction(title: "↩ Join with Code", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            joinRemoteMatch(from: presenter)
        })
        ac.addAction(UIAlertAction(title: "View Matches", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            let vc = RemoteMatchesViewController()
            presenter.navigationController?.pushViewController(vc, animated: true)
        })
        let hasMatch = GameManager.shared.currentGame?.remoteMatchId != nil
        let shareTitle = hasMatch ? "Share Match Code" : "Share Match Code (no active match)"
        let shareAction = UIAlertAction(title: shareTitle, style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            shareMatchCode(from: presenter)
        }
        shareAction.isEnabled = hasMatch
        ac.addAction(shareAction)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = ac.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                    width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        presenter.present(ac, animated: true)
    }


    static func startLiveMatch(from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        guard !blockIfNoRealCourse(g.course.name, from: presenter) else { return }
        let nassau = g.nassauState
        let activePlayers: [(slot: Int, name: String)] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return (slot: idx, name: name)
        }
        let config = RemoteNassauSetupViewController.Config(
            activePlayers: activePlayers,
            initialStake: nassau?.settings.baseStake ?? Double(g.baseGameStake),
            initialPressMode: nassau?.settings.pressMode ?? .auto,
            initialTrigger: nassau?.settings.autoPressTriggerDown ?? 2
        )
        let setupVC = RemoteNassauSetupViewController(config: config)
        setupVC.onConfirm = { [weak presenter] slot, name, stake, pressMode, trigger in
            guard let presenter else { return }
            performCreate(slot: slot, name: name, stake: stake, pressMode: pressMode,
                          trigger: trigger, courseName: g.course.name, from: presenter)
        }
        let nav = UINavigationController(rootViewController: setupVC)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    // Unified entry point: presents a segmented sheet (Nassau 1v1 | Best Ball 2v2).
    static func startRemoteMatch(from presenter: UIViewController) {
        let pm = PremiumManager.shared
        guard pm.canUse(.remoteNassau) else {
            presenter.present(PaywallViewController(feature: .remoteNassau), animated: true)
            return
        }
        pm.recordUse(.remoteNassau)
        pm.nudgeIfNeeded(for: .remoteNassau, from: presenter)
        guard let g = GameManager.shared.currentGame else {
            let alert = UIAlertController(
                title: "No Active Game",
                message: "Start a game first before creating a remote match.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        guard !blockIfNoRealCourse(g.course.name, from: presenter) else { return }
        let nassau = g.nassauState
        let baseStake = nassau?.settings.baseStake ?? Double(g.baseGameStake)

        // Nassau child
        let nassauPlayers: [(slot: Int, name: String)] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : (slot: idx, name: name)
        }
        let nassauConfig = RemoteNassauSetupViewController.Config(
            activePlayers: nassauPlayers,
            initialStake: baseStake,
            initialPressMode: nassau?.settings.pressMode ?? .auto,
            initialTrigger: nassau?.settings.autoPressTriggerDown ?? 2
        )
        let nassauVC = RemoteNassauSetupViewController(config: nassauConfig)
        nassauVC.onConfirm = { [weak presenter] slot, name, stake, pressMode, trigger in
            guard let presenter else { return }
            performCreate(slot: slot, name: name, stake: stake, pressMode: pressMode,
                          trigger: trigger, courseName: g.course.name, from: presenter)
        }

        // Best Ball child — only created when 2+ players are active
        let bbPlayers: [RemoteBestBallSetupViewController.PlayerInfo] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let hc   = g.hcPlayers[safe: idx] ?? 0
            let uuid = g.playerUUIDs[safe: idx]
            return RemoteBestBallSetupViewController.PlayerInfo(slot: idx, name: name, courseHc: hc, uuid: uuid)
        }
        var bestBallVC: RemoteBestBallSetupViewController? = nil
        if bbPlayers.count >= 2 {
            let bbConfig = RemoteBestBallSetupViewController.Config(
                activePlayers: bbPlayers,
                initialStake:  baseStake
            )
            let vc = RemoteBestBallSetupViewController(config: bbConfig)
            vc.onConfirm = { [weak presenter] team1, team2, stake, allowance in
                guard let presenter else { return }
                performBestBallCreate(team1: team1, team2: team2, stake: stake, allowance: allowance,
                                      courseName: bestBallCourseName(for: team1.slot, in: g), from: presenter)
            }
            bestBallVC = vc
        }

        let pickAProVC = PickAProCreateViewController()
        pickAProVC.onCreated = { [weak presenter] record in
            guard let presenter else { return }
            presenter.dismiss(animated: true) {
                let fieldVC = PickAProFieldViewController(event: record)
                presenter.navigationController?.pushViewController(fieldVC, animated: true)
            }
        }

        let container = RemoteMatchSetupViewController(nassauVC: nassauVC, bestBallVC: bestBallVC, pickAProVC: pickAProVC)
        let nav = UINavigationController(rootViewController: container)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    private static func performCreate(slot: Int, name: String, stake: Double,
                                      pressMode: NassauPressMode, trigger: Int,
                                      courseName: String, from presenter: UIViewController) {
        Task {
            do {
                let g = GameManager.shared.currentGame
                var gameTags: [String] = ["nassau", "pairing_v2"]
                if pressMode == .auto { gameTags.append("press_v2") }
                if g?.isNineHoleMatch == true { gameTags.append("holes_9") }
                let hostPars  = g?.courseParToPass ?? []
                let hostHCs   = g?.courseHCToPass  ?? []
                let hostHc    = g?.hcPlayers[safe: slot] ?? 0
                let match = try await SupabaseService.shared.createMatch(
                    courseA: courseName,
                    courseB: "",
                    stake: stake,
                    pressMode: pressMode,
                    trigger: trigger,
                    games: gameTags,
                    playerName: name,
                    parsA: hostPars,
                    hcsA: hostHCs,
                    hostHc: hostHc
                )
                GameManager.shared.update { g in
                    if g.remoteNassauSideMap == nil {
                        var seeded: [String: String] = [:]
                        if let existingSide = g.remoteNassauSide {
                            for id in g.remoteMatchIds { seeded[id] = existingSide }
                            if let single = g.remoteMatchId, !g.remoteMatchIds.contains(single) {
                                seeded[single] = existingSide
                            }
                        }
                        g.remoteNassauSideMap = seeded
                    }
                    g.remoteMatchId    = match.id
                    g.remoteNassauSide = "A"
                    if !g.remoteMatchIds.contains(match.id) { g.remoteMatchIds.append(match.id) }
                    var sideMap = g.remoteNassauSideMap ?? [:]
                    sideMap[match.id] = "A"
                    g.remoteNassauSideMap = sideMap
                    var slotMap = g.remoteNassauLocalSlotMap ?? [:]
                    slotMap[match.id] = slot
                    g.remoteNassauLocalSlotMap = slotMap
                }
                NotificationCenter.default.post(name: NSNotification.Name("RemoteMatchDidStart"), object: nil)
                await MainActor.run {
                    let link = "wolfmore://match?code=\(match.code)"
                    let alert = UIAlertController(
                        title: "Live Match Created",
                        message: "Share this link with your opponent:\n\(link)",
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "Copy Code", style: .default) { _ in
                        UIPasteboard.general.string = match.code
                    })
                    alert.addAction(UIAlertAction(title: "Share", style: .default) { [weak presenter] _ in
                        guard let presenter else { return }
                        let avc = UIActivityViewController(activityItems: [link], applicationActivities: nil)
                        if let pop = avc.popoverPresentationController {
                            pop.sourceView = presenter.view
                            pop.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                    y: presenter.view.bounds.midY,
                                                    width: 0, height: 0)
                            pop.permittedArrowDirections = []
                        }
                        presenter.present(avc, animated: true)
                    })
                    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                    presenter.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { showLiveMatchError(error, from: presenter) }
            }
        }
    }

    private static func showJoinPlayerPicker(code: String, from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }

        let activePlayers: [(slot: Int, name: String)] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return (slot: idx, name: name)
        }

        let myName = (ProfileStore.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard activePlayers.count > 1 else {
            executeJoin(code: code, localSlot: activePlayers.first?.slot ?? 0, from: presenter)
            return
        }

        let picker = UIAlertController(
            title: "Join Remote Match",
            message: "Who is playing this match?",
            preferredStyle: .actionSheet
        )
        for player in activePlayers {
            let isYou = !myName.isEmpty && player.name.localizedCaseInsensitiveCompare(myName) == .orderedSame
            let title = isYou ? "\(player.name) (You)" : player.name
            picker.addAction(UIAlertAction(title: title, style: .default) { [weak presenter] _ in
                guard let presenter else { return }
                executeJoin(code: code, localSlot: player.slot, from: presenter)
            })
        }
        picker.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = picker.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                    width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        presenter.present(picker, animated: true)
    }

    private static func executeJoin(code: String, localSlot: Int, from presenter: UIViewController) {
        Task {
            do {
                let g = GameManager.shared.currentGame
                let joinerCourse = g?.course.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let joinerName   = g?.playerNames[safe: localSlot]?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let joinerHc     = g?.hcPlayers[safe: localSlot] ?? 0
                let joinerPars   = g?.courseParToPass ?? []
                let joinerHCs    = g?.courseHCToPass  ?? []

                // Preview match rules before committing to join.
                let preview = try await SupabaseService.shared.fetchMatch(code: code)

                let accepted = await showJoinConfirmation(
                    preview: preview,
                    joinerName: joinerName,
                    joinerCourse: joinerCourse,
                    joinerHc: joinerHc,
                    from: presenter)
                guard accepted else { return }

                let match = try await SupabaseService.shared.joinMatch(
                    code: code, courseB: joinerCourse, playerName: joinerName,
                    parsB: joinerPars, hcsB: joinerHCs, joinerHc: joinerHc)
                GameManager.shared.update { g in
                    if g.remoteNassauSideMap == nil {
                        var seeded: [String: String] = [:]
                        if let existingSide = g.remoteNassauSide {
                            for id in g.remoteMatchIds { seeded[id] = existingSide }
                            if let single = g.remoteMatchId, !g.remoteMatchIds.contains(single) {
                                seeded[single] = existingSide
                            }
                        }
                        g.remoteNassauSideMap = seeded
                    }
                    g.remoteMatchId    = match.id
                    g.remoteNassauSide = "B"
                    if !g.remoteMatchIds.contains(match.id) { g.remoteMatchIds.append(match.id) }
                    var sideMap = g.remoteNassauSideMap ?? [:]
                    sideMap[match.id] = "B"
                    g.remoteNassauSideMap = sideMap
                    var slotMap = g.remoteNassauLocalSlotMap ?? [:]
                    slotMap[match.id] = localSlot
                    g.remoteNassauLocalSlotMap = slotMap
                }
                NotificationCenter.default.post(name: NSNotification.Name("RemoteMatchDidStart"), object: nil)
                SupabaseService.shared.subscribeToResults(matchId: match.id) { _ in }
                await MainActor.run {
                    let alert = UIAlertController(title: "Joined Match",
                                                  message: "Connected. Scores will sync as they come in.",
                                                  preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                    presenter.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { showLiveMatchError(error, code: code, from: presenter) }
            }
        }
    }

    @MainActor
    private static func showJoinConfirmation(
        preview: MatchRecord,
        joinerName: String,
        joinerCourse: String,
        joinerHc: Int,
        from presenter: UIViewController
    ) async -> Bool {
        await withCheckedContinuation { cont in
            let config = NassauJoinAcceptViewController.Config(
                match:        preview,
                joinerName:   joinerName,
                joinerCourse: joinerCourse,
                joinerHc:     joinerHc
            )
            let vc = NassauJoinAcceptViewController(config: config)
            vc.onAccept  = { cont.resume(returning: true)  }
            vc.onDecline = { cont.resume(returning: false) }
            if let sheet = vc.sheetPresentationController {
                sheet.detents = [.medium()]
                sheet.prefersGrabberVisible = true
            }
            presenter.present(vc, animated: true)
        }
    }

    /// Returns the seat index whose scores feed the given remote match.
    /// Uses the stored per-match selection when available; falls back to myPlayerIndex then 0.
    static func remoteNassauOwnerSlot(matchId: String, game: GameData, myPlayerIndex: Int?) -> Int {
        if let map = game.remoteNassauLocalSlotMap, let slot = map[matchId] { return slot }
        return myPlayerIndex ?? 0
    }

    /// Manual press is not supported in remote Nassau; map it to auto.
    static func normalizeRemotePressMode(_ mode: NassauPressMode) -> NassauPressMode {
        mode == .manual ? .auto : mode
    }

    /// Compact rules summary shown to the joiner.
    /// isV2=true → "Unlimited auto presses at N down · $X per bet" (press_v2 matches).
    static func rulesDescription(stake: Double, pressMode: NassauPressMode, trigger: Int,
                                  isV2: Bool = false) -> String {
        let s = stake == floor(stake) ? "$\(Int(stake))" : String(format: "$%.2f", stake)
        switch normalizeRemotePressMode(pressMode) {
        case .auto:
            return isV2
                ? "Unlimited auto presses at \(trigger) down · \(s) per bet"
                : "\(s) · Auto press at \(trigger) down"
        case .off:
            return "\(s) · No press"
        case .manual:
            return isV2
                ? "Unlimited auto presses at \(trigger) down · \(s) per bet"
                : "\(s) · Auto press at \(trigger) down"
        }
    }

    private static func shareMatchCode(from presenter: UIViewController) {
        guard let matchId = GameManager.shared.currentGame?.remoteMatchId else { return }
        Task {
            do {
                let match = try await SupabaseService.shared.fetchMatch(id: matchId)
                await MainActor.run {
                    let link = "wolfmore://match?code=\(match.code)"
                    let avc = UIActivityViewController(activityItems: [link], applicationActivities: nil)
                    if let pop = avc.popoverPresentationController {
                        pop.sourceView = presenter.view
                        pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                                width: 0, height: 0)
                        pop.permittedArrowDirections = []
                    }
                    presenter.present(avc, animated: true)
                }
            } catch {
                await MainActor.run {
                    let alert = UIAlertController(title: "Error", message: error.localizedDescription,
                                                  preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                    presenter.present(alert, animated: true)
                }
            }
        }
    }

    private static func showLiveMatchError(_ error: Error, code: String? = nil, from presenter: UIViewController) {
        let ns = error as NSError
        let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        print("[LiveMatchError] type=\(type(of: error)) domain=\(ns.domain) code=\(ns.code) underlying=\(underlying.map { "\($0.domain)/\($0.code)" } ?? "nil") desc=\(ns.localizedDescription)")

        func isNetwork(_ e: NSError) -> Bool { e.domain == NSURLErrorDomain }
        let isOurError     = ns.domain == "WolfmoreGolf"
        let isNetworkError = isNetwork(ns) || underlying.map(isNetwork) == true
        let msg: String
        if isOurError      { msg = error.localizedDescription }
        else if isNetworkError { msg = "Couldn't connect. Check your signal and try again." }
        else               { msg = code.map { "Could not find match with code \($0)." } ?? error.localizedDescription }
        let alert = UIAlertController(title: "Live Match Error", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        presenter.present(alert, animated: true)
    }

    // MARK: - Remote Best Ball

    static func startBestBallMatch(from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        guard !blockIfNoRealCourse(g.course.name, from: presenter) else { return }
        let activePlayers: [RemoteBestBallSetupViewController.PlayerInfo] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let hc   = g.hcPlayers[safe: idx] ?? 0
            let uuid = g.playerUUIDs[safe: idx]
            return RemoteBestBallSetupViewController.PlayerInfo(slot: idx, name: name, courseHc: hc, uuid: uuid)
        }
        guard activePlayers.count >= 2 else {
            let alert = UIAlertController(
                title: "Need 2 Players",
                message: "Start a round with at least 2 players to create a Best Ball match.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        let nassau = g.nassauState
        let config = RemoteBestBallSetupViewController.Config(
            activePlayers: activePlayers,
            initialStake:  nassau?.settings.baseStake ?? Double(g.baseGameStake)
        )
        let setupVC = RemoteBestBallSetupViewController(config: config)
        setupVC.onConfirm = { [weak presenter] team1, team2, stake, allowance in
            guard let presenter else { return }
            performBestBallCreate(team1: team1, team2: team2, stake: stake, allowance: allowance,
                                  courseName: bestBallCourseName(for: team1.slot, in: g), from: presenter)
        }
        let nav = UINavigationController(rootViewController: setupVC)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    private static func performBestBallCreate(
        team1:      RemoteBestBallSetupViewController.PlayerInfo,
        team2:      RemoteBestBallSetupViewController.PlayerInfo,
        stake:      Double,
        allowance:  Double,
        courseName: String,
        from presenter: UIViewController
    ) {
        let uuid1 = team1.uuid
        let uuid2 = team2.uuid
        Task {
            do {
                let playing1 = Int((Double(team1.courseHc) * allowance).rounded())
                let playing2 = Int((Double(team2.courseHc) * allowance).rounded())
                let players: [BestBallPlayer] = [
                    BestBallPlayer(side: "A", team: "1", name: team1.name,
                                   courseHc: team1.courseHc, playingHc: playing1,
                                   playerID: uuid1),
                    BestBallPlayer(side: "A", team: "2", name: team2.name,
                                   courseHc: team2.courseHc, playingHc: playing2,
                                   playerID: uuid2)
                ]
                var extraTags: [String] = []
                let gg = GameManager.shared.currentGame
                if gg?.isNineHoleMatch == true { extraTags.append("holes_9") }
                let hostPars = gg?.courseParToPass ?? []
                let hostHCs  = gg?.courseHCToPass  ?? []
                let match = try await SupabaseService.shared.createBestBallMatch(
                    courseA:   courseName,
                    stake:     stake,
                    allowance: allowance,
                    players:   players,
                    hostName:  team1.name,
                    extraTags: extraTags,
                    parsA:     hostPars.isEmpty ? nil : hostPars,
                    hcsA:      hostHCs.isEmpty  ? nil : hostHCs
                )
                GameManager.shared.update { g in
                    if g.remoteNassauSideMap == nil {
                        var seeded: [String: String] = [:]
                        if let existingSide = g.remoteNassauSide {
                            for id in g.remoteMatchIds { seeded[id] = existingSide }
                            if let single = g.remoteMatchId, !g.remoteMatchIds.contains(single) {
                                seeded[single] = existingSide
                            }
                        }
                        g.remoteNassauSideMap = seeded
                    }
                    g.remoteMatchId    = match.id
                    g.remoteNassauSide = "A"
                    if !g.remoteMatchIds.contains(match.id) { g.remoteMatchIds.append(match.id) }
                    var sideMap = g.remoteNassauSideMap ?? [:]
                    sideMap[match.id] = "A"
                    g.remoteNassauSideMap = sideMap
                    var slotMap = g.remoteNassauLocalSlotMap ?? [:]
                    slotMap[match.id] = team1.slot
                    g.remoteNassauLocalSlotMap = slotMap
                    // Store UUID → team mapping so GameViewController can auto-submit scores
                    var teamMap: [String: String] = [:]
                    if let u1 = uuid1 { teamMap[u1.uuidString] = "1" }
                    if let u2 = uuid2 { teamMap[u2.uuidString] = "2" }
                    if !teamMap.isEmpty { g.remoteBestBallTeamMap[match.id] = teamMap }
                }
                if let g = GameManager.shared.currentGame {
                    BestBallSyncQueue.shared.enqueueBackfill(for: g)
                    Task { await BestBallSyncQueue.shared.flush() }
                }
                NotificationCenter.default.post(name: NSNotification.Name("RemoteMatchDidStart"), object: nil)
                await MainActor.run {
                    let link = "wolfmore://match?code=\(match.code)"
                    let alert = UIAlertController(
                        title: "Best Ball Match Created",
                        message: "Share this code with your opponents:\n\(link)",
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "Copy Code", style: .default) { _ in
                        UIPasteboard.general.string = match.code
                    })
                    alert.addAction(UIAlertAction(title: "Share", style: .default) { [weak presenter] _ in
                        guard let presenter else { return }
                        let avc = UIActivityViewController(activityItems: [link], applicationActivities: nil)
                        if let pop = avc.popoverPresentationController {
                            pop.sourceView = presenter.view
                            pop.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                    y: presenter.view.bounds.midY,
                                                    width: 0, height: 0)
                            pop.permittedArrowDirections = []
                        }
                        presenter.present(avc, animated: true)
                    })
                    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                    presenter.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { showLiveMatchError(error, from: presenter) }
            }
        }
    }

    // Single join entry point: fetches match, routes to Nassau or Best Ball join based on games tag.
    static func joinRemoteMatch(from presenter: UIViewController) {
        let pm = PremiumManager.shared
        guard pm.canUse(.remoteNassau) else {
            presenter.present(PaywallViewController(feature: .remoteNassau), animated: true)
            return
        }
        pm.recordUse(.remoteNassau)
        pm.nudgeIfNeeded(for: .remoteNassau, from: presenter)
        let prompt = UIAlertController(
            title: "Join Match or Tournament",
            message: "Enter the 6-character code",
            preferredStyle: .alert
        )
        prompt.addTextField { tf in
            tf.placeholder            = "WOLF42"
            tf.autocapitalizationType = .allCharacters
        }
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        prompt.addAction(UIAlertAction(title: "Next", style: .default) { [weak presenter] _ in
            guard let presenter,
                  let code = prompt.textFields?.first?.text?
                      .trimmingCharacters(in: .whitespacesAndNewlines),
                  !code.isEmpty else { return }
            routeJoin(code: code, from: presenter)
        })
        presenter.present(prompt, animated: true)
    }

    static func routeJoin(code: String, from presenter: UIViewController) {
        Task {
            // Try remote_matches first (Nassau / Best Ball)
            if let match = try? await SupabaseService.shared.fetchMatch(code: code) {
                await MainActor.run {
                    let g          = GameManager.shared.currentGame
                    let courseName = g?.course.name ?? ""
                    guard !blockIfNoRealCourse(courseName, from: presenter) else { return }

                    let hostIsNine   = match.games?.contains("holes_9") ?? false
                    let joinerIsNine = g?.isNineHoleMatch ?? false
                    if hostIsNine != joinerIsNine {
                        let hostDesc   = hostIsNine   ? "9-hole" : "18-hole"
                        let joinerDesc = joinerIsNine ? "9-hole" : "18-hole"
                        let alert = UIAlertController(
                            title: "Incompatible Round Length",
                            message: "The host is playing an \(hostDesc) match but you have an \(joinerDesc) round set up. Match your round length before joining.",
                            preferredStyle: .alert)
                        alert.addAction(UIAlertAction(title: "OK", style: .default))
                        presenter.present(alert, animated: true)
                        return
                    }

                    if match.games?.contains("best_ball_v1") == true {
                        showBestBallJoinVC(match: match, from: presenter)
                    } else {
                        showJoinPlayerPicker(code: code, from: presenter)
                    }
                }
                return
            }

            // Try tournament_events (Pick a Pro)
            if let event = try? await SupabaseService.shared.fetchClubEvent(code: code),
               event.format == "pick_a_pro" {
                await MainActor.run {
                    let vc = ClubEventJoinViewController(prefillCode: code)
                    let nav = UINavigationController(rootViewController: vc)
                    presenter.present(nav, animated: true)
                }
                return
            }

            await MainActor.run {
                let err = NSError(domain: "WolfmoreGolf", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "No match or tournament found with code \(code)."
                ])
                showLiveMatchError(err, code: code, from: presenter)
            }
        }
    }

    @MainActor
    private static func showBestBallJoinVC(match: MatchRecord, from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        let activePlayers: [RemoteBestBallSetupViewController.PlayerInfo] = (0..<MAX_PLAYERS).compactMap { idx in
            guard idx < g.playerActivated.count, g.playerActivated[idx],
                  idx < g.playerNames.count else { return nil }
            let name = g.playerNames[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let hc   = g.hcPlayers[safe: idx] ?? 0
            let uuid = g.playerUUIDs[safe: idx]
            return RemoteBestBallSetupViewController.PlayerInfo(slot: idx, name: name, courseHc: hc, uuid: uuid)
        }
        guard activePlayers.count >= 2 else {
            let alert = UIAlertController(
                title: "Need 2 Players",
                message: "Start a round with at least 2 players to join a Best Ball match.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presenter.present(alert, animated: true)
            return
        }
        let config = RemoteBestBallJoinViewController.Config(
            match:         match,
            activePlayers: activePlayers,
            joinerCourse:  bestBallCourseName(for: activePlayers[0].slot, in: g)
        )
        let joinVC = RemoteBestBallJoinViewController(config: config)
        joinVC.onConfirm = { [weak presenter] team1, team2 in
            guard let presenter else { return }
            executeJoinBestBall(match: match, team1: team1, team2: team2,
                                course: bestBallCourseName(for: team1.slot, in: g),
                                allowance: match.hcAllowance ?? 1.0, from: presenter)
        }
        let nav = UINavigationController(rootViewController: joinVC)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    private static func executeJoinBestBall(
        match:     MatchRecord,
        team1:     RemoteBestBallSetupViewController.PlayerInfo,
        team2:     RemoteBestBallSetupViewController.PlayerInfo,
        course:    String,
        allowance: Double,
        from presenter: UIViewController
    ) {
        let uuid1 = team1.uuid
        let uuid2 = team2.uuid
        Task {
            do {
                let playing1 = Int((Double(team1.courseHc) * allowance).rounded())
                let playing2 = Int((Double(team2.courseHc) * allowance).rounded())
                let players: [BestBallPlayer] = [
                    BestBallPlayer(side: "B", team: "1", name: team1.name,
                                   courseHc: team1.courseHc, playingHc: playing1,
                                   playerID: uuid1),
                    BestBallPlayer(side: "B", team: "2", name: team2.name,
                                   courseHc: team2.courseHc, playingHc: playing2,
                                   playerID: uuid2)
                ]
                let joinerPars = GameManager.shared.currentGame?.courseParToPass ?? []
                let joinerHCs  = GameManager.shared.currentGame?.courseHCToPass  ?? []
                let joined = try await SupabaseService.shared.joinBestBallMatch(
                    code:    match.code,
                    courseB: course,
                    players: players,
                    parsB:   joinerPars.isEmpty ? nil : joinerPars,
                    hcsB:    joinerHCs.isEmpty  ? nil : joinerHCs
                )
                GameManager.shared.update { g in
                    if g.remoteNassauSideMap == nil {
                        var seeded: [String: String] = [:]
                        if let existingSide = g.remoteNassauSide {
                            for id in g.remoteMatchIds { seeded[id] = existingSide }
                            if let single = g.remoteMatchId, !g.remoteMatchIds.contains(single) {
                                seeded[single] = existingSide
                            }
                        }
                        g.remoteNassauSideMap = seeded
                    }
                    g.remoteMatchId    = joined.id
                    g.remoteNassauSide = "B"
                    if !g.remoteMatchIds.contains(joined.id) { g.remoteMatchIds.append(joined.id) }
                    var sideMap = g.remoteNassauSideMap ?? [:]
                    sideMap[joined.id] = "B"
                    g.remoteNassauSideMap = sideMap
                    var slotMap = g.remoteNassauLocalSlotMap ?? [:]
                    slotMap[joined.id] = team1.slot
                    g.remoteNassauLocalSlotMap = slotMap
                    var teamMap: [String: String] = [:]
                    if let u1 = uuid1 { teamMap[u1.uuidString] = "1" }
                    if let u2 = uuid2 { teamMap[u2.uuidString] = "2" }
                    if !teamMap.isEmpty { g.remoteBestBallTeamMap[joined.id] = teamMap }
                }
                if let g = GameManager.shared.currentGame {
                    BestBallSyncQueue.shared.enqueueBackfill(for: g)
                    Task { await BestBallSyncQueue.shared.flush() }
                }
                NotificationCenter.default.post(name: NSNotification.Name("RemoteMatchDidStart"), object: nil)
                await MainActor.run {
                    let alert = UIAlertController(title: "Joined Match",
                                                  message: "Connected. Scores will sync as they come in.",
                                                  preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                    presenter.present(alert, animated: true)
                }
            } catch {
                await MainActor.run { showLiveMatchError(error, from: presenter) }
            }
        }
    }

    // MARK: - Course guard

    /// Returns true (and presents an alert) when the current course is the "WolfMore"
    /// placeholder.  Both Best Ball and Nassau require a real course — hole handicaps are
    /// needed to rank and pair holes correctly.
    @discardableResult
    private static func blockIfNoRealCourse(_ courseName: String, from presenter: UIViewController) -> Bool {
        guard courseName == "WolfMore" || courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        let alert = UIAlertController(
            title: "Course Required",
            message: "Select your course before starting a Remote Match — hole handicaps are needed to pair holes.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter.present(alert, animated: true)
        return true
    }

    // MARK: - Best Ball helpers

    // Returns "Course Name" or "Course Name (Tee Set)" for the given player slot.
    // Returns "" when no course has been selected (name is the "WolfMore" placeholder).
    private static func bestBallCourseName(for slot: Int, in g: GameData) -> String {
        let name = g.course.name
        guard name != "WolfMore", !name.isEmpty else { return "" }
        let idx = g.playerTeeSetIndex[safe: slot] ?? 0
        if idx > 0, let tee = g.course.teeSets[safe: idx - 1] {
            return "\(name) (\(tee.name))"
        }
        return name
    }

    // MARK: - Match play gate helpers

    private static func presentMatchPlayWarning(gameTypeName: String, hasHolesScored: Bool,
                                                from presenter: UIViewController,
                                                switchAction: @escaping () -> Void) {
        var msg = "This event board is for match play. Your round is set to \(gameTypeName).\n\nSwitch to match play to set up teams, then you'll be linked to the board."
        if hasHolesScored {
            msg += "\n\nNote: switching game type applies to remaining holes only."
        }
        let alert = UIAlertController(title: "Match Play Required", message: msg, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Switch to Match Play", style: .default) { _ in switchAction() })
        presenter.present(alert, animated: true)
    }

    private static func openMatchPlaySettings(from presenter: UIViewController, completion: @escaping () -> Void) {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let vc = sb.instantiateViewController(withIdentifier: "GameSettingsViewController") as? GameSettingsViewController else { return }
        vc.gameData = GameManager.shared.currentGame
        vc.onPop = {
            guard GameManager.shared.currentGame?.resolvedGameType.isMatchPlay == true else { return }
            completion()
        }
        presenter.navigationController?.pushViewController(vc, animated: true)
    }

    private static func executeGoLiveTask(names: [String], course: String, handicaps: [Int],
                                          nineHole: Bool, nineHoleStart: Int,
                                          groupName: String?, eventCode: String?,
                                          autoShare: Bool = false,
                                          from presenter: UIViewController) {
        Task {
            do {
                let (sessionId, code, token) = try await SupabaseService.shared.createWolfSession(
                    playerNames: names,
                    courseName: course,
                    groupName: groupName,
                    playerHandicaps: handicaps,
                    nineHoleMatch: nineHole,
                    nineHoleStartingHole: nineHoleStart
                )
                GameManager.shared.update { g in
                    g.liveSessionId        = sessionId
                    g.liveSessionCode      = code
                    g.liveCreatorToken     = token
                    g.liveSessionGroupName = groupName
                }
                if let evCode = eventCode {
                    do {
                        try await SupabaseService.shared.linkSessionToEvent(
                            sessionId: sessionId,
                            creatorToken: token,
                            eventCode: evCode
                        )
                        GameManager.shared.update { g in g.liveLinkedEventCode = evCode }
                        if GameManager.shared.currentGame?.resolvedGameType.isMatchPlay == false {
                            try? await SupabaseService.shared.publishMatchStatus(
                                sessionId: sessionId, creatorToken: token,
                                matchStatus: "Not playing match play", holesPlayed: 0)
                        }
                        let boardName = (try? await SupabaseService.shared.fetchLiveEvent(code: evCode))?.name ?? evCode
                        MatchBoardStore.save(code: evCode, name: boardName)
                    } catch {
                        print("WARN linkSessionToEvent at launch: \(error)")
                    }
                }
                GameManager.shared.saveCurrent()
                await MainActor.run {
                    NotificationCenter.default.post(name: .reloadUI, object: nil)
                    if autoShare {
                        let link = "wolfmore://watch?code=\(code)"
                        let msg  = "Follow my round at \(course) live in WolfMore Golf. Code: \(code)"
                        let av = UIActivityViewController(activityItems: [msg, link], applicationActivities: nil)
                        if let pop = av.popoverPresentationController {
                            pop.sourceView = presenter.view
                            pop.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                    y: presenter.view.bounds.midY, width: 0, height: 0)
                            pop.permittedArrowDirections = []
                        }
                        presenter.present(av, animated: true)
                    } else {
                        showGoLiveCreatedAlert(code: code, from: presenter)
                    }
                }
            } catch {
                print("[GoLive] failed: \(error)")
                await MainActor.run {
                    #if DEBUG
                    let msg = "Couldn't go live. Please try again.\n\n[DEBUG] \(error)"
                    #else
                    let msg = "Couldn't go live. Please try again."
                    #endif
                    let a = UIAlertController(title: "Go Live Failed",
                                              message: msg,
                                              preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "OK", style: .default))
                    presenter.present(a, animated: true)
                }
            }
        }
    }

    static func executeLinkTask(sessionId: String, token: String, evCode: String,
                                        from presenter: UIViewController) {
        Task {
            do {
                try await SupabaseService.shared.linkSessionToEvent(
                    sessionId: sessionId, creatorToken: token, eventCode: evCode)
                GameManager.shared.update { g in g.liveLinkedEventCode = evCode }
                if GameManager.shared.currentGame?.resolvedGameType.isMatchPlay == false {
                    try? await SupabaseService.shared.publishMatchStatus(
                        sessionId: sessionId, creatorToken: token,
                        matchStatus: "Not playing match play", holesPlayed: 0)
                }
                let boardName = (try? await SupabaseService.shared.fetchLiveEvent(code: evCode))?.name ?? evCode
                MatchBoardStore.save(code: evCode, name: boardName)
                GameManager.shared.saveCurrent()
                await MainActor.run {
                    let a = UIAlertController(title: "Linked",
                                              message: "Session linked to event board \(evCode).",
                                              preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "OK", style: .default))
                    presenter.present(a, animated: true)
                }
            } catch {
                await MainActor.run {
                    let a = UIAlertController(title: "Link Failed",
                                              message: error.localizedDescription,
                                              preferredStyle: .alert)
                    a.addAction(UIAlertAction(title: "OK", style: .default))
                    presenter.present(a, animated: true)
                }
            }
        }
    }

    // MARK: - Go Live

    static func presentGoLive(from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }

        // Gate only when starting a new session; managing an existing one is always allowed
        if g.liveSessionId == nil {
            let pm = PremiumManager.shared
            guard pm.canUse(.liveWolf) else {
                presenter.present(PaywallViewController(feature: .liveWolf), animated: true)
                return
            }
            pm.recordUse(.liveWolf)
            pm.nudgeIfNeeded(for: .liveWolf, from: presenter)
        }

        if let sessionId = g.liveSessionId {
            let code      = g.liveSessionCode ?? ""
            let groupName = g.liveSessionGroupName
            let boardStatus = g.liveLinkedEventCode.map { "Event Board: \($0)" } ?? "Not on an Event Board"
            let msgParts = [groupName, code.isEmpty ? nil : "Code: \(code)", boardStatus].compactMap { $0 }
            let menu = UIAlertController(
                title: "You're Live",
                message: msgParts.joined(separator: "\n"),
                preferredStyle: .actionSheet
            )
            if !code.isEmpty {
                menu.addAction(UIAlertAction(title: "Share Code", style: .default) { [weak presenter] _ in
                    guard let presenter else { return }
                    let link = "wolfmore://watch?code=\(code)"
                    let av = UIActivityViewController(activityItems: [link], applicationActivities: nil)
                    presenter.present(av, animated: true)
                })
                menu.addAction(UIAlertAction(title: "Copy Code", style: .default) { _ in
                    UIPasteboard.general.string = code
                })
            }
            if g.liveLinkedEventCode == nil {
                menu.addAction(UIAlertAction(title: "Join an Event Board…", style: .default) { [weak presenter] _ in
                    guard let presenter else { return }
                    linkToMatchBoardAction(sessionId: sessionId, creatorToken: g.liveCreatorToken, from: presenter)
                })
            } else {
                let evCode = g.liveLinkedEventCode!
                menu.addAction(UIAlertAction(title: "Leave Event Board (\(evCode))", style: .default) { [weak presenter] _ in
                    guard let presenter else { return }
                    unlinkFromMatchBoardAction(sessionId: sessionId, creatorToken: g.liveCreatorToken, from: presenter)
                })
            }
            menu.addAction(UIAlertAction(title: "Start an Event Board…", style: .default) { [weak presenter] _ in
                guard let presenter else { return }
                createMatchBoardAction(from: presenter)
            })
            menu.addAction(UIAlertAction(title: "Stop Live", style: .destructive) { [weak presenter] _ in
                guard let presenter else { return }
                if let evCode = g.liveLinkedEventCode {
                    let confirm = UIAlertController(
                        title: "Stop Live",
                        message: "This will also remove your group from event board \(evCode).",
                        preferredStyle: .alert
                    )
                    confirm.addAction(UIAlertAction(title: "Stop Live", style: .destructive) { _ in
                        stopLiveSession(id: sessionId, from: presenter)
                    })
                    confirm.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                    presenter.present(confirm, animated: true)
                } else {
                    stopLiveSession(id: sessionId, from: presenter)
                }
            })
            menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            if let pop = menu.popoverPresentationController {
                pop.sourceView = presenter.view
                pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                        width: 0, height: 0)
                pop.permittedArrowDirections = []
            }
            presenter.present(menu, animated: true)
        } else {
            let names = (0..<g.activePlayerLimit).compactMap { s -> String? in
                guard g.playerActivated[safe: s] == true else { return nil }
                return g.playerNames[safe: s] ?? ""
            }
            let handicaps = (0..<g.activePlayerLimit).compactMap { s -> Int? in
                guard g.playerActivated[safe: s] == true else { return nil }
                return g.hcPlayers[safe: s] ?? 0
            }
            let course       = g.course.name.isEmpty ? "Custom Course" : g.course.name
            let nineHole     = g.isNineHoleMatch
            let nineHoleStart = g.nineHoleStartingHole

            let prefillBoardCode = MatchBoardStore.todaysBoard()?.code ?? ""
            let namePrompt = UIAlertController(
                title: "Go Live",
                message: "Broadcast your game for others to watch.\n\nGroup name (optional) · Event board code (leave blank if none)\n\nGot a code from the organizer? Enter it below to appear on their event board.",
                preferredStyle: .alert
            )
            namePrompt.addTextField { tf in
                tf.placeholder        = "Group name, e.g. \(course)"
                tf.returnKeyType      = .next
                tf.clearButtonMode    = .whileEditing
                NotificationCenter.default.addObserver(
                    forName: UITextField.textDidChangeNotification,
                    object: tf,
                    queue: .main
                ) { _ in
                    if let t = tf.text, t.count > maxGroupNameLen { tf.text = String(t.prefix(maxGroupNameLen)) }
                }
            }
            namePrompt.addTextField { tf in
                tf.placeholder            = "Event board code, e.g. EABC123"
                tf.text                   = prefillBoardCode
                tf.autocapitalizationType = .allCharacters
                tf.autocorrectionType     = .no
                tf.returnKeyType          = .done
                NotificationCenter.default.addObserver(
                    forName: UITextField.textDidChangeNotification,
                    object: tf,
                    queue: .main
                ) { _ in
                    if let t = tf.text { tf.text = String(t.prefix(7)).uppercased() }
                }
            }
            namePrompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            namePrompt.addAction(UIAlertAction(title: "Go Live", style: .default) { [weak presenter] _ in
                guard let presenter else { return }
                var raw = namePrompt.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if raw.count > maxGroupNameLen { raw = String(raw.prefix(maxGroupNameLen)) }
                let groupName: String? = raw.isEmpty ? nil : raw
                let eventCodeRaw = (namePrompt.textFields?[1].text ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let eventCodeEntry: String? = eventCodeRaw.isEmpty ? nil : eventCodeRaw

                // If a board code was entered and game isn't match play (or 6-Point, which can broadcast freely), warn first
                if let evCode = eventCodeEntry,
                   let g = GameManager.shared.currentGame,
                   !g.resolvedGameType.isMatchPlay,
                   g.resolvedGameType != .sixPointScotch {
                    let hasHoles = g.holeCommitted.contains(true)
                    presentMatchPlayWarning(gameTypeName: g.resolvedGameType.displayName,
                                           hasHolesScored: hasHoles, from: presenter) {
                        openMatchPlaySettings(from: presenter) {
                            executeGoLiveTask(names: names, course: course, handicaps: handicaps,
                                              nineHole: nineHole, nineHoleStart: nineHoleStart,
                                              groupName: groupName, eventCode: evCode, from: presenter)
                        }
                    }
                    return
                }

                executeGoLiveTask(names: names, course: course, handicaps: handicaps,
                                  nineHole: nineHole, nineHoleStart: nineHoleStart,
                                  groupName: groupName, eventCode: eventCodeEntry, from: presenter)
            })
            presenter.present(namePrompt, animated: true)
        }
    }

    static func startLiveWithEventCode(_ eventCode: String, from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        guard g.liveSessionId == nil else { return }

        let names = (0..<g.activePlayerLimit).compactMap { s -> String? in
            guard g.playerActivated[safe: s] == true else { return nil }
            return g.playerNames[safe: s] ?? ""
        }
        let handicaps = (0..<g.activePlayerLimit).compactMap { s -> Int? in
            guard g.playerActivated[safe: s] == true else { return nil }
            return g.hcPlayers[safe: s] ?? 0
        }
        let course       = g.course.name.isEmpty ? "Custom Course" : g.course.name
        let firstName    = names.first(where: { !$0.isEmpty }) ?? "Group"
        let groupName    = makeGroupName(firstName: firstName, course: course)
        let nineHole     = g.isNineHoleMatch
        let nineHoleStart = g.nineHoleStartingHole

        executeGoLiveTask(names: names, course: course, handicaps: handicaps,
                          nineHole: nineHole, nineHoleStart: nineHoleStart,
                          groupName: groupName, eventCode: eventCode, from: presenter)
    }

    // MARK: - Mid-round Join Event Board (#3)

    static func presentJoinEventBoard(from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        let isAlreadyLive = g.liveSessionId != nil

        if !isAlreadyLive {
            let pm = PremiumManager.shared
            guard pm.canUse(.liveWolf) else {
                presenter.present(PaywallViewController(feature: .liveWolf), animated: true)
                return
            }
            pm.recordUse(.liveWolf)
            pm.nudgeIfNeeded(for: .liveWolf, from: presenter)
        }

        let prompt = UIAlertController(
            title: "Join Event Board",
            message: "Enter the 7-character event board code from the organizer.",
            preferredStyle: .alert
        )

        // Shared join logic — called from both the action handler and the return key
        let doJoin: (String) -> Void = { [weak presenter] evCode in
            guard let presenter else { return }
            let g = GameManager.shared.currentGame
            if isAlreadyLive {
                guard let sessionId = g?.liveSessionId, let token = g?.liveCreatorToken else { return }
                if g?.resolvedGameType.isMatchPlay == false,
                   g?.resolvedGameType != .sixPointScotch {
                    let hasHoles = g?.holeCommitted.contains(true) ?? false
                    let typeName = g?.resolvedGameType.displayName ?? ""
                    presentMatchPlayWarning(gameTypeName: typeName, hasHolesScored: hasHoles, from: presenter) {
                        openMatchPlaySettings(from: presenter) {
                            executeLinkTask(sessionId: sessionId, token: token, evCode: evCode, from: presenter)
                        }
                    }
                    return
                }
                executeLinkTask(sessionId: sessionId, token: token, evCode: evCode, from: presenter)
            } else {
                startLiveWithEventCode(evCode, from: presenter)
            }
        }

        // Join action — starts disabled; enabled once field reaches exactly 7 chars
        let joinAction = UIAlertAction(title: "Join", style: .default) { [weak prompt] _ in
            let evCode = (prompt?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard evCode.count == 7 else { return }
            doJoin(evCode)
        }
        joinAction.isEnabled = false

        // Delegate handles the Done/Return key on the keyboard
        let tfDelegate = _JoinEventBoardDelegate()
        tfDelegate.onReturn = { [weak prompt, weak presenter] in
            let evCode = (prompt?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard evCode.count == 7, let presenter else { return }
            prompt?.dismiss(animated: true) { doJoin(evCode) }
        }

        prompt.addTextField { [weak joinAction] tf in
            tf.placeholder            = "e.g. EABC123"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType     = .no
            tf.returnKeyType          = .done
            tf.delegate               = tfDelegate
            NotificationCenter.default.addObserver(
                forName: UITextField.textDidChangeNotification,
                object: tf,
                queue: .main
            ) { [weak joinAction, weak tf] _ in
                let raw = (tf?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let capped = String(raw.prefix(7))
                if tf?.text != capped { tf?.text = capped }
                joinAction?.isEnabled = capped.count == 7
            }
        }

        // Retain the delegate for the alert's lifetime
        objc_setAssociatedObject(prompt, &_jebDelegateKey, tfDelegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        // Action order: Join (bold/preferred), Cancel
        prompt.addAction(joinAction)
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        prompt.preferredAction = joinAction

        presenter.present(prompt, animated: true)
    }

    // MARK: - Go Live options sheet (shown when not yet live)

    static func presentGoLiveOptions(from presenter: UIViewController) {
        guard let g = GameManager.shared.currentGame else { return }
        let pm = PremiumManager.shared
        guard pm.canUse(.liveWolf) else {
            presenter.present(PaywallViewController(feature: .liveWolf), animated: true)
            return
        }
        pm.recordUse(.liveWolf)
        pm.nudgeIfNeeded(for: .liveWolf, from: presenter)

        let sheet = UIAlertController(title: "Go Live", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(
            title: "Join an Event Board\nHave a code from the organizer",
            style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            presentJoinEventBoard(from: presenter)
        })
        sheet.addAction(UIAlertAction(title: "Just Let Friends Watch", style: .default) { [weak presenter] _ in
            guard let presenter, let g = GameManager.shared.currentGame else { return }
            let names = (0..<g.activePlayerLimit).compactMap { s -> String? in
                guard g.playerActivated[safe: s] == true else { return nil }
                return g.playerNames[safe: s] ?? ""
            }
            let handicaps = (0..<g.activePlayerLimit).compactMap { s -> Int? in
                guard g.playerActivated[safe: s] == true else { return nil }
                return g.hcPlayers[safe: s] ?? 0
            }
            let course    = g.course.name.isEmpty ? "Custom Course" : g.course.name
            let firstName = names.first(where: { !$0.isEmpty }) ?? "Group"
            executeGoLiveTask(names: names, course: course, handicaps: handicaps,
                              nineHole: g.isNineHoleMatch, nineHoleStart: g.nineHoleStartingHole,
                              groupName: makeGroupName(firstName: firstName, course: course),
                              eventCode: nil, autoShare: true, from: presenter)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                    width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        presenter.present(sheet, animated: true)
    }

    private static func stopLiveSession(id: String, from presenter: UIViewController) {
        Task {
            do {
                try await SupabaseService.shared.archiveWolfSession(id: id)
            } catch {
                print("ERROR archiveWolfSession: \(error)")
            }
            GameManager.shared.update { g in
                g.liveSessionId        = nil
                g.liveSessionCode      = nil
                g.liveCreatorToken     = nil
                g.liveSessionGroupName = nil
                g.liveLinkedEventCode  = nil
            }
            GameManager.shared.saveCurrent()
            await MainActor.run {
                NotificationCenter.default.post(name: .reloadUI, object: nil)
            }
        }
    }

    static func createMatchBoardAction(from presenter: UIViewController) {
        let prompt = UIAlertController(
            title: "Start an Event Board",
            message: "Give the board a name. You'll get a code to share with scorers and viewers.",
            preferredStyle: .alert
        )
        prompt.addTextField { tf in
            tf.placeholder     = "e.g. Saturday Match Play"
            tf.returnKeyType   = .done
            tf.clearButtonMode = .whileEditing
        }
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        prompt.addAction(UIAlertAction(title: "Create", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            let name = (prompt.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let code = SupabaseService.shared.generateEventCodePublic()
            Task {
                do {
                    let result = try await SupabaseService.shared.createLiveEvent(name: name, code: code)
                    MatchBoardStore.save(code: result.eventCode, name: name,
                                         organizerToken: result.organizerToken)
                    GameManager.shared.update { g in
                        g.liveEventId             = result.eventId
                        g.liveEventCode           = result.eventCode
                        g.liveEventOrganizerToken = result.organizerToken
                    }
                    GameManager.shared.saveCurrent()
                    await MainActor.run {
                        showMatchBoardCreatedAlert(code: result.eventCode, name: name, from: presenter)
                    }
                } catch {
                    await MainActor.run {
                        let a = UIAlertController(title: "Event Board Failed",
                                                  message: error.localizedDescription,
                                                  preferredStyle: .alert)
                        a.addAction(UIAlertAction(title: "OK", style: .default))
                        presenter.present(a, animated: true)
                    }
                }
            }
        })
        presenter.present(prompt, animated: true)
    }

    private static func linkToMatchBoardAction(sessionId: String, creatorToken: String?,
                                               from presenter: UIViewController) {
        guard let token = creatorToken else { return }
        let prompt = UIAlertController(
            title: "Join an Event Board",
            message: "Enter the 7-character event board code",
            preferredStyle: .alert
        )
        prompt.addTextField { tf in
            tf.placeholder            = "e.g. EABC123"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType     = .no
            tf.returnKeyType          = .done
            NotificationCenter.default.addObserver(
                forName: UITextField.textDidChangeNotification,
                object: tf,
                queue: .main
            ) { _ in
                if let t = tf.text { tf.text = String(t.prefix(7)).uppercased() }
            }
        }
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        prompt.addAction(UIAlertAction(title: "Link", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            let evCode = (prompt.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !evCode.isEmpty else { return }

            if let g = GameManager.shared.currentGame,
               !g.resolvedGameType.isMatchPlay,
               g.resolvedGameType != .sixPointScotch {
                let hasHoles = g.holeCommitted.contains(true)
                presentMatchPlayWarning(gameTypeName: g.resolvedGameType.displayName,
                                       hasHolesScored: hasHoles, from: presenter) {
                    openMatchPlaySettings(from: presenter) {
                        executeLinkTask(sessionId: sessionId, token: token, evCode: evCode, from: presenter)
                    }
                }
                return
            }

            executeLinkTask(sessionId: sessionId, token: token, evCode: evCode, from: presenter)
        })
        presenter.present(prompt, animated: true)
    }

    private static func unlinkFromMatchBoardAction(sessionId: String, creatorToken: String?,
                                                    from presenter: UIViewController) {
        guard let token = creatorToken else { return }
        let evCode = GameManager.shared.currentGame?.liveLinkedEventCode ?? ""
        let confirm = UIAlertController(
            title: "Leave Event Board",
            message: evCode.isEmpty ? "Remove this session from the event board?" :
                     "Remove this session from event board \(evCode)?",
            preferredStyle: .alert
        )
        confirm.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        confirm.addAction(UIAlertAction(title: "Unlink", style: .destructive) { [weak presenter] _ in
            guard let presenter else { return }
            Task {
                do {
                    try await SupabaseService.shared.unlinkSessionFromEvent(
                        sessionId: sessionId,
                        creatorToken: token
                    )
                    GameManager.shared.update { g in g.liveLinkedEventCode = nil }
                    GameManager.shared.saveCurrent()
                } catch {
                    print("ERROR unlinkSessionFromEvent: \(error)")
                }
                await MainActor.run {
                    NotificationCenter.default.post(name: .reloadUI, object: nil)
                }
            }
        })
        presenter.present(confirm, animated: true)
    }

    // MARK: - Show Event Board (single entry point so back button is always "Back")

    static func showEventBoard(code: String, organizerToken: String? = nil,
                                from presenter: UIViewController) {
        let vc = LiveEventViewController(eventCode: code, organizerToken: organizerToken)
        if let nav = presenter.navigationController {
            nav.topViewController?.navigationItem.backButtonTitle = "Back"
            nav.pushViewController(vc, animated: true)
        } else {
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .pageSheet
            presenter.present(nav, animated: true)
        }
    }

    // MARK: - Deep link: wolfmore://event?code=XXXX

    static func joinEventFromDeepLink(code: String, from presenter: UIViewController) {
        let upperCode = code.uppercased()
        guard let g = GameManager.shared.currentGame else {
            UserDefaults.standard.set(upperCode, forKey: "pendingEventCode")
            return
        }
        if let sessionId = g.liveSessionId, let token = g.liveCreatorToken {
            executeLinkTask(sessionId: sessionId, token: token, evCode: upperCode, from: presenter)
        } else {
            startLiveWithEventCode(upperCode, from: presenter)
        }
    }

    static func showMatchBoardCreatedAlert(code: String, name: String, from presenter: UIViewController) {
        let shareText = "Join our Wolfmore event board (\(code))\nScorers, tap to join: wolfmore://event?code=\(code)\nWatch the board: wolfmore://watch?code=\(code)"
        let alert = UIAlertController(
            title: "Event Board Created",
            message: "Send this code to each group's scorer and your viewers.\n\n\(code)",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Copy Code", style: .default) { _ in
            UIPasteboard.general.string = code
        })
        alert.addAction(UIAlertAction(title: "Share", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            let av = UIActivityViewController(activityItems: [shareText], applicationActivities: nil)
            presenter.present(av, animated: true)
        })
        alert.addAction(UIAlertAction(title: "View Board", style: .default) { [weak presenter] _ in
            guard let presenter else { return }
            showEventBoard(code: code, from: presenter)
        })
        alert.addAction(UIAlertAction(title: "Done", style: .cancel))
        presenter.present(alert, animated: true)
    }

    private static func showGoLiveCreatedAlert(code: String, from presenter: UIViewController) {
        guard let window = presenter.view.window ?? UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.windows.first(where: \.isKeyWindow) })
            .first else { return }

        let toast = UILabel()
        toast.text = "You're live · Code \(code)"
        toast.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        toast.textColor = .white
        toast.textAlignment = .center
        toast.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        toast.layer.cornerRadius = 20
        toast.clipsToBounds = true
        toast.numberOfLines = 1
        toast.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(toast)

        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -80),
            toast.heightAnchor.constraint(equalToConstant: 40),
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 32),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: window.trailingAnchor, constant: -32),
        ])
        toast.layoutIfNeeded()
        // Pad horizontally after auto-sizing
        let padding: CGFloat = 20
        toast.widthAnchor.constraint(greaterThanOrEqualToConstant: toast.intrinsicContentSize.width + padding * 2).isActive = true

        toast.alpha = 0
        UIView.animate(withDuration: 0.3, animations: { toast.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.4, delay: 2.4, options: [], animations: { toast.alpha = 0 }) { _ in
                toast.removeFromSuperview()
            }
        }
    }

    static func presentWatchLive(from presenter: UIViewController) {
        let alert = UIAlertController(
            title: "Watch a Group or Event Board",
            message: "Enter a group code (6 chars) or an event board code (7 chars, starts with E)",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "e.g. ABC123 or EABC123"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType = .no
            tf.returnKeyType = .go
            NotificationCenter.default.addObserver(
                forName: UITextField.textDidChangeNotification,
                object: tf,
                queue: .main
            ) { _ in
                if let text = tf.text, text.count > 7 { tf.text = String(text.prefix(7)) }
            }
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Watch", style: .default) { [weak alert, weak presenter] _ in
            guard let presenter else { return }
            let code = (alert?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            guard !code.isEmpty else { return }
            if code.count == 7 && code.hasPrefix("E") {
                showEventBoard(code: code, from: presenter)
                return
            }
            Task {
                do {
                    let session = try await SupabaseService.shared.fetchWolfSessionByCode(code: code)
                    await MainActor.run {
                        let vc = WolfSpectatorViewController()
                        vc.sessionCode = session.code
                        if let nav = presenter.navigationController {
                            nav.pushViewController(vc, animated: true)
                        } else {
                            let nav = UINavigationController(rootViewController: vc)
                            nav.modalPresentationStyle = .pageSheet
                            presenter.present(nav, animated: true)
                        }
                    }
                } catch {
                    await MainActor.run {
                        let err = UIAlertController(
                            title: "Code Not Found",
                            message: "Check the code and try again.",
                            preferredStyle: .alert
                        )
                        err.addAction(UIAlertAction(title: "OK", style: .default))
                        presenter.present(err, animated: true)
                    }
                }
            }
        })
        presenter.present(alert, animated: true)
    }
}
