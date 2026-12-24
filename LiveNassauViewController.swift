import UIKit

final class LiveNassauViewController: UIViewController {

    var match: MatchRecord?

    // MARK: - State

    private var receivedScores:       [HoleScoreRecord]        = []
    private var receivedNassauScores: [RemoteNassauHoleScore]  = []

    // MARK: - Table model

    private struct SegmentRow {
        let title: String
        let statusLine: String
        let isStatusMuted: Bool
        let isComplete: Bool
        let moneyDelta: Double
        let isPending: Bool
        let holesPlayed: Int
        let totalHoles: Int
        let waitingNote: String?

        var viewModel: NassauResultCardViewModel {
            let thruText: String?
            if isComplete && holesPlayed > 0 {
                thruText = "Final"
            } else if !isComplete && !isPending && holesPlayed > 0 {
                thruText = "thru \(holesPlayed)"
            } else {
                thruText = nil
            }
            return NassauResultCardViewModel(
                title:         title,
                thruText:      thruText,
                statusLine:    statusLine,
                waitingNote:   waitingNote,
                isComplete:    isComplete,
                isPending:     isPending,
                isStatusMuted: isStatusMuted
            )
        }
    }

    private struct PairingSection {
        let title: String
        let rows: [SegmentRow]
        let isOverallComplete: Bool
        let ownerName: String
        let opponentName: String
    }

    private var pairings: [PairingSection] = []
    private var refreshTimer: Timer?

    // MARK: - UI

    private let statusLabel = UILabel()
    private let tableView   = UITableView(frame: .zero, style: .insetGrouped)
    private var finalButton: UIButton?
    private var codeButton:  UIButton?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = match.map { "Live · \($0.code)" } ?? "Live Match"
        print("DEBUG isSameCourse: \(isSameCourse) courseA: \(match?.courseA ?? "nil") courseB: \(match?.courseB ?? "nil")")
        setupUI()
        fetchPriorScores()
        subscribeToScores()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func appDidBecomeActive() {
        Task { await refreshScores() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await refreshScores() }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { await self?.refreshScores() }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let id = match?.id {
            SupabaseService.shared.unsubscribeFromHoleScores(matchId: id)
            SupabaseService.shared.unsubscribeFromRemoteNassauHoles(matchId: id)
        }
    }

    // MARK: - UI Setup

    private func setupUI() {
        let refreshBtn = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(refreshTapped)
        )
        let scorecardBtn = UIBarButtonItem(
            title: "Scorecard",
            style: .plain,
            target: self,
            action: #selector(scorecardTapped)
        )
        navigationItem.rightBarButtonItems = [refreshBtn, scorecardBtn]

        statusLabel.text          = "Connecting…"
        statusLabel.textColor     = .systemYellow
        statusLabel.font          = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        let codeBtn = UIButton(type: .system)
        let codeText = match.map { "Code \($0.code)" } ?? "Code —"
        codeBtn.setTitle(codeText, for: .normal)
        codeBtn.titleLabel?.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        codeBtn.setTitleColor(.secondaryLabel, for: .normal)
        codeBtn.addTarget(self, action: #selector(codeTapped), for: .touchUpInside)
        codeBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(codeBtn)
        codeButton = codeBtn

        tableView.dataSource          = self
        tableView.delegate            = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "SegCell")
        tableView.register(NassauResultCardCell.self, forCellReuseIdentifier: NassauResultCardCell.reuseID)
        tableView.rowHeight           = UITableView.automaticDimension
        tableView.estimatedRowHeight  = 72
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        var cfg = UIButton.Configuration.filled()
        cfg.title          = "View Final Result"
        cfg.cornerStyle    = .large
        cfg.contentInsets  = NSDirectionalEdgeInsets(top: 14, leading: 32, bottom: 14, trailing: 32)
        let btn = UIButton(configuration: cfg)
        btn.addTarget(self, action: #selector(finalResultTapped), for: .touchUpInside)
        btn.isHidden = true
        btn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(btn)
        finalButton = btn

        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            codeBtn.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 2),
            codeBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            tableView.topAnchor.constraint(equalTo: codeBtn.bottomAnchor, constant: 2),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: btn.topAnchor, constant: -12),

            btn.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            btn.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            btn.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 40),
            btn.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -40),
        ])
    }

    // MARK: - Data loading

    private func fetchPriorScores() {
        guard let matchId = match?.id else {
            rebuildStandings()
            return
        }
        Task {
            do {
                let nassau = try await SupabaseService.shared.fetchRemoteNassauHoles(matchId: matchId)
                let prior: [HoleScoreRecord]
                if nassau.isEmpty {
                    prior = try await SupabaseService.shared.fetchHoleScores(matchId: matchId)
                } else {
                    prior = nassau.compactMap { $0.toHoleScoreRecord() }
                }
                await MainActor.run {
                    if !nassau.isEmpty { self.receivedNassauScores = nassau }
                    self.receivedScores = prior
                    self.rebuildStandings()
                    self.setStatus(live: true)
                }
            } catch {
                await MainActor.run {
                    self.rebuildStandings()
                    self.setStatus(live: false)
                }
            }
        }
    }

    private func subscribeToScores() {
        guard let matchId = match?.id else { return }

        let scoreCallback: (HoleScoreRecord) -> Void = { [weak self] record in
            guard let self else { return }
            // Deduplicate: keep latest score per (player, hole)
            self.receivedScores.removeAll {
                if let rn = record.playerName, !rn.isEmpty,
                   let en = $0.playerName,    !en.isEmpty {
                    return en.lowercased() == rn.lowercased() && $0.hole == record.hole
                }
                return $0.playerSlot == record.playerSlot && $0.hole == record.hole
            }
            self.receivedScores.append(record)
            self.rebuildStandings()
            self.setStatus(live: true)
        }

        SupabaseService.shared.subscribeToRemoteNassauHoles(matchId: matchId, onScore: scoreCallback)
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            SupabaseService.shared.subscribeToRemoteNassauHoleUpdates(matchId: matchId, onScore: scoreCallback)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.statusLabel.text == "Connecting…" else { return }
            self.setStatus(live: true)
        }
    }

    // MARK: - Identity helpers

    private var myName: String {
        if let g = GameManager.shared.currentGame,
           let matchId = match?.id,
           let slot = g.remoteNassauLocalSlotMap?[matchId],
           slot < g.playerNames.count {
            let n = g.playerNames[slot].trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { return n }
        }
        return (ProfileStore.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSameCourse: Bool {
        let aName = (match?.courseA ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bName = (match?.courseB ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !aName.isEmpty && !bName.isEmpty else { return false }

        // Prefer UUID comparison via CourseLibrary to avoid false matches from name variants
        let norm = { (s: String) in s.lowercased() }
        if let profA = CourseLibrary.shared.courses.first(where: { norm($0.name) == norm(aName) }),
           let profB = CourseLibrary.shared.courses.first(where: { norm($0.name) == norm(bName) }) {
            return profA.id == profB.id
        }

        return norm(aName) == norm(bName)
    }

    private var amHost: Bool {
        let hostRaw = match?.hostName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !hostRaw.isEmpty && hostRaw.lowercased() == myName.lowercased()
    }

    // True when the opponent's course data isn't available (not in local library and no stored arrays).
    // Used to gate result display until both players finish the nine.
    private var oppCourseMissingFromLibrary: Bool {
        guard !isSameCourse else { return false }
        let storedPars = amHost ? match?.parsB : match?.parsA
        let storedHcs  = amHost ? match?.hcsB  : match?.hcsA
        let name = (amHost ? (match?.courseB ?? "") : (match?.courseA ?? ""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        let isNine = match?.games?.contains("holes_9") == true
        return !Self.oppCourseDataPresent(storedPars: storedPars, storedHcs: storedHcs,
                                          courseName: name, matchIsNineHole: isNine)
    }

    private var matchIsEnded: Bool { match?.status == "archived" }

    // Returns true when stored pars/hcs are structurally valid: length 9 or 18,
    // pars 3–6, HCs a permutation of 1…n.
    static func isValidCourseArrays(pars: [Int], hcs: [Int]) -> Bool {
        let n = pars.count
        guard (n == 9 || n == 18), hcs.count == n else { return false }
        guard pars.allSatisfy({ $0 >= 3 && $0 <= 6 }) else { return false }
        return Set(hcs) == Set(1...n)
    }

    // Returns true when stored arrays are valid AND appropriate for the match length.
    // A 9-element array is treated as missing in an 18-hole match context.
    static func courseArraysUsable(pars: [Int], hcs: [Int], matchIsNineHole: Bool) -> Bool {
        guard isValidCourseArrays(pars: pars, hcs: hcs) else { return false }
        return matchIsNineHole || pars.count == 18
    }

    // Returns true when the opponent's course data is available via stored arrays or CourseLibrary.
    static func oppCourseDataPresent(storedPars: [Int]?, storedHcs: [Int]?,
                                      courseName: String, matchIsNineHole: Bool) -> Bool {
        if let p = storedPars, let h = storedHcs,
           courseArraysUsable(pars: p, hcs: h, matchIsNineHole: matchIsNineHole) { return true }
        let norm = { (s: String) in s.lowercased() }
        return CourseLibrary.shared.courses.first { norm($0.name) == norm(courseName) } != nil
    }

    // Returns a CourseProfile from stored arrays (preferred) or CourseLibrary; nil when neither.
    // Exposed so the scoring path is unit-testable: profile.hcs feeds directly into stroke calcs.
    static func resolveOppCourseProfile(storedPars: [Int]?, storedHcs: [Int]?,
                                         courseName: String, matchIsNineHole: Bool) -> CourseProfile? {
        if let p = storedPars, let h = storedHcs,
           courseArraysUsable(pars: p, hcs: h, matchIsNineHole: matchIsNineHole) {
            return CourseProfile(name: courseName, pars: p, hcs: h)
        }
        let norm = { (s: String) in s.lowercased() }
        return CourseLibrary.shared.courses.first { norm($0.name) == norm(courseName) }
    }

    /// Pure predicate: returns true when a hidden nine should stay hidden.
    /// Extracted for unit testability — no UIKit or Supabase dependencies.
    static func shouldHideNine(
        missingCourse: Bool,
        nineComplete: Bool,
        matchEnded: Bool,
        myNineDone: Bool,
        oppLastScoreInterval: TimeInterval?
    ) -> Bool {
        guard missingCourse else { return false }
        if nineComplete { return false }
        if matchEnded   { return false }
        if myNineDone, let interval = oppLastScoreInterval, interval > 4 * 3600 { return false }
        return true
    }

    /// Seconds since the opponent's most recent score for the given nine.
    /// Falls back to seconds since match creation when the opponent has no scores yet.
    /// Returns nil only if no timestamp baseline is available.
    private func oppIdleInterval(front: Bool) -> TimeInterval? {
        let mySide  = GameManager.shared.currentGame?.remoteNassauSide ?? (amHost ? "A" : "B")
        let oppSide = mySide == "A" ? "B" : "A"
        let holeRange = front ? (1...9) : (10...18)

        let fmt1 = ISO8601DateFormatter()
        fmt1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fmt2 = ISO8601DateFormatter()
        let parse: (String) -> Date? = { fmt1.date(from: $0) ?? fmt2.date(from: $0) }

        let oppScores = receivedNassauScores.filter { $0.side == oppSide && holeRange.contains($0.hole) }
        let dates = oppScores.compactMap { $0.createdAt.flatMap(parse) }
        if let last = dates.max() { return Date().timeIntervalSince(last) }

        if let str = match?.createdAt, let d = parse(str) { return Date().timeIntervalSince(d) }
        return nil
    }

    // All distinct opponent names: opponentNames array → legacy opponentName → received scores.
    private func collectOpponentNames() -> [String] {
        let myLower = myName.lowercased()
        var names: [String] = []

        if let arr = match?.opponentNames {
            for n in arr {
                let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty && !names.contains(t) { names.append(t) }
            }
        }
        if let single = match?.opponentName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !single.isEmpty, !names.contains(single) {
            names.append(single)
        }
        for record in receivedScores {
            guard let pn = record.playerName else { continue }
            let t = pn.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && t.lowercased() != myLower && !names.contains(t) { names.append(t) }
        }
        return names
    }

    // MARK: - Standings calculation

    private func runningStatus(from pairs: [PairedHole]) -> [Int] {
        NassauPressDetector.runningStatus(from: pairs)
    }

    private typealias PressInfo = NassauPressDetector.Press

    private func detectPresses(
        pairs: [PairedHole],
        holeOffset: Int,
        segmentEndPos: Int,
        trigger: Int,
        stake: Double
    ) -> [PressInfo] {
        NassauPressDetector.detectLegacy(pairs: pairs, holeOffset: holeOffset,
                                         segmentEndPos: segmentEndPos, trigger: trigger, stake: stake)
    }

    // press_v2: each active segment watches its own score; unlimited, no press on last hole.
    private func detectPressesV2(
        pairs: [PairedHole],
        holeOffset: Int,
        segmentEndPos: Int,
        trigger: Int,
        stake: Double
    ) -> [PressInfo] {
        NassauPressDetector.detectV2(pairs: pairs, holeOffset: holeOffset,
                                     segmentEndPos: segmentEndPos, trigger: trigger, stake: stake)
    }

    // Result text for a segment or press, matching NassauEngine.summarizeSegment.
    private func segmentResultText(status: [Int], complete: Bool, t1: String, t2: String) -> String {
        let final = status.last ?? 0
        if complete {
            if final > 0 { return "\(t1) won \(final) up" }
            if final < 0 { return "\(t2) won \(abs(final)) up" }
            return "Halved"
        } else {
            if final > 0 { return "\(t1) \(final) up" }
            if final < 0 { return "\(t2) \(abs(final)) up" }
            return "All Square"
        }
    }

    // Short result for popup press lines — omits player name to prevent wrapping.
    private func pressResultText(status: [Int], complete: Bool) -> String {
        let final = status.last ?? 0
        if complete {
            if final > 0 { return "won \(final) up" }
            if final < 0 { return "\(abs(final)) down" }
            return "Halved"
        } else {
            if final > 0 { return "\(final) up" }
            if final < 0 { return "\(abs(final)) down" }
            return "All Square"
        }
    }

    // Hole-range label: "#13–18" normally, "#18" for a 1-hole press.
    private func holeRangeLabel(posLabel: String, startPos: Int, endPos: Int) -> String {
        startPos == endPos ? "\(posLabel)\(startPos)" : "\(posLabel)\(startPos)–\(endPos)"
    }

    private func segmentMoney(status: [Int], complete: Bool, stake: Double) -> Double {
        NassauPressDetector.segmentMoney(status: status, complete: complete, stake: stake)
    }

    private func buildPairingSection(ownerName: String, opponentName: String) -> PairingSection? {
        let frontPairs = buildPairedHoles(ownerName: ownerName, opponentName: opponentName, front: true)
        let backPairs  = buildPairedHoles(ownerName: ownerName, opponentName: opponentName, front: false)
        guard !frontPairs.isEmpty || !backPairs.isEmpty else { return nil }

        let frontStatus   = runningStatus(from: frontPairs)
        let backStatus    = runningStatus(from: backPairs)
        let overallStatus = runningStatus(from: frontPairs + backPairs)

        let stake     = match?.stake ?? 1.0
        let trigger   = match?.trigger ?? 2
        let pressMode = match.flatMap { NassauPressMode(rawValue: $0.pressMode ?? "") } ?? .auto

        let frontCommitted    = frontPairs.filter { $0.hostScore != nil && $0.opponentScore != nil }.count
        let backCommitted     = backPairs.filter  { $0.hostScore != nil && $0.opponentScore != nil }.count
        let isFrontComplete   = frontCommitted == 9
        let isBackComplete    = backCommitted  == 9
        let isOverallComplete = isFrontComplete && isBackComplete

        let t1 = ownerName.isEmpty    ? "P1" : ownerName
        let t2 = opponentName.isEmpty ? "P2" : opponentName

        let missingCourse = oppCourseMissingFromLibrary
        let ended         = matchIsEnded
        let myFrontDone   = frontPairs.filter { $0.hostScore != nil }.count >= 9
        let myBackDone    = backPairs.filter  { $0.hostScore != nil }.count >= 9
        let hidingFront = !frontPairs.isEmpty && Self.shouldHideNine(
            missingCourse: missingCourse,
            nineComplete:  isFrontComplete,
            matchEnded:    ended,
            myNineDone:    myFrontDone,
            oppLastScoreInterval: oppIdleInterval(front: true)
        )
        let hidingBack  = !backPairs.isEmpty && Self.shouldHideNine(
            missingCourse: missingCourse,
            nineComplete:  isBackComplete,
            matchEnded:    ended,
            myNineDone:    myBackDone,
            oppLastScoreInterval: oppIdleInterval(front: false)
        )

        // Waiting notes — first physically-ordered incomplete hole where a score is missing
        let frontWaiting: String? = {
            guard !isFrontComplete && !hidingFront else { return nil }
            let byHost = frontPairs.sorted { $0.hostPhysicalHole < $1.hostPhysicalHole }
            if let p = byHost.first(where: { $0.hostScore == nil }) {
                return "Score your hole \(p.hostPhysicalHole)"
            }
            let byOpp = frontPairs.sorted { $0.opponentPhysicalHole < $1.opponentPhysicalHole }
            if let p = byOpp.first(where: { $0.opponentScore == nil }) {
                return "Waiting on \(t2)'s hole \(p.opponentPhysicalHole)"
            }
            return nil
        }()
        let backWaiting: String? = {
            guard !isBackComplete && !hidingBack else { return nil }
            let byHost = backPairs.sorted { $0.hostPhysicalHole < $1.hostPhysicalHole }
            if let p = byHost.first(where: { $0.hostScore == nil }) {
                return "Score your hole \(p.hostPhysicalHole)"
            }
            let byOpp = backPairs.sorted { $0.opponentPhysicalHole < $1.opponentPhysicalHole }
            if let p = byOpp.first(where: { $0.opponentScore == nil }) {
                return "Waiting on \(t2)'s hole \(p.opponentPhysicalHole)"
            }
            return nil
        }()

        var rows: [SegmentRow] = [
            hidingFront
                ? makeHiddenRow("Front 9")
                : makeRow("Front 9",  status: frontStatus,   t1: t1, t2: t2, complete: isFrontComplete,
                          stake: stake, holesPlayed: frontCommitted, waitingNote: frontWaiting),
            hidingBack
                ? makeHiddenRow("Back 9")
                : makeRow("Back 9",   status: backStatus,    t1: t1, t2: t2, complete: isBackComplete,
                          stake: stake, holesPlayed: backCommitted, waitingNote: backWaiting),
            (hidingFront || hidingBack)
                ? makeHiddenRow("18 Holes")
                : makeRow("18 Holes", status: overallStatus, t1: t1, t2: t2, complete: isOverallComplete,
                          stake: stake, holesPlayed: frontCommitted + backCommitted, totalHoles: 18),
        ]

        if pressMode == .auto {
            let posLabel = isSameCourse ? "H" : "#"
            let isV2     = match?.games?.contains("press_v2") == true
            let frontPresses = isV2
                ? detectPressesV2(pairs: frontPairs, holeOffset: 0, segmentEndPos: 9,
                                  trigger: trigger, stake: stake)
                : detectPresses  (pairs: frontPairs, holeOffset: 0, segmentEndPos: 9,
                                  trigger: trigger, stake: stake)
            let backPresses  = isV2
                ? detectPressesV2(pairs: backPairs, holeOffset: 9, segmentEndPos: 18,
                                  trigger: trigger, stake: stake)
                : detectPresses  (pairs: backPairs, holeOffset: 9, segmentEndPos: 18,
                                  trigger: trigger, stake: stake)
            for (i, p) in (frontPresses + backPresses).enumerated() {
                let pressComplete  = p.endPos <= 9 ? isFrontComplete : isBackComplete
                let isPressFront   = p.endPos <= 9
                guard !(isPressFront ? hidingFront : hidingBack) else { continue }
                let label = "Press \(i + 1) · \(holeRangeLabel(posLabel: posLabel, startPos: p.startPos, endPos: p.endPos))"
                rows.append(makeRow(label, status: p.runningStatus, t1: t1, t2: t2,
                                    complete: pressComplete, stake: p.stake,
                                    holesPlayed: p.runningStatus.count,
                                    totalHoles: p.endPos - p.startPos + 1))
            }
        }

        // Total row
        let hasPending = rows.contains(where: { $0.isPending })
        let totalMoney = rows.reduce(0.0) { $0 + $1.moneyDelta }
        let totalStatus: String
        let totalWaiting: String?
        if hasPending {
            totalStatus  = "Pending"
            totalWaiting = nil
        } else if isOverallComplete {
            if totalMoney > 0      { totalStatus = "\(t1) +\(money(totalMoney))" }
            else if totalMoney < 0 { totalStatus = "\(t2) +\(money(-totalMoney))" }
            else                   { totalStatus = "Even · $0" }
            totalWaiting = nil
        } else {
            if totalMoney > 0      { totalStatus = "\(t1) +\(money(totalMoney))" }
            else if totalMoney < 0 { totalStatus = "\(t2) +\(money(-totalMoney))" }
            else                   { totalStatus = "All Square · $0" }
            var parts: [String] = []
            if !isFrontComplete { parts.append("Front 9") }
            if !isBackComplete  { parts.append("Back 9") }
            parts.append("Overall")
            if parts.count == 1 {
                totalWaiting = "\(parts[0]) still in play"
            } else if parts.count == 2 {
                totalWaiting = "\(parts[0]) & \(parts[1]) still in play"
            } else {
                totalWaiting = "\(parts[0]), \(parts[1]) & \(parts[2]) still in play"
            }
        }
        rows.append(SegmentRow(title: "Total", statusLine: totalStatus, isStatusMuted: false,
                               isComplete: isOverallComplete, moneyDelta: totalMoney,
                               isPending: hasPending, holesPlayed: 0, totalHoles: 18, waitingNote: totalWaiting))

        let courseA = amHost ? (match?.courseA ?? "") : (match?.courseB ?? "")
        let courseB = amHost ? (match?.courseB ?? "") : (match?.courseA ?? "")
        let title: String
        if !courseA.isEmpty && !courseB.isEmpty && courseA.lowercased() != courseB.lowercased() {
            title = "\(t1) (\(courseA)) vs \(t2) (\(courseB))"
        } else {
            title = "\(t1) vs \(t2)"
        }
        return PairingSection(title: title, rows: rows,
                              isOverallComplete: isOverallComplete,
                              ownerName: ownerName, opponentName: opponentName)
    }

    private func rebuildStandings() {
        let hostRaw = match?.hostName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if amHost {
            // Host: one section per opponent
            let me        = myName.isEmpty ? hostRaw : myName
            let opponents = collectOpponentNames()
            pairings = opponents.compactMap { buildPairingSection(ownerName: me, opponentName: $0) }
        } else {
            // Opponent: single 1v1 against the host
            let me   = myName.isEmpty ? "Me" : myName
            let host = hostRaw.isEmpty ? "Host" : hostRaw
            pairings = buildPairingSection(ownerName: me, opponentName: host).map { [$0] } ?? []
        }

        tableView.reloadData()
        finalButton?.isHidden = pairings.isEmpty
            || (!pairings.allSatisfy { $0.isOverallComplete } && !matchIsEnded)
    }

    private func makeRow(
        _ title: String,
        status: [Int],
        t1: String, t2: String,
        complete: Bool,
        stake: Double,
        holesPlayed: Int = 0,
        totalHoles: Int = 9,
        waitingNote: String? = nil
    ) -> SegmentRow {
        let last = status.last ?? 0
        let statusLine: String
        let moneyDelta: Double
        let isStatusMuted: Bool

        if status.isEmpty {
            statusLine    = "Not started"
            moneyDelta    = 0
            isStatusMuted = true
        } else if last > 0 {
            statusLine    = complete ? "\(t1) \(last) up · +\(money(stake))" : "\(t1) \(last) up"
            moneyDelta    = complete ? stake : 0
            isStatusMuted = false
        } else if last < 0 {
            statusLine    = complete ? "\(t2) \(abs(last)) up · +\(money(stake))" : "\(t2) \(abs(last)) up"
            moneyDelta    = complete ? -stake : 0
            isStatusMuted = false
        } else {
            statusLine    = complete ? "All Square · $0" : "All Square"
            moneyDelta    = 0
            isStatusMuted = false
        }

        return SegmentRow(title: title, statusLine: statusLine, isStatusMuted: isStatusMuted,
                          isComplete: complete, moneyDelta: moneyDelta, isPending: false,
                          holesPlayed: holesPlayed, totalHoles: totalHoles, waitingNote: waitingNote)
    }

    private func makeHiddenRow(_ title: String) -> SegmentRow {
        SegmentRow(title: title,
                   statusLine: "Pending",
                   isStatusMuted: false,
                   isComplete: false,
                   moneyDelta: 0,
                   isPending: true,
                   holesPlayed: 0,
                   totalHoles: 9,
                   waitingNote: "Results shown when both players finish")
    }

    // MARK: - Scorecard detail

    // Builds HC-paired hole data for Front 9 (front=true) or Back 9 (front=false).
    // Same course: pairs by physical hole number. Different courses: sorts each player's
    // scores by HC rank and pairs positionally (hardest vs hardest), so both devices
    // produce identical output from the same receivedScores regardless of who is "owner".
    func buildPairedHoles(ownerName: String, opponentName: String, front: Bool) -> [PairedHole] {
        let ownerLower    = ownerName.lowercased()
        let opponentLower = opponentName.lowercased()
        func hcRank(_ s: HoleScoreRecord) -> Int { s.holeHc ?? (s.hole + 1) }

        var ownerScores: [HoleScoreRecord] = []
        var oppScores:   [HoleScoreRecord] = []

        for s in receivedScores {
            guard s.hole >= 0, s.hole < STANDARD_HOLES,
                  let pn = s.playerName, !pn.isEmpty else { continue }
            let inRange = front ? (s.hole <= 8) : (s.hole >= 9)
            guard inRange else { continue }
            let pnLower = pn.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if      pnLower == ownerLower    { ownerScores.append(s) }
            else if pnLower == opponentLower { oppScores.append(s)   }
        }
        // Slot-based fallback: side A→slot 0, side B→slot 1
        if ownerScores.isEmpty || oppScores.isEmpty {
            // remoteNassauSide is set at create("A")/join("B") time — more reliable than amHost name comparison.
            let mySide  = GameManager.shared.currentGame?.remoteNassauSide ?? (amHost ? "A" : "B")
            let mySlot  = mySide == "A" ? 0 : 1
            let oppSlot = 1 - mySlot
            let inRange: (HoleScoreRecord) -> Bool = { s in
                s.hole >= 0 && s.hole < STANDARD_HOLES && (front ? s.hole <= 8 : s.hole >= 9)
            }
            let slotOwner = receivedScores.filter { $0.playerSlot == mySlot  && inRange($0) }
            let slotOpp   = receivedScores.filter { $0.playerSlot == oppSlot && inRange($0) }
            if ownerScores.isEmpty && !slotOwner.isEmpty { ownerScores = slotOwner }
            if oppScores.isEmpty   && !slotOpp.isEmpty   { oppScores   = slotOpp   }
        }

        let hostHc    = ownerScores.first?.playerHc ?? 0
        let oppHc     = oppScores.first?.playerHc   ?? 0
        let baseHC    = min(hostHc, oppHc)
        let hostDelta = max(0, hostHc - baseHC)
        let oppDelta  = max(0, oppHc  - baseHC)

        // Look up each player's CourseProfile for par-relative hole comparison.
        // Prefer stored arrays (agreed on at match time) over CourseLibrary lookup.
        let ownerCourseName = amHost ? (match?.courseA ?? "") : (match?.courseB ?? "")
        let oppCourseName   = amHost ? (match?.courseB ?? "") : (match?.courseA ?? "")
        func normCourse(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let isNine = match?.games?.contains("holes_9") == true
        let storedOwnerPars: [Int]? = amHost ? match?.parsA : match?.parsB
        let storedOwnerHcs:  [Int]? = amHost ? match?.hcsA  : match?.hcsB
        let storedOppPars:   [Int]? = amHost ? match?.parsB : match?.parsA
        let storedOppHcs:    [Int]? = amHost ? match?.hcsB  : match?.hcsA
        let ownerProfile = Self.resolveOppCourseProfile(storedPars: storedOwnerPars, storedHcs: storedOwnerHcs,
                                                          courseName: ownerCourseName, matchIsNineHole: isNine)
        let oppProfile   = Self.resolveOppCourseProfile(storedPars: storedOppPars, storedHcs: storedOppHcs,
                                                          courseName: oppCourseName, matchIsNineHole: isNine)

        func makePairedHole(rank: Int, o: HoleScoreRecord?, p: HoleScoreRecord?,
                            knownHostIdx: Int? = nil, knownOppIdx: Int? = nil) -> PairedHole {
            // Indices must be resolved before HC lookups so each player uses their own course's HC.
            let hostIdx = o?.hole ?? knownHostIdx ?? rank
            let oppIdx  = p?.hole ?? knownOppIdx  ?? rank
            // Per-player stroke indices: score record's holeHc first (works without profile),
            // then CourseProfile (authoritative for unscored holes), then slot rank fallback.
            let rawHostSI = o?.holeHc ?? ownerProfile?.hcs[safe: hostIdx] ?? (rank + 1)
            let rawOppSI  = p?.holeHc ?? oppProfile?.hcs[safe: oppIdx]   ?? (rank + 1)
            let hostSI = max(1, min(STANDARD_HOLES, rawHostSI == 0 ? STANDARD_HOLES : rawHostSI))
            let oppSI  = max(1, min(STANDARD_HOLES, rawOppSI  == 0 ? STANDARD_HOLES : rawOppSI))
            let hostStrokes = NassauEngine.pops(for: hostDelta, strokeIndex: hostSI)
            let oppStrokes  = NassauEngine.pops(for: oppDelta,  strokeIndex: oppSI)
            let hostNet: Int? = o.map { $0.grossScore - hostStrokes }
            let oppNet:  Int? = p.map { $0.grossScore - oppStrokes  }
            let hostPar = o.flatMap { ownerProfile?.pars[safe: $0.hole] }
                       ?? knownHostIdx.flatMap { ownerProfile?.pars[safe: $0] }
            let oppPar  = p.flatMap { oppProfile?.pars[safe: $0.hole] }
                       ?? knownOppIdx.flatMap { oppProfile?.pars[safe: $0] }
            return PairedHole(
                hcRank: rank + 1,
                hostPhysicalHole: hostIdx + 1,
                hostScore: o?.grossScore,
                hostNetScore: hostNet,
                hostStrokes: hostStrokes,
                hostPar: hostPar,
                opponentPhysicalHole: oppIdx + 1,
                opponentScore: p?.grossScore,
                opponentNetScore: oppNet,
                opponentStrokes: oppStrokes,
                opponentPar: oppPar,
                netResult: RemoteNassauScorer.holeWinner(netHost: hostNet, netOpp: oppNet,
                                                          parHost: hostPar, parOpp: oppPar)
            )
        }

        if isSameCourse {
            // Same course — match by physical hole number
            let range = front ? (0..<9) : (9..<STANDARD_HOLES)
            return range.compactMap { h -> PairedHole? in
                let o = ownerScores.first { $0.hole == h }
                let p = oppScores.first   { $0.hole == h }
                guard o != nil || p != nil else { return nil }
                return makePairedHole(rank: h, o: o, p: p)
            }
        } else {
            let range = front ? (0..<9) : (9..<STANDARD_HOLES)

            // Prefer stored pairing from DB (written by joiner at join time).
            // Stored as [courseA_idx, courseB_idx]; swap indices when viewing as joiner.
            if match?.games?.contains("pairing_v2") == true,
               RemoteNassauPairing.isValidStoredPairing(match?.pairing) {
                let allPairs  = match!.pairing!
                let slotRange = front ? (0..<9) : (9..<18)
                return slotRange.map { rank in
                    let pair     = allPairs[rank]
                    let ownerIdx = amHost ? pair[0] : pair[1]
                    let oppIdx   = amHost ? pair[1] : pair[0]
                    let o = ownerScores.first { $0.hole == ownerIdx }
                    let p = oppScores.first   { $0.hole == oppIdx   }
                    return makePairedHole(rank: rank, o: o, p: p,
                                         knownHostIdx: ownerIdx, knownOppIdx: oppIdx)
                }
            }

            // Fixed-slot path: always 9 slots ranked by HC from CourseProfile
            if let ownerProf = ownerProfile, let oppProf = oppProfile {
                // v2: par-first pairing ordered by HC-sum (fallback when stored pairing unavailable)
                if match?.games?.contains("pairing_v2") == true {
                    let pairs = RemoteNassauPairing.parFirstPairedIndices(
                        parsA: ownerProf.pars, hcsA: ownerProf.hcs,
                        parsB: oppProf.pars,   hcsB: oppProf.hcs,
                        range: range
                    )
                    return pairs.enumerated().map { (rank, pair) in
                        let o = ownerScores.first { $0.hole == pair.indexA }
                        let p = oppScores.first   { $0.hole == pair.indexB }
                        return makePairedHole(rank: rank, o: o, p: p,
                                              knownHostIdx: pair.indexA, knownOppIdx: pair.indexB)
                    }
                }
                // v1: sort each course independently by HC
                let ownerOrder = RemoteNassauPairing.hcSortedIndices(hcs: ownerProf.hcs, range: range)
                let oppOrder   = RemoteNassauPairing.hcSortedIndices(hcs: oppProf.hcs,   range: range)
                return (0..<9).map { rank in
                    let ownerIdx = ownerOrder[rank]
                    let oppIdx   = oppOrder[rank]
                    let o = ownerScores.first { $0.hole == ownerIdx }
                    let p = oppScores.first   { $0.hole == oppIdx   }
                    return makePairedHole(rank: rank, o: o, p: p)
                }
            }

            // Fallback: reconstruct HC order from per-hole HC values in received scores.
            // Unplayed holes get HC=999 so they sort to the end but still occupy fixed slots.
            var ownerHcArray = Array(repeating: 999, count: STANDARD_HOLES)
            var oppHcArray   = Array(repeating: 999, count: STANDARD_HOLES)
            for s in ownerScores { if let hc = s.holeHc { ownerHcArray[s.hole] = hc } }
            for s in oppScores   { if let hc = s.holeHc { oppHcArray[s.hole]   = hc } }

            let hasHcData = ownerHcArray.contains { $0 != 999 } || oppHcArray.contains { $0 != 999 }
            if hasHcData {
                let ownerOrder = RemoteNassauPairing.hcSortedIndices(hcs: ownerHcArray, range: range)
                let oppOrder   = RemoteNassauPairing.hcSortedIndices(hcs: oppHcArray,   range: range)
                return (0..<9).map { rank in
                    let ownerIdx = ownerOrder[rank]
                    let oppIdx   = oppOrder[rank]
                    let o = ownerScores.first { $0.hole == ownerIdx }
                    let p = oppScores.first   { $0.hole == oppIdx   }
                    return makePairedHole(rank: rank, o: o, p: p)
                }
            }

            // True fallback: no HC data at all — 9 fixed slots in physical hole order
            return range.map { h in
                let o = ownerScores.first { $0.hole == h }
                let p = oppScores.first   { $0.hole == h }
                return makePairedHole(rank: h - range.lowerBound, o: o, p: p)
            }
        }
    }

    // MARK: - Final result

    @objc private func scorecardTapped() {
        guard let section = pairings.first else { return }
        let front = buildPairedHoles(ownerName: section.ownerName, opponentName: section.opponentName, front: true)
        let back  = buildPairedHoles(ownerName: section.ownerName, opponentName: section.opponentName, front: false)
        let isFrontDone  = front.filter { $0.hostScore != nil && $0.opponentScore != nil }.count == min(9, front.count)
        let isBackDone   = back.isEmpty || back.filter { $0.hostScore != nil && $0.opponentScore != nil }.count == min(9, back.count)
        let myFrontDone  = front.filter { $0.hostScore != nil }.count >= min(9, front.count)
        let myBackDone   = back.isEmpty || back.filter { $0.hostScore != nil }.count >= min(9, back.count)
        let missing      = oppCourseMissingFromLibrary
        let ended        = matchIsEnded
        let hidingFront  = Self.shouldHideNine(missingCourse: missing, nineComplete: isFrontDone,
                                               matchEnded: ended, myNineDone: myFrontDone,
                                               oppLastScoreInterval: oppIdleInterval(front: true))
        let hidingBack   = Self.shouldHideNine(missingCourse: missing, nineComplete: isBackDone,
                                               matchEnded: ended, myNineDone: myBackDone,
                                               oppLastScoreInterval: oppIdleInterval(front: false))
        let hideResults  = hidingFront || hidingBack
        let config = scorecardConfig(ownerName: section.ownerName, opponentName: section.opponentName,
                                     pairs: front + back, title: "Scorecard", hideResults: hideResults)
        navigationController?.pushViewController(NassauScorecardViewController(config: config), animated: true)
    }

    // Builds a ScorecardConfig from match settings + pre-built pairs.
    private func scorecardConfig(ownerName: String, opponentName: String,
                                 pairs: [PairedHole], title: String,
                                 hideResults: Bool = false) -> ScorecardConfig {
        let stake     = match?.stake ?? 1.0
        let trigger   = match?.trigger ?? 2
        let pressMode = match.flatMap { NassauPressMode(rawValue: $0.pressMode ?? "") } ?? .auto
        let isV2      = match?.games?.contains("press_v2") == true
        let ownerCourse    = amHost ? (match?.courseA ?? "") : (match?.courseB ?? "")
        let opponentCourse = amHost ? (match?.courseB ?? "") : (match?.courseA ?? "")
        var config = ScorecardConfig(
            ownerName: ownerName.isEmpty    ? "You" : ownerName,
            opponentName: opponentName.isEmpty ? "Opp" : opponentName,
            ownerCourse:    ownerCourse,
            opponentCourse: opponentCourse,
            pairs: pairs,
            stake: stake, trigger: trigger,
            pressMode: pressMode, isV2: isV2,
            isSameCourse: isSameCourse,
            posLabel: isSameCourse ? "H" : "#",
            title: title
        )
        config.hideResults = hideResults
        return config
    }

    @objc private func finalResultTapped() {
        let hostRaw = match?.hostName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pairingArgs: [(owner: String, opponent: String)]

        if amHost {
            let me = myName.isEmpty ? hostRaw : myName
            pairingArgs = collectOpponentNames().map { (owner: me, opponent: $0) }
        } else {
            let me   = myName.isEmpty ? "Me" : myName
            let host = hostRaw.isEmpty ? "Host" : hostRaw
            pairingArgs = [(owner: me, opponent: host)]
        }

        let stake     = match?.stake ?? 1.0
        let trigger   = match?.trigger ?? 2
        let pressMode = match.flatMap { NassauPressMode(rawValue: $0.pressMode ?? "") } ?? .auto
        let posLabel  = isSameCourse ? "H" : "#"

        var bodyParts: [String] = []
        for pair in pairingArgs {
            let t1 = pair.owner.isEmpty    ? "P1" : pair.owner
            let t2 = pair.opponent.isEmpty ? "P2" : pair.opponent

            let frontPairs = buildPairedHoles(ownerName: pair.owner, opponentName: pair.opponent, front: true)
            let backPairs  = buildPairedHoles(ownerName: pair.owner, opponentName: pair.opponent, front: false)
            guard !frontPairs.isEmpty || !backPairs.isEmpty else { continue }

            let frontStatus   = runningStatus(from: frontPairs)
            let backStatus    = runningStatus(from: backPairs)
            let overallStatus = runningStatus(from: frontPairs + backPairs)

            let isFrontComplete   = frontPairs.filter { $0.hostScore != nil && $0.opponentScore != nil }.count == 9
            let isBackComplete    = backPairs.filter  { $0.hostScore != nil && $0.opponentScore != nil }.count == 9
            let isOverallComplete = isFrontComplete && isBackComplete

            var lines = ["\(t1) vs \(t2)"]
            lines.append("  Front 9: \(segmentResultText(status: frontStatus,   complete: isFrontComplete,   t1: t1, t2: t2))")
            lines.append("  Back 9:  \(segmentResultText(status: backStatus,    complete: isBackComplete,    t1: t1, t2: t2))")
            lines.append("  18 Holes: \(segmentResultText(status: overallStatus, complete: isOverallComplete, t1: t1, t2: t2))")

            var totalMoney = segmentMoney(status: frontStatus,   complete: isFrontComplete,   stake: stake)
                           + segmentMoney(status: backStatus,    complete: isBackComplete,    stake: stake)
                           + segmentMoney(status: overallStatus, complete: isOverallComplete, stake: stake)

            if pressMode == .auto {
                let isV2 = match?.games?.contains("press_v2") == true
                let frontPresses = isV2
                    ? detectPressesV2(pairs: frontPairs, holeOffset: 0, segmentEndPos: 9,
                                      trigger: trigger, stake: stake)
                    : detectPresses  (pairs: frontPairs, holeOffset: 0, segmentEndPos: 9,
                                      trigger: trigger, stake: stake)
                let backPresses  = isV2
                    ? detectPressesV2(pairs: backPairs, holeOffset: 9, segmentEndPos: 18,
                                      trigger: trigger, stake: stake)
                    : detectPresses  (pairs: backPairs, holeOffset: 9, segmentEndPos: 18,
                                      trigger: trigger, stake: stake)
                for (i, p) in (frontPresses + backPresses).enumerated() {
                    let pressComplete = p.endPos <= 9 ? isFrontComplete : isBackComplete
                    let label = "Press \(i + 1) · \(holeRangeLabel(posLabel: posLabel, startPos: p.startPos, endPos: p.endPos))"
                    lines.append("  \(label): \(pressResultText(status: p.runningStatus, complete: pressComplete))")
                    totalMoney += segmentMoney(status: p.runningStatus, complete: pressComplete, stake: p.stake)
                }
            }

            let netText: String
            if totalMoney > 0      { netText = "\(t1) +\(money(totalMoney))" }
            else if totalMoney < 0 { netText = "\(t2) +\(money(-totalMoney))" }
            else                   { netText = "Even" }
            lines.append("  Net: \(netText)")

            bodyParts.append(lines.joined(separator: "\n"))
        }

        let body = bodyParts.joined(separator: "\n\n")
        let ac = UIAlertController(
            title: "Final Result",
            message: body.isEmpty ? "No results available." : body,
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Done", style: .default))
        present(ac, animated: true)
    }

    // MARK: - Code share

    @objc private func codeTapped() {
        guard let code = match?.code else { return }
        let link = "wolfmore://match?code=\(code)"
        UIPasteboard.general.string = link
        let avc = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        if let pop = avc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: 60, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        present(avc, animated: true)
    }

    // MARK: - Refresh

    @objc private func refreshTapped() {
        setStatus(live: false)
        Task { await refreshScores() }
    }

    // MARK: - Connection status

    private func setStatus(live: Bool) {
        statusLabel.text      = live ? "● Live" : "● Reconnecting…"
        statusLabel.textColor = live ? .systemGreen : .systemYellow
    }

    // MARK: - Helpers

    private func money(_ value: Double) -> String {
        value == floor(value) ? "$\(Int(value))" : String(format: "$%.2f", value)
    }
}

// MARK: - UITableViewDataSource

extension LiveNassauViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        max(pairings.count, 1)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard section < pairings.count else { return 0 }
        return pairings[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard section < pairings.count else { return "Standings" }
        return pairings[section].title
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        nil  // Total is now a row
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row  = pairings[indexPath.section].rows[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: NassauResultCardCell.reuseID,
                                                 for: indexPath) as! NassauResultCardCell
        cell.configure(with: row.viewModel)
        cell.selectionStyle = (indexPath.row == 0 || indexPath.row == 1) && !row.isPending
            ? .default : .none
        return cell
    }
}

// MARK: - UITableViewDelegate

extension LiveNassauViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section < pairings.count else { return nil }
        let header = UITableViewHeaderFooterView()
        var config = header.defaultContentConfiguration()
        config.text = pairings[section].title
        config.textProperties.numberOfLines = 0
        header.contentConfiguration = config
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, estimatedHeightForHeaderInSection section: Int) -> CGFloat { 44 }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        // Rows 0 (Front 9) and 1 (Back 9) drill into the scorecard
        guard indexPath.section < pairings.count,
              indexPath.row == 0 || indexPath.row == 1 else { return }
        let section = pairings[indexPath.section]
        // Don't drill into a nine whose results are still pending
        guard !section.rows[indexPath.row].isPending else { return }
        let front   = indexPath.row == 0
        let pairs  = buildPairedHoles(ownerName: section.ownerName, opponentName: section.opponentName, front: front)
        let title  = front ? "Front 9" : "Back 9"
        let config = scorecardConfig(ownerName: section.ownerName, opponentName: section.opponentName,
                                     pairs: pairs, title: title)
        navigationController?.pushViewController(NassauScorecardViewController(config: config), animated: true)
    }
}

extension LiveNassauViewController {
    /// Re-fetches the match record and all hole scores; rebuilds standings on main actor.
    @discardableResult
    func refreshScores() async -> Bool {
        guard let matchId = match?.id else { return false }
        do {
            async let freshMatch        = SupabaseService.shared.fetchMatch(id: matchId)
            async let nassauHoles       = SupabaseService.shared.fetchRemoteNassauHoles(matchId: matchId)
            async let legacyHoleScores  = SupabaseService.shared.fetchHoleScores(matchId: matchId)
            let (m, nassau, legacy) = try await (freshMatch, nassauHoles, legacyHoleScores)
            // Prefer remote_nassau_hole_scores when populated; fall back to hole_scores for
            // older matches that only have data in the legacy table.
            let scores: [HoleScoreRecord] = nassau.isEmpty
                ? legacy
                : nassau.compactMap { $0.toHoleScoreRecord() }
            await MainActor.run {
                if !nassau.isEmpty { self.receivedNassauScores = nassau }
                self.match = m
                self.receivedScores = scores
                self.rebuildStandings()
                self.setStatus(live: true)
                print("DEBUG refresh: nassau=\(nassau.count) legacy=\(legacy.count) using=\(scores.count) courseA=\(m.courseA ?? "nil") courseB=\(m.courseB ?? "nil")")
            }
            return true
        } catch {
            await MainActor.run { self.setStatus(live: false) }
            return false
        }
    }
}
