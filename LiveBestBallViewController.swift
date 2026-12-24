import UIKit

final class LiveBestBallViewController: UIViewController {

    var match: MatchRecord!

    // MARK: - Local game state

    private var mySide: String = "A"
    private var remoteSide: String { mySide == "A" ? "B" : "A" }
    private var localPars:  [Int] = Array(repeating: 4, count: 18)
    private var localHCs:   [Int] = Array(1...18)
    // Remote course pars/HCs — populated from stored arrays or CourseLibrary
    private var remotePars: [Int] = []
    private var remoteHCs:  [Int] = []
    private var localCourseName:  String = ""
    private var remoteCourseName: String = ""

    // MARK: - Players

    private var sideATeam1: BestBallPlayer?
    private var sideATeam2: BestBallPlayer?
    private var sideBTeam1: BestBallPlayer?
    private var sideBTeam2: BestBallPlayer?

    private var localTeam1:  BestBallPlayer? { mySide == "A" ? sideATeam1 : sideBTeam1 }
    private var localTeam2:  BestBallPlayer? { mySide == "A" ? sideATeam2 : sideBTeam2 }
    private var remoteTeam1: BestBallPlayer? { mySide == "A" ? sideBTeam1 : sideATeam1 }
    private var remoteTeam2: BestBallPlayer? { mySide == "A" ? sideBTeam2 : sideATeam2 }

    private var team1Name: String {
        [sideATeam1?.name, sideBTeam1?.name].compactMap { $0 }.joined(separator: " / ")
            .nilIfEmpty ?? "Team 1"
    }
    private var team2Name: String {
        [sideATeam2?.name, sideBTeam2?.name].compactMap { $0 }.joined(separator: " / ")
            .nilIfEmpty ?? "Team 2"
    }

    // MARK: - Pairing maps (built from match.pairing)

    private var pairing: [[Int]] = []
    // local hole (1-based) → index in pairing array (0-based)
    private var localHoleToPairingIndex: [Int: Int] = [:]
    // pairing index → remote hole (1-based)
    private var pairingIndexToRemoteHole: [Int: Int] = [:]

    // MARK: - Scores

    struct HoleEntry {
        var gross:    Int  = 0
        var pickedUp: Bool = false
        var hcRank:   Int  = 0   // HC rank for this hole; 0 if unknown
        var holeScore: HoleScore {
            if pickedUp    { return .pickedUp }
            if gross > 0   { return .gross(gross) }
            return .notEntered
        }
    }

    // keyed "side:team:hole", e.g. "A:1:7"
    private var allEntries: [String: HoleEntry] = [:]
    private var saveTimers:      [String: Timer]            = [:]
    private var rawRemoteScores: [RemoteNassauHoleScore]    = []
    private var refreshTimer:    Timer?

    // MARK: - Navigation

    private var currentLocalHole: Int = 1

    // MARK: - UI

    private static let darkGreen = UIColor(red: 0.118, green: 0.227, blue: 0.165, alpha: 1.0)
    private weak var holeInfoLabel:  UILabel?
    private weak var courseSubLine:  UILabel?
    private weak var savedLabel:     UILabel?
    private var holeDotViews: [UIView] = []
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    // Footer card views (kept for refresh)
    private weak var frontCardView:    NassauResultCardView?
    private weak var backCardView:     NassauResultCardView?
    private weak var overallCardView:  NassauResultCardView?
    private weak var totalCardView:    NassauResultCardView?
    private weak var resultButton:     UIButton?
    private weak var footerContainer:  UIView?
    private weak var syncBannerLabel:    UILabel?
    private weak var codeLineBtn:        UIButton?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        loadLocalGameState()
        buildPairingMaps()
        buildHeader()
        buildTableView()
        loadPriorScores()
        subscribeToScores()
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshSyncBanner),
            name: .bestBallSyncQueueDidChange, object: nil)
        installSyncBanner()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        if let g = GameManager.shared.currentGame {
            BestBallSyncQueue.shared.enqueueBackfill(for: g)
        }
        Task { await BestBallSyncQueue.shared.flush() }
        refreshSyncBanner()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { await self?.refreshScores() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
        flushSaveTimers()
        SupabaseService.shared.unsubscribeFromRemoteBestBallHoles(matchId: match.id)
    }

    @objc private func appDidBecomeActive() {
        // Unsubscribe stale channels, then re-subscribe with fresh ones.
        // onReady triggers refreshScores() once the INSERT channel is live,
        // catching any events missed during the sleep/network-drop window.
        SupabaseService.shared.unsubscribeFromRemoteBestBallHoles(matchId: match.id)
        subscribeToScores()
    }

    @objc private func appWillResignActive() {
        flushSaveTimers()
    }

    // MARK: - Init helpers

    private func loadLocalGameState() {
        guard let g = GameManager.shared.currentGame else { return }
        mySide = g.remoteNassauSideMap?[match.id] ?? g.remoteNassauSide ?? "A"
        let pars = g.courseParToPass
        let hcs  = g.courseHCToPass
        localPars = pars.isEmpty ? Array(repeating: 4, count: 18) : pars
        localHCs  = hcs.isEmpty  ? Array(1...18) : hcs
        localCourseName  = g.course.name
        remoteCourseName = mySide == "A" ? (match.courseB ?? "Remote") : (match.courseA ?? "Remote")

        let players = match.players ?? []
        sideATeam1 = players.first { $0.side == "A" && $0.team == "1" }
        sideATeam2 = players.first { $0.side == "A" && $0.team == "2" }
        sideBTeam1 = players.first { $0.side == "B" && $0.team == "1" }
        sideBTeam2 = players.first { $0.side == "B" && $0.team == "2" }
        refreshRemoteCourseArrays()
    }

    // Populates remoteHCs/remotePars from stored match arrays (preferred) or CourseLibrary.
    private func refreshRemoteCourseArrays() {
        let isNine     = match.games?.contains("holes_9") == true
        let storedPars: [Int]? = mySide == "A" ? match.parsB : match.parsA
        let storedHcs:  [Int]? = mySide == "A" ? match.hcsB  : match.hcsA
        if let p = storedPars, let h = storedHcs,
           LiveNassauViewController.courseArraysUsable(pars: p, hcs: h, matchIsNineHole: isNine) {
            remotePars = p
            remoteHCs  = h
            return
        }
        let name = remoteCourseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = { (s: String) in s.lowercased() }
        if let profile = CourseLibrary.shared.courses.first(where: { norm($0.name) == norm(name) }) {
            remotePars = profile.pars
            remoteHCs  = profile.hcs
        } else {
            remotePars = []
            remoteHCs  = []
        }
    }

    // Exposed for unit testing — proves pairing=[] + stored arrays → pairing built (BF57XQ case).
    static func resolveMatchPairing(matchPairing: [[Int]]?, parsA: [Int]?, hcsA: [Int]?,
                                     parsB: [Int]?, hcsB: [Int]?) -> [[Int]] {
        if let stored = matchPairing, !stored.isEmpty { return stored }
        if let pA = parsA, let hA = hcsA, let pB = parsB, let hB = hcsB,
           !pA.isEmpty && !hA.isEmpty && !pB.isEmpty && !hB.isEmpty {
            return RemoteNassauPairing.computePairingFromArrays(parsA: pA, hcsA: hA, parsB: pB, hcsB: hB)
        }
        return []
    }

    private func buildPairingMaps() {
        let raw = Self.resolveMatchPairing(
            matchPairing: match.pairing,
            parsA: match.parsA, hcsA: match.hcsA,
            parsB: match.parsB, hcsB: match.hcsB)
        guard !raw.isEmpty else { return }
        pairing = raw
        for (idx, pair) in raw.enumerated() {
            guard pair.count >= 2 else { continue }
            let hA = pair[0] + 1  // 1-based course A hole
            let hB = pair[1] + 1  // 1-based course B hole
            if mySide == "A" {
                localHoleToPairingIndex[hA] = idx
                pairingIndexToRemoteHole[idx] = hB
            } else {
                localHoleToPairingIndex[hB] = idx
                pairingIndexToRemoteHole[idx] = hA
            }
        }
    }

    // MARK: - Build Header

    private func buildHeader() {
        let header = UIView()
        header.backgroundColor = Self.darkGreen
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        let backBtn = UIButton(type: .system)
        backBtn.translatesAutoresizingMaskIntoConstraints = false
        backBtn.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        backBtn.layer.cornerRadius = 18
        backBtn.clipsToBounds = true
        backBtn.tintColor = .white
        let chevronCfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        backBtn.setImage(UIImage(systemName: "chevron.left", withConfiguration: chevronCfg), for: .normal)
        backBtn.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        header.addSubview(backBtn)
        NSLayoutConstraint.activate([
            backBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            backBtn.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            backBtn.widthAnchor.constraint(equalToConstant: 36),
            backBtn.heightAnchor.constraint(equalToConstant: 36),
        ])

        let saved = UILabel()
        saved.translatesAutoresizingMaskIntoConstraints = false
        saved.text = "✓ Saved"
        saved.font = .systemFont(ofSize: 12, weight: .semibold)
        saved.textColor = UIColor(red: 0.4, green: 1.0, blue: 0.6, alpha: 1.0)
        saved.alpha = 0
        header.addSubview(saved)
        savedLabel = saved
        NSLayoutConstraint.activate([
            saved.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            saved.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
        ])

        let infoLabel = UILabel()
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        infoLabel.textAlignment = .center
        infoLabel.font = .systemFont(ofSize: 17, weight: .bold)
        infoLabel.textColor = .white
        infoLabel.adjustsFontSizeToFitWidth = true
        infoLabel.minimumScaleFactor = 0.6
        header.addSubview(infoLabel)
        holeInfoLabel = infoLabel
        NSLayoutConstraint.activate([
            infoLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            infoLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            infoLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backBtn.trailingAnchor, constant: 8),
            infoLabel.trailingAnchor.constraint(lessThanOrEqualTo: saved.leadingAnchor, constant: -8),
        ])

        let subLine = UILabel()
        subLine.translatesAutoresizingMaskIntoConstraints = false
        subLine.textAlignment = .center
        subLine.font = .systemFont(ofSize: 12, weight: .regular)
        subLine.textColor = UIColor.white.withAlphaComponent(0.60)
        subLine.numberOfLines = 2
        subLine.adjustsFontSizeToFitWidth = true
        subLine.minimumScaleFactor = 0.7
        header.addSubview(subLine)
        courseSubLine = subLine
        NSLayoutConstraint.activate([
            subLine.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            subLine.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 3),
            subLine.leadingAnchor.constraint(greaterThanOrEqualTo: header.leadingAnchor, constant: 60),
            subLine.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -60),
        ])

        let codeBtn = UIButton(type: .system)
        codeBtn.translatesAutoresizingMaskIntoConstraints = false
        let codeText = "Code \(match.code)"
        codeBtn.setTitle(codeText, for: .normal)
        codeBtn.titleLabel?.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        codeBtn.setTitleColor(UIColor.white.withAlphaComponent(0.55), for: .normal)
        codeBtn.addTarget(self, action: #selector(codeTapped), for: .touchUpInside)
        header.addSubview(codeBtn)
        codeLineBtn = codeBtn
        NSLayoutConstraint.activate([
            codeBtn.topAnchor.constraint(equalTo: subLine.bottomAnchor, constant: 2),
            codeBtn.centerXAnchor.constraint(equalTo: header.centerXAnchor),
        ])

        let prevBtn = makePillButton(title: "< Prev", action: #selector(prevHole))
        let nextBtn = makePillButton(title: "Next >", action: #selector(nextHole))

        let dotsContainer = UIView()
        dotsContainer.translatesAutoresizingMaskIntoConstraints = false
        dotsContainer.backgroundColor = .clear
        header.addSubview(prevBtn)
        header.addSubview(nextBtn)
        header.addSubview(dotsContainer)
        NSLayoutConstraint.activate([
            prevBtn.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            prevBtn.topAnchor.constraint(equalTo: codeBtn.bottomAnchor, constant: 6),
            prevBtn.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            nextBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            nextBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            nextBtn.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            dotsContainer.leadingAnchor.constraint(equalTo: prevBtn.trailingAnchor, constant: 6),
            dotsContainer.trailingAnchor.constraint(equalTo: nextBtn.leadingAnchor, constant: -6),
            dotsContainer.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            dotsContainer.heightAnchor.constraint(equalToConstant: 10),

            header.bottomAnchor.constraint(equalTo: prevBtn.bottomAnchor, constant: 12),
        ])
        buildHoleDots(in: dotsContainer)
        refreshHeader()

        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: header.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func makePillButton(title: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        btn.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        btn.layer.cornerRadius = 16
        btn.clipsToBounds = true
        btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func buildHoleDots(in container: UIView) {
        holeDotViews.forEach { $0.removeFromSuperview() }
        holeDotViews.removeAll()
        var prev: UIView?
        for i in 0..<18 {
            let dot = UIView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.layer.cornerRadius = 3
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.30)
            container.addSubview(dot)
            holeDotViews.append(dot)
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),
                dot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            ])
            if let p = prev {
                dot.leadingAnchor.constraint(equalTo: p.trailingAnchor, constant: 3).isActive = true
            } else {
                dot.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor).isActive = true
            }
            if i == 17 {
                dot.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor).isActive = true
            }
            prev = dot
        }
    }

    private func refreshHeader() {
        let H = currentLocalHole
        let par = localPars[safe: H - 1] ?? 4
        let hc  = localHCs[safe: H - 1] ?? H
        holeInfoLabel?.text = "Hole \(H)  ·  Par \(par)  ·  HC \(hc)"
        refreshDots()
        // Subline: "Local Course ⇄ Remote Course #N"
        let pairingIdx = localHoleToPairingIndex[H]
        let remoteHole = pairingIdx.flatMap { pairingIndexToRemoteHole[$0] }
        if let rh = remoteHole {
            courseSubLine?.text = "\(localCourseName) ⇄ \(remoteCourseName) #\(rh)"
        } else {
            courseSubLine?.text = "\(localCourseName) ⇄ \(remoteCourseName)"
        }
    }

    private func refreshDots() {
        for (i, dot) in holeDotViews.enumerated() {
            let hole = i + 1
            if hole == currentLocalHole {
                dot.backgroundColor = .white
            } else if isLocalHoleScored(hole) {
                dot.backgroundColor = UIColor.white.withAlphaComponent(0.85)
            } else if isRemotePairScored(for: hole) {
                // Remote side has scored their paired hole but we haven't yet.
                dot.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.90)
            } else {
                dot.backgroundColor = UIColor.white.withAlphaComponent(0.30)
            }
        }
    }

    // MARK: - Build TableView

    private func buildTableView() {
        tableView.dataSource = self
        tableView.register(ClubEventScoreCell.self, forCellReuseIdentifier: "ScoreCell")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 70
        tableView.tableFooterView = buildFooter()
    }

    // MARK: - Navigation actions

    @objc private func codeTapped() {
        let code = match.code
        let link = "wolfmore://match?code=\(code)"
        UIPasteboard.general.string = link
        let avc = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        if let pop = avc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: 100, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        present(avc, animated: true)
    }

    @objc private func backTapped() {
        navigationController?.popViewController(animated: true)
    }

    @objc private func prevHole() {
        guard currentLocalHole > 1 else { return }
        currentLocalHole -= 1
        refreshHeader()
        tableView.reloadData()
    }

    @objc private func nextHole() {
        guard currentLocalHole < 18 else { return }
        currentLocalHole += 1
        refreshHeader()
        tableView.reloadData()
    }

    // MARK: - Entry helpers

    private func key(_ side: String, _ team: String, _ hole: Int) -> String {
        "\(side):\(team):\(hole)"
    }

    private func entry(_ side: String, _ team: String, _ hole: Int) -> HoleEntry {
        allEntries[key(side, team, hole)] ?? HoleEntry()
    }

    // MARK: - Engine helpers

    // Returns the pair result for the current local hole, or nil if pairing is unavailable.
    private func pairResultForCurrentHole() -> RemoteBestBallEngine.PairedHoleResult? {
        guard let pairIdx = localHoleToPairingIndex[currentLocalHole],
              let aT1 = sideATeam1, let aT2 = sideATeam2,
              let bT1 = sideBTeam1, let bT2 = sideBTeam2,
              pairIdx < pairing.count, pairing[pairIdx].count >= 2 else { return nil }
        let pair  = pairing[pairIdx]
        let hA    = pair[0] + 1
        let hB    = pair[1] + 1
        let rank  = (pairIdx % 9) + 1  // 1–9 within the nine
        let input = buildPairedInput(pairIdx: pairIdx, pairRank: rank, hA: hA, hB: hB,
                                     aT1: aT1, aT2: aT2, bT1: bT1, bT2: bT2)
        return RemoteBestBallEngine.score(pairs: [input]).first
    }

    // Returns all 18 pair results (front in [0..<9], back in [9..<18]).
    private func allPairResults() -> [RemoteBestBallEngine.PairedHoleResult] {
        guard !pairing.isEmpty,
              let aT1 = sideATeam1, let aT2 = sideATeam2,
              let bT1 = sideBTeam1, let bT2 = sideBTeam2 else { return [] }
        let inputs = pairing.enumerated().compactMap { (idx, pair) -> RemoteBestBallEngine.PairedHoleInput? in
            guard pair.count >= 2 else { return nil }
            let hA   = pair[0] + 1
            let hB   = pair[1] + 1
            let rank = (idx % 9) + 1
            return buildPairedInput(pairIdx: idx, pairRank: rank, hA: hA, hB: hB,
                                    aT1: aT1, aT2: aT2, bT1: bT1, bT2: bT2)
        }
        return RemoteBestBallEngine.score(pairs: inputs)
    }

    private func buildPairedInput(
        pairIdx: Int, pairRank: Int,
        hA: Int, hB: Int,
        aT1: BestBallPlayer, aT2: BestBallPlayer,
        bT1: BestBallPlayer, bT2: BestBallPlayer
    ) -> RemoteBestBallEngine.PairedHoleInput {
        let localHCRankA: Int
        let localHCRankB: Int
        if mySide == "A" {
            localHCRankA = localHCs[safe: hA-1] ?? pairRank
            localHCRankB = Self.remoteHoleHCRank(hole: hB, storedHCs: remoteHCs,
                                                  entryHC: hcFromEntry("B","1",hB, fallback: 0),
                                                  fallback: pairRank)
        } else {
            localHCRankA = Self.remoteHoleHCRank(hole: hA, storedHCs: remoteHCs,
                                                  entryHC: hcFromEntry("A","1",hA, fallback: 0),
                                                  fallback: pairRank)
            localHCRankB = localHCs[safe: hB-1] ?? pairRank
        }

        // Both players on the same course share the same HC rank for that hole
        return RemoteBestBallEngine.PairedHoleInput(
            pairRank: pairRank,
            team1CourseA: .init(playingHc: aT1.playingHc, holeHcRank: localHCRankA, score: entry("A","1",hA).holeScore),
            team1CourseB: .init(playingHc: bT1.playingHc, holeHcRank: localHCRankB, score: entry("B","1",hB).holeScore),
            team2CourseA: .init(playingHc: aT2.playingHc, holeHcRank: localHCRankA, score: entry("A","2",hA).holeScore),
            team2CourseB: .init(playingHc: bT2.playingHc, holeHcRank: localHCRankB, score: entry("B","2",hB).holeScore)
        )
    }

    private func hcFromEntry(_ side: String, _ team: String, _ hole: Int, fallback: Int) -> Int {
        let stored = allEntries[key(side, team, hole)]?.hcRank ?? 0
        return stored > 0 ? stored : fallback
    }

    // Returns HC rank for a remote hole: stored arrays take priority over per-score entry HC.
    // Exposed for unit testing — proves the stored-array preference without spinning up the VC.
    static func remoteHoleHCRank(hole: Int, storedHCs: [Int], entryHC: Int, fallback: Int) -> Int {
        if !storedHCs.isEmpty, let rank = storedHCs[safe: hole - 1], rank > 0 { return rank }
        return entryHC > 0 ? entryHC : fallback
    }

    private func strokesForPlayer(_ player: BestBallPlayer, localHole: Int, pairIdx: Int?) -> Int {
        let rank: Int
        if player.side == mySide {
            let pairRankFallback = pairIdx.map { ($0 % 9) + 1 } ?? localHole
            rank = localHCs[safe: localHole - 1] ?? pairRankFallback
        } else {
            let ph = pairIdx.flatMap { pairingIndexToRemoteHole[$0] } ?? 0
            let pairRankFallback = pairIdx.map { ($0 % 9) + 1 } ?? localHole
            rank = Self.remoteHoleHCRank(
                hole: ph > 0 ? ph : localHole,
                storedHCs: ph > 0 ? remoteHCs : [],
                entryHC: hcFromEntry(player.side, player.team, ph, fallback: 0),
                fallback: pairRankFallback)
        }
        return BestBallEngine.rawStrokes(effectiveHC: player.playingHc, holeRank: rank)
    }

    private func hasScore(_ e: HoleEntry?) -> Bool { Self.hasEntryScored(e) }

    static func hasEntryScored(_ e: HoleEntry?) -> Bool {
        guard let e else { return false }
        return e.gross > 0 || e.pickedUp
    }

    static func firstUnscoredHole(entries: [String: HoleEntry], side: String, front: Bool) -> Int? {
        let range = front ? Array(1...9) : Array(10...18)
        for hole in range {
            guard hasEntryScored(entries["\(side):1:\(hole)"]) &&
                  hasEntryScored(entries["\(side):2:\(hole)"]) else { return hole }
        }
        return nil
    }

    static func sideNineDone(entries: [String: HoleEntry], side: String, front: Bool) -> Bool {
        let range = front ? (1...9) : (10...18)
        for hole in range {
            guard hasEntryScored(entries["\(side):1:\(hole)"]) &&
                  hasEntryScored(entries["\(side):2:\(hole)"]) else { return false }
        }
        return true
    }

    private func isLocalHoleScored(_ hole: Int) -> Bool {
        hasScore(allEntries[key(mySide, "1", hole)]) &&
        hasScore(allEntries[key(mySide, "2", hole)])
    }

    private func isRemotePairScored(for localHole: Int) -> Bool {
        guard let idx = localHoleToPairingIndex[localHole],
              let rh  = pairingIndexToRemoteHole[idx] else { return false }
        return hasScore(allEntries[key(remoteSide, "1", rh)]) &&
               hasScore(allEntries[key(remoteSide, "2", rh)])
    }

    // Returns true when this local player's gross score is managed by the scorecard
    // (GameViewController auto-submits from the round; steppers are hidden here).
    private func isLinkedToScorecard(_ player: BestBallPlayer?) -> Bool {
        guard let pid = player?.playerID,
              let g   = GameManager.shared.currentGame,
              let map = g.remoteBestBallTeamMap[match.id] else { return false }
        return map[pid.uuidString] != nil
    }

    // MARK: - Fallback hiding

    private var oppCourseMissingFromLibrary: Bool {
        let name = remoteCourseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty && name != "Remote" else { return false }
        let storedPars: [Int]? = mySide == "A" ? match.parsB : match.parsA
        let storedHcs:  [Int]? = mySide == "A" ? match.hcsB  : match.hcsA
        let isNine = match.games?.contains("holes_9") == true
        return !LiveNassauViewController.oppCourseDataPresent(
            storedPars: storedPars, storedHcs: storedHcs,
            courseName: name, matchIsNineHole: isNine)
    }

    private var matchIsEnded: Bool { match.status == "archived" }

    private func myNineDone(front: Bool) -> Bool {
        Self.sideNineDone(entries: allEntries, side: mySide, front: front)
    }

    private func isNineComplete(front: Bool) -> Bool {
        let results = allPairResults()
        guard results.count == 18 else { return false }
        let slice = front ? Array(results.prefix(9)) : Array(results.dropFirst(9))
        return slice.allSatisfy { $0.status != .pending }
    }

    private func oppIdleInterval(front: Bool) -> TimeInterval? {
        let holeRange = front ? (1...9) : (10...18)
        let fmt1 = ISO8601DateFormatter()
        fmt1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fmt2 = ISO8601DateFormatter()
        let parse: (String) -> Date? = { fmt1.date(from: $0) ?? fmt2.date(from: $0) }
        let oppScores = rawRemoteScores.filter { $0.side == remoteSide && holeRange.contains($0.hole) }
        let dates = oppScores.compactMap { $0.createdAt.flatMap(parse) }
        if let last = dates.max() { return Date().timeIntervalSince(last) }
        if let str = match.createdAt, let d = parse(str) { return Date().timeIntervalSince(d) }
        return nil
    }

    // MARK: - Load & subscribe

    private func loadPriorScores() {
        Task {
            await refreshScores()
        }
    }

    private func refreshScores() async {
        let matchId = match.id
        async let rowsFetch  = SupabaseService.shared.fetchRemoteBestBallHoles(matchId: matchId)
        async let matchFetch = SupabaseService.shared.fetchMatch(id: matchId)
        guard let rows = try? await rowsFetch else { return }
        let freshMatch = try? await matchFetch
        await MainActor.run {
            rawRemoteScores = rows
            if let m = freshMatch {
            match = m
            refreshRemoteCourseArrays()
            if pairing.isEmpty { buildPairingMaps() }
        }
            for row in rows {
                let k = key(row.side, row.team, row.hole)
                var e = allEntries[k] ?? HoleEntry()
                if let g = row.grossScore { e.gross = g } else { e.gross = 0 }
                e.pickedUp = row.pickUp
                e.hcRank   = row.handicap
                allEntries[k] = e
            }
            if rows.contains(where: { $0.side == mySide }) {
                currentLocalHole = startingHole()
            }
            tableView.reloadData()
            refreshHeader()
            refreshFooter()
        }
    }

    private func startingHole() -> Int {
        for h in 1...18 {
            if allEntries[key(mySide, "1", h)] == nil || allEntries[key(mySide, "2", h)] == nil { return h }
        }
        return 18
    }

    private func subscribeToScores() {
        let id = match.id
        SupabaseService.shared.subscribeToRemoteBestBallHoles(matchId: id, onScore: { [weak self] row in
            guard let self else { return }
            let k = self.key(row.side, row.team, row.hole)
            var e = self.allEntries[k] ?? HoleEntry()
            if let g = row.grossScore { e.gross = g } else { e.gross = 0 }
            e.pickedUp = row.pickUp
            e.hcRank   = row.handicap
            self.allEntries[k] = e
            self.tableView.reloadData()
            self.refreshFooter()
        }, onReady: { [weak self] in
            // Re-fetch once the channel is live to pick up any rows inserted
            // between the initial fetch and subscription activation.
            Task { await self?.refreshScores() }
        })
        SupabaseService.shared.subscribeToRemoteBestBallHoleUpdates(matchId: id) { [weak self] row in
            guard let self else { return }
            let k = self.key(row.side, row.team, row.hole)
            var e = self.allEntries[k] ?? HoleEntry()
            if let g = row.grossScore { e.gross = g } else { e.gross = 0 }
            e.pickedUp = row.pickUp
            e.hcRank   = row.handicap
            self.allEntries[k] = e
            self.tableView.reloadData()
            self.refreshFooter()
        }
    }

    // MARK: - Save

    private func scheduleLocalSave(team: String, hole: Int) {
        let k = key(mySide, team, hole)
        saveTimers[k]?.invalidate()
        saveTimers[k] = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.performSave(team: team, hole: hole)
            self?.saveTimers[k] = nil
        }
    }

    private func performSave(team: String, hole: Int) {
        let e = entry(mySide, team, hole)
        let player = team == "1" ? localTeam1 : localTeam2
        let hcRank = localHCs[safe: hole - 1] ?? hole
        let submission = BestBallHoleSubmission(
            team:       team,
            grossScore: e.pickedUp ? nil : (e.gross > 0 ? e.gross : nil),
            pickUp:     e.pickedUp,
            handicap:   hcRank,
            playerHc:   player?.courseHc,
            playerName: player?.name
        )
        Task {
            do {
                try await SupabaseService.shared.submitBestBallHole(
                    matchId: match.id, side: mySide, hole: hole, submission: submission)
                await MainActor.run { flashSaved() }
            } catch {
                // silent — next save attempt will retry
            }
        }
    }

    private func flushSaveTimers() {
        for (k, timer) in saveTimers {
            timer.invalidate()
            // Parse key back to team/hole and save immediately
            let parts = k.split(separator: ":").map(String.init)
            if parts.count == 3, let hole = Int(parts[2]) {
                performSave(team: parts[1], hole: hole)
            }
        }
        saveTimers.removeAll()
    }

    private func flashSaved() {
        guard let lbl = savedLabel else { return }
        lbl.alpha = 1
        UIView.animate(withDuration: 0.5, delay: 1.0) { lbl.alpha = 0 }
    }

    // MARK: - Sync banner

    private func installSyncBanner() {
        guard syncBannerLabel == nil else { return }
        let label = UILabel()
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.9)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isHidden = true
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            label.heightAnchor.constraint(equalToConstant: 20),
        ])
        syncBannerLabel = label
    }

    @objc private func refreshSyncBanner() {
        let count = BestBallSyncQueue.shared.pending.count
        if count > 0 {
            let word = count == 1 ? "score" : "scores"
            syncBannerLabel?.text = "  \(count) \(word) not synced  "
            syncBannerLabel?.isHidden = false
        } else {
            syncBannerLabel?.isHidden = true
        }
    }

    // MARK: - Footer

    private func buildFooter() -> UIView {
        let container = UIView()
        container.frame = CGRect(x: 0, y: 0, width: 0, height: 320)
        footerContainer = container

        let frontCard   = NassauResultCardView()
        let backCard    = NassauResultCardView()
        let overallCard = NassauResultCardView()
        let totalCard   = NassauResultCardView()
        frontCardView   = frontCard
        backCardView    = backCard
        overallCardView = overallCard
        totalCardView   = totalCard

        let btn = UIButton(type: .system)
        btn.setTitle("View Final Result", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        btn.backgroundColor = Self.darkGreen
        btn.setTitleColor(.white, for: .normal)
        btn.layer.cornerRadius = 10
        btn.clipsToBounds = true
        btn.isHidden = true
        let btnHeight = btn.heightAnchor.constraint(equalToConstant: 44)
        btnHeight.priority = UILayoutPriority(999)
        btnHeight.isActive = true
        btn.addTarget(self, action: #selector(viewFinalResultTapped), for: .touchUpInside)
        resultButton = btn

        func makeSep() -> UIView {
            let v = UIView()
            v.backgroundColor = .separator
            v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
            return v
        }

        let outerStack = UIStackView(arrangedSubviews: [
            frontCard, makeSep(), backCard, makeSep(),
            overallCard, makeSep(), totalCard, btn
        ])
        outerStack.axis = .vertical
        outerStack.spacing = 0
        outerStack.setCustomSpacing(14, after: totalCard)
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(outerStack)
        NSLayoutConstraint.activate([
            outerStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            outerStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            outerStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            outerStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
        ])

        refreshFooter()
        return container
    }

    @objc private func viewFinalResultTapped() {
        let results = allPairResults()
        guard results.count == 18 else { return }
        let front = Array(results.prefix(9))
        let back  = Array(results.dropFirst(9))

        let vc = BestBallFinalResultViewController()
        vc.team1Name    = team1Name
        vc.team2Name    = team2Name
        vc.stake        = match.stake ?? 2.0
        vc.frontResults = front
        vc.backResults  = back
        vc.team1Players = [localTeam1?.name, remoteTeam1?.name].compactMap { $0 }
        vc.team2Players = [localTeam2?.name, remoteTeam2?.name].compactMap { $0 }
        vc.modalPresentationStyle = .pageSheet
        present(vc, animated: true)
    }

    // Exposed for unit testing — proves empty-pairing → Pending, zero-scores → Not started.
    static func emptyResultsViewModel(pairingBuilt: Bool, title: String) -> NassauResultCardViewModel {
        if pairingBuilt {
            return NassauResultCardViewModel(title: title, thruText: nil, statusLine: "Not started",
                                             waitingNote: nil, isComplete: false, isPending: false,
                                             isStatusMuted: true)
        }
        return NassauResultCardViewModel(title: title, thruText: nil, statusLine: "Pending",
                                         waitingNote: "Waiting for course data",
                                         isComplete: false, isPending: true, isStatusMuted: false)
    }

    private func refreshFooter() {
        refreshDots()
        let results = allPairResults()
        let stake   = match.stake ?? 2.0

        guard !results.isEmpty else {
            func card(_ title: String) -> NassauResultCardViewModel {
                Self.emptyResultsViewModel(pairingBuilt: !pairing.isEmpty, title: title)
            }
            frontCardView?.configure(with:   card("Front 9"))
            backCardView?.configure(with:    card("Back 9"))
            overallCardView?.configure(with: card("Overall"))
            totalCardView?.configure(with:   card("Total"))
            return
        }

        let front = Array(results.prefix(9))
        let back  = Array(results.dropFirst(9))
        let all   = results

        let missing = oppCourseMissingFromLibrary
        let ended   = matchIsEnded
        let hidingFront = LiveNassauViewController.shouldHideNine(
            missingCourse: missing,
            nineComplete:  isNineComplete(front: true),
            matchEnded:    ended,
            myNineDone:    myNineDone(front: true),
            oppLastScoreInterval: oppIdleInterval(front: true))
        let hidingBack = LiveNassauViewController.shouldHideNine(
            missingCourse: missing,
            nineComplete:  isNineComplete(front: false),
            matchEnded:    ended,
            myNineDone:    myNineDone(front: false),
            oppLastScoreInterval: oppIdleInterval(front: false))

        let frontPairing = pairing.count >= 9  ? Array(pairing.prefix(9))    : pairing
        let backPairing  = pairing.count >= 18 ? Array(pairing.dropFirst(9)) : []

        frontCardView?.configure(with:
            segmentViewModel(title: "Front 9", results: front, pairingSlice: frontPairing,
                             stake: stake, hiding: hidingFront, front: true))
        backCardView?.configure(with:
            segmentViewModel(title: "Back 9", results: back, pairingSlice: backPairing,
                             stake: stake, hiding: hidingBack, front: false))
        overallCardView?.configure(with:
            segmentViewModel(title: "Overall", results: all, pairingSlice: pairing,
                             stake: stake, hiding: hidingFront || hidingBack, front: nil))

        let frontComplete = front.allSatisfy { $0.status != .pending }
        let backComplete  = back.allSatisfy  { $0.status != .pending }
        let complete      = all.count == 18 && frontComplete && backComplete
        let fm = RemoteBestBallEngine.money(
            status: RemoteBestBallEngine.runningStatus(from: front),
            complete: frontComplete, stake: stake)
        let bm = RemoteBestBallEngine.money(
            status: RemoteBestBallEngine.runningStatus(from: back),
            complete: backComplete, stake: stake)
        let om = RemoteBestBallEngine.money(
            status: RemoteBestBallEngine.runningStatus(from: all),
            complete: complete, stake: stake)
        totalCardView?.configure(with:
            totalViewModel(hiding: hidingFront || hidingBack, fm: fm, bm: bm, om: om,
                           complete: complete, frontComplete: frontComplete, backComplete: backComplete))

        let showResult = complete || (ended && !hidingFront && !hidingBack)
        resultButton?.isHidden = !showResult
        resizeFooter()
    }

    private func segmentViewModel(
        title: String,
        results: [RemoteBestBallEngine.PairedHoleResult],
        pairingSlice: [[Int]],
        stake: Double,
        hiding: Bool,
        front: Bool?
    ) -> NassauResultCardViewModel {
        if hiding {
            return NassauResultCardViewModel(
                title: title, thruText: nil,
                statusLine: "Pending",
                waitingNote: "Results shown when all players finish",
                isComplete: false, isPending: true, isStatusMuted: false)
        }
        let completedCount = results.filter { $0.status != .pending }.count
        let complete = completedCount == results.count
        let status = RemoteBestBallEngine.runningStatus(from: results)
        let last   = status.last ?? 0
        let moneyAmt = RemoteBestBallEngine.money(status: status, complete: complete, stake: stake)

        let statusLine: String
        let isStatusMuted: Bool
        if completedCount == 0 {
            statusLine    = "Not started"
            isStatusMuted = true
        } else if last > 0 {
            statusLine    = complete
                ? "\(team1Name) \(last) UP · +\(moneyStr(moneyAmt))"
                : "\(team1Name) \(last) UP"
            isStatusMuted = false
        } else if last < 0 {
            statusLine    = complete
                ? "\(team2Name) \(-last) UP · +\(moneyStr(-moneyAmt))"
                : "\(team2Name) \(-last) UP"
            isStatusMuted = false
        } else {
            statusLine    = complete ? "All Square · $0" : "All Square"
            isStatusMuted = false
        }

        let thruText: String?
        if complete && completedCount > 0 {
            thruText = "Final"
        } else if !complete && completedCount > 0 {
            thruText = "thru \(completedCount)"
        } else {
            thruText = nil
        }

        let note = complete ? nil : bbWaitingNote(results: results, pairingSlice: pairingSlice, front: front)

        return NassauResultCardViewModel(
            title: title, thruText: thruText,
            statusLine: statusLine,
            waitingNote: note, isComplete: complete, isPending: false, isStatusMuted: isStatusMuted)
    }

    private func totalViewModel(hiding: Bool, fm: Double, bm: Double, om: Double, complete: Bool,
                                frontComplete: Bool, backComplete: Bool) -> NassauResultCardViewModel {
        if hiding {
            return NassauResultCardViewModel(
                title: "Total", thruText: nil,
                statusLine: "Pending", waitingNote: nil,
                isComplete: false, isPending: true, isStatusMuted: false)
        }
        let total = fm + bm + om
        let statusLine: String
        let waitingNote: String?
        if complete {
            if total > 0      { statusLine = "\(team1Name) +\(moneyStr(total))" }
            else if total < 0 { statusLine = "\(team2Name) +\(moneyStr(-total))" }
            else              { statusLine = "Even · $0" }
            waitingNote = nil
        } else {
            if total > 0      { statusLine = "\(team1Name) +\(moneyStr(total))" }
            else if total < 0 { statusLine = "\(team2Name) +\(moneyStr(-total))" }
            else              { statusLine = "All Square · $0" }
            var parts: [String] = []
            if !frontComplete { parts.append("Front 9") }
            if !backComplete  { parts.append("Back 9") }
            parts.append("Overall")
            if parts.count == 1 {
                waitingNote = "\(parts[0]) still in play"
            } else if parts.count == 2 {
                waitingNote = "\(parts[0]) & \(parts[1]) still in play"
            } else {
                waitingNote = "\(parts[0]), \(parts[1]) & \(parts[2]) still in play"
            }
        }
        return NassauResultCardViewModel(
            title: "Total", thruText: nil,
            statusLine: statusLine, waitingNote: waitingNote,
            isComplete: complete, isPending: false, isStatusMuted: false)
    }

    private func bbWaitingNote(
        results: [RemoteBestBallEngine.PairedHoleResult],
        pairingSlice: [[Int]],
        front: Bool?
    ) -> String? {
        // Walk physical holes in ascending order — HC-rank order can point to hole 11
        // as the "first pending" even when hole 10 hasn't been scored yet.
        let holes: [Int]
        switch front {
        case true:  holes = Array(1...9)
        case false: holes = Array(10...18)
        case nil:   holes = Array(1...18)
        }
        for hole in holes {
            if !isLocalHoleScored(hole) { return "Score your hole \(hole)" }
        }
        // All local holes scored — find first HC-rank pair the remote side hasn't completed
        guard let pIdx = results.firstIndex(where: { $0.status == .pending }),
              pIdx < pairingSlice.count else { return nil }
        let pair = pairingSlice[pIdx]
        let rIdx = mySide == "A" ? 1 : 0
        let rh   = pair[rIdx] + 1
        let names = [remoteTeam1?.name, remoteTeam2?.name].compactMap { $0 }.filter { !$0.isEmpty }
        let who = names.isEmpty ? "opponent" : names.joined(separator: " & ")
        return "Waiting on \(who)'s hole \(rh)"
    }

    private func resizeFooter() {
        guard let container = footerContainer else { return }
        let width = tableView.bounds.width > 0 ? tableView.bounds.width : UIScreen.main.bounds.width
        let size = container.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        guard abs(container.frame.height - size.height) > 1 else { return }
        container.frame = CGRect(x: 0, y: 0, width: container.frame.width, height: size.height)
        tableView.tableFooterView = container
    }

    private func moneyStr(_ v: Double) -> String {
        v == floor(v) ? "$\(Int(abs(v)))" : String(format: "$%.2f", abs(v))
    }
}

// MARK: - UITableViewDataSource

extension LiveBestBallViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Team 1" : "Team 2"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ScoreCell", for: indexPath) as! ClubEventScoreCell

        let H         = currentLocalHole
        let pairIdx   = localHoleToPairingIndex[H]
        let remoteHole = pairIdx.flatMap { pairingIndexToRemoteHole[$0] } ?? 0
        let team      = indexPath.section == 0 ? "1" : "2"
        let isLocalRow = indexPath.row == 0

        let pairResult = pairResultForCurrentHole()
        let myCourseSide: RemoteBestBallEngine.PlayerCourse = mySide == "A" ? .a : .b
        let theirCourseSide: RemoteBestBallEngine.PlayerCourse = mySide == "A" ? .b : .a

        if isLocalRow {
            let player    = team == "1" ? localTeam1 : localTeam2
            let e         = entry(mySide, team, H)
            let par       = localPars[safe: H - 1] ?? 4
            let strokes   = player.map { strokesForPlayer($0, localHole: H, pairIdx: pairIdx) } ?? 0
            let teamResult  = team == "1" ? pairResult?.team1 : pairResult?.team2
            let isCounting  = teamResult?.countingCourse == myCourseSide
            let isLinked    = isLinkedToScorecard(player)

            cell.configure(
                name:         player?.name ?? "—",
                subtitle:     localCourseName,
                strokes:      strokes,
                par:          par,
                gross:        e.gross,
                pickedUp:     e.pickedUp,
                isCounting:   isCounting,
                readOnly:     false,
                grossReadOnly: isLinked,
                onGrossChange: isLinked ? { _ in } : { [weak self] newGross in
                    guard let self else { return }
                    var updated = self.allEntries[self.key(self.mySide, team, H)] ?? HoleEntry()
                    updated.gross    = newGross
                    updated.pickedUp = false
                    updated.hcRank   = self.localHCs[safe: H - 1] ?? H
                    self.allEntries[self.key(self.mySide, team, H)] = updated
                    self.scheduleLocalSave(team: team, hole: H)
                    self.refreshFooter()
                },
                onPickedUpToggle: { [weak self] pickedUp in
                    guard let self else { return }
                    var updated = self.allEntries[self.key(self.mySide, team, H)] ?? HoleEntry()
                    updated.pickedUp = pickedUp
                    if pickedUp { updated.gross = 0 }
                    updated.hcRank = self.localHCs[safe: H - 1] ?? H
                    self.allEntries[self.key(self.mySide, team, H)] = updated
                    self.scheduleLocalSave(team: team, hole: H)
                    self.refreshFooter()
                }
            )
        } else {
            // Remote read-only row
            let player   = team == "1" ? remoteTeam1 : remoteTeam2
            let e        = remoteHole > 0 ? entry(remoteSide, team, remoteHole) : HoleEntry()
            let strokes  = player.map { strokesForPlayer($0, localHole: H, pairIdx: pairIdx) } ?? 0
            let teamResult = team == "1" ? pairResult?.team1 : pairResult?.team2
            let isCounting = teamResult?.countingCourse == theirCourseSide

            cell.configure(
                name:      player?.name ?? "—",
                subtitle:  remoteCourseName,
                strokes:   strokes,
                par:       4,
                gross:     e.gross,
                pickedUp:  e.pickedUp,
                isCounting: isCounting,
                readOnly:  true,
                onGrossChange:    { _ in },
                onPickedUpToggle: { _ in }
            )
        }
        return cell
    }
}

// MARK: - String helper

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
