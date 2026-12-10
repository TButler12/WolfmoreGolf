import UIKit

final class WolfSpectatorViewController: UIViewController {

    // MARK: - External input
    var sessionCode: String = ""
    var isEmbedded: Bool = false

    // MARK: - Multi-session state
    private var sessions: [WolfSession] = []
    private var holeResultsBySessionId: [String: [Int: WolfHoleResult]] = [:]
    private var currentSessionIndex: Int = 0

    private var currentSession: WolfSession? {
        sessions.indices.contains(currentSessionIndex) ? sessions[currentSessionIndex] : nil
    }
    private var currentHoleResults: [Int: WolfHoleResult] {
        guard let id = currentSession?.id else { return [:] }
        return holeResultsBySessionId[id] ?? [:]
    }

    // MARK: - UI
    private let tabContainerView = UIView()
    private let tabRow1          = UIStackView()   // sessions 0-4
    private let tabRow2          = UIStackView()   // sessions 5-9
    private var tabContainerHeightConstraint: NSLayoutConstraint?
    private var tabButtons: [UIButton] = []
    private var addSessionBarButton: UIBarButtonItem?
    private var embeddedToolbar: UIToolbar?
    private var embeddedAddButton: UIBarButtonItem?
    private var tabTopToSafeArea: NSLayoutConstraint?
    private var tabTopToToolbar: NSLayoutConstraint?
    private let statusBanner     = UILabel()

    private let sessionInfoLabel  = UILabel()
    private var sessionInfoHeight: NSLayoutConstraint?
    private let eventChipButton   = UIButton(type: .system)

    private let formatBannerLabel = UILabel()
    private var formatBannerHeight: NSLayoutConstraint?

    private let namesHeaderView  = UIView()
    private let cachedHeaderCell = WolfHoleCell(style: .default, reuseIdentifier: nil)
    private let tableView        = UITableView(frame: .zero, style: .insetGrouped)
    private let loadingView      = UIActivityIndicatorView(style: .large)

    private let savedCodesKey = "watchedWolfSessions"
    private let maxSessions   = 10

    private var pollTimer: Timer?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Live Match"
        navigationItem.prompt = "Long-press a tab to remove it"
        view.backgroundColor = .systemBackground
        setupTabBar()
        setupStatusBanner()
        setupSessionInfo()
        setupFormatBanner()
        setupNamesHeader()
        setupTableView()
        setupLoadingView()
        setupEmbeddedToolbar()
        loadInitialSessions()
        let trashButton = UIBarButtonItem(
            image: UIImage(systemName: "trash"),
            style: .plain,
            target: self,
            action: #selector(clearAllTapped)
        )
        trashButton.tintColor = .systemRed
        let refreshButton = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(refreshTapped)
        )
        let addButton = UIBarButtonItem(
            barButtonSystemItem: .add,
            target: self,
            action: #selector(addSessionTapped)
        )
        addSessionBarButton = addButton
        navigationItem.rightBarButtonItems = [trashButton, refreshButton, addButton]
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func appDidBecomeActive() {
        refreshTapped()
        Task {
            for session in sessions {
                await subscribeToSession(session)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.refreshTapped()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
        let toUnsub = sessions
        Task {
            for session in toUnsub {
                await SupabaseService.shared.unsubscribeFromWolfSession(sessionId: session.id)
            }
        }
    }

    // MARK: - Setup

    private func setupTabBar() {
        tabContainerView.translatesAutoresizingMaskIntoConstraints = false
        tabContainerView.backgroundColor = .systemBackground
        view.addSubview(tabContainerView)

        let hConstraint = tabContainerView.heightAnchor.constraint(equalToConstant: 44)
        tabContainerHeightConstraint = hConstraint
        let topC = tabContainerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        tabTopToSafeArea = topC
        NSLayoutConstraint.activate([
            topC,
            tabContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hConstraint,
        ])

        func configureRow(_ row: UIStackView) {
            row.axis         = .horizontal
            row.spacing      = 6
            row.alignment    = .fill
            row.distribution = .fillEqually
            row.translatesAutoresizingMaskIntoConstraints = false
            tabContainerView.addSubview(row)
        }
        configureRow(tabRow1)
        configureRow(tabRow2)
        tabRow2.isHidden = true

        NSLayoutConstraint.activate([
            tabRow1.topAnchor.constraint(equalTo: tabContainerView.topAnchor, constant: 6),
            tabRow1.leadingAnchor.constraint(equalTo: tabContainerView.leadingAnchor, constant: 12),
            tabRow1.trailingAnchor.constraint(equalTo: tabContainerView.trailingAnchor, constant: -12),
            tabRow1.heightAnchor.constraint(equalToConstant: 32),

            tabRow2.topAnchor.constraint(equalTo: tabRow1.bottomAnchor, constant: 6),
            tabRow2.leadingAnchor.constraint(equalTo: tabContainerView.leadingAnchor, constant: 12),
            tabRow2.trailingAnchor.constraint(equalTo: tabContainerView.trailingAnchor, constant: -12),
            tabRow2.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    private func setupStatusBanner() {
        statusBanner.translatesAutoresizingMaskIntoConstraints = false
        statusBanner.textAlignment   = .center
        statusBanner.font            = .systemFont(ofSize: 13, weight: .semibold)
        statusBanner.textColor       = .white
        statusBanner.backgroundColor = .systemGreen
        statusBanner.text            = "LIVE"
        statusBanner.isHidden        = true
        view.addSubview(statusBanner)
        NSLayoutConstraint.activate([
            statusBanner.topAnchor.constraint(equalTo: tabContainerView.bottomAnchor),
            statusBanner.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBanner.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBanner.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    private func setupSessionInfo() {
        sessionInfoLabel.translatesAutoresizingMaskIntoConstraints = false
        sessionInfoLabel.textAlignment   = .center
        sessionInfoLabel.numberOfLines   = 1
        sessionInfoLabel.backgroundColor = .systemBackground
        view.addSubview(sessionInfoLabel)
        let h = sessionInfoLabel.heightAnchor.constraint(equalToConstant: 0)
        sessionInfoHeight = h
        NSLayoutConstraint.activate([
            sessionInfoLabel.topAnchor.constraint(equalTo: statusBanner.bottomAnchor),
            sessionInfoLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sessionInfoLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            h,
        ])

        eventChipButton.translatesAutoresizingMaskIntoConstraints = false
        eventChipButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        eventChipButton.setTitleColor(.wolfMoreGreen, for: .normal)
        eventChipButton.isHidden = true
        eventChipButton.addTarget(self, action: #selector(eventChipTapped), for: .touchUpInside)
        view.addSubview(eventChipButton)
        NSLayoutConstraint.activate([
            eventChipButton.centerYAnchor.constraint(equalTo: sessionInfoLabel.centerYAnchor),
            eventChipButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
        ])
    }

    private func setupFormatBanner() {
        formatBannerLabel.translatesAutoresizingMaskIntoConstraints = false
        formatBannerLabel.textAlignment   = .center
        formatBannerLabel.font            = .systemFont(ofSize: 12, weight: .semibold)
        formatBannerLabel.textColor       = .secondaryLabel
        formatBannerLabel.backgroundColor = .systemGroupedBackground
        formatBannerLabel.numberOfLines   = 2
        view.addSubview(formatBannerLabel)
        let h = formatBannerLabel.heightAnchor.constraint(equalToConstant: 0)
        formatBannerHeight = h
        NSLayoutConstraint.activate([
            formatBannerLabel.topAnchor.constraint(equalTo: sessionInfoLabel.bottomAnchor),
            formatBannerLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            formatBannerLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            h,
        ])
    }

    private func setupNamesHeader() {
        namesHeaderView.translatesAutoresizingMaskIntoConstraints = false
        namesHeaderView.backgroundColor = .systemGroupedBackground
        namesHeaderView.isHidden = true
        view.addSubview(namesHeaderView)
        NSLayoutConstraint.activate([
            namesHeaderView.topAnchor.constraint(equalTo: formatBannerLabel.bottomAnchor),
            namesHeaderView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            namesHeaderView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),
            namesHeaderView.heightAnchor.constraint(equalToConstant: 44),
        ])

        cachedHeaderCell.translatesAutoresizingMaskIntoConstraints = false
        cachedHeaderCell.backgroundColor = .systemGroupedBackground
        namesHeaderView.addSubview(cachedHeaderCell)
        NSLayoutConstraint.activate([
            cachedHeaderCell.topAnchor.constraint(equalTo: namesHeaderView.topAnchor),
            cachedHeaderCell.leadingAnchor.constraint(equalTo: namesHeaderView.leadingAnchor),
            cachedHeaderCell.trailingAnchor.constraint(equalTo: namesHeaderView.trailingAnchor),
            cachedHeaderCell.bottomAnchor.constraint(equalTo: namesHeaderView.bottomAnchor),
        ])
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate   = self
        tableView.register(WolfHoleCell.self, forCellReuseIdentifier: WolfHoleCell.reuseID)
        tableView.rowHeight          = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        tableView.contentInsetAdjustmentBehavior = .automatic
        tableView.contentInset          = UIEdgeInsets(top: 0, left: 0, bottom: 83, right: 0)
        tableView.verticalScrollIndicatorInsets = UIEdgeInsets(top: 0, left: 0, bottom: 83, right: 0)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: namesHeaderView.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func setupLoadingView() {
        loadingView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loadingView)
        NSLayoutConstraint.activate([
            loadingView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        loadingView.startAnimating()
    }

    private func setupEmbeddedToolbar() {
        let toolbar = UIToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isHidden = true
        view.addSubview(toolbar)

        let trash = UIBarButtonItem(image: UIImage(systemName: "trash"), style: .plain,
                                    target: self, action: #selector(clearAllTapped))
        trash.tintColor = .systemRed
        let refresh = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain,
                                      target: self, action: #selector(refreshTapped))
        let add = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addSessionTapped))
        embeddedAddButton = add
        toolbar.items = [add, UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), refresh, trash]

        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        tabTopToToolbar = tabContainerView.topAnchor.constraint(equalTo: toolbar.bottomAnchor)
        embeddedToolbar = toolbar
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent != nil { applyEmbeddedLayout() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyEmbeddedLayout()
    }

    private func applyEmbeddedLayout() {
        embeddedToolbar?.isHidden = !isEmbedded
        if isEmbedded {
            tabTopToSafeArea?.isActive = false
            tabTopToToolbar?.isActive = true
        } else {
            tabTopToToolbar?.isActive = false
            tabTopToSafeArea?.isActive = true
        }
        if isEmbedded { embeddedToolbar.map { view.bringSubviewToFront($0) } }
    }

    // MARK: - Tab bar

    private func rebuildTabBar() {
        for row in [tabRow1, tabRow2] {
            row.arrangedSubviews.forEach { row.removeArrangedSubview($0); $0.removeFromSuperview() }
        }
        tabButtons = []

        var nameCounts: [String: Int] = [:]
        for session in sessions {
            if let name = session.groupName, !name.isEmpty {
                nameCounts[name, default: 0] += 1
            }
        }

        for (i, session) in sessions.enumerated() {
            let label: String
            if let name = session.groupName, !name.isEmpty {
                if (nameCounts[name] ?? 0) > 1 {
                    label = "\(name) · \(session.code.prefix(3))"
                } else {
                    label = name
                }
            } else {
                label = session.code
            }
            let btn = makeTabButton(label: label, index: i)
            tabButtons.append(btn)
            if i < 5 { tabRow1.addArrangedSubview(btn) }
            else      { tabRow2.addArrangedSubview(btn) }
        }

        let needsRow2 = sessions.count > 5
        tabRow2.isHidden = !needsRow2
        // 6 + 6 (top/row gaps) + 32 (row1) + 6 (gap) + 32 (row2) + 6 (bottom) = 88
        let newH: CGFloat = needsRow2 ? 88 : 44
        if tabContainerHeightConstraint?.constant != newH {
            tabContainerHeightConstraint?.constant = newH
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }

        addSessionBarButton?.isEnabled = sessions.count < maxSessions
        embeddedAddButton?.isEnabled   = sessions.count < maxSessions

        updateTabHighlight()
    }

    private func makeTabButton(label: String, index: Int) -> UIButton {
        var cfg = UIButton.Configuration.filled()
        cfg.title = label
        cfg.cornerStyle = .capsule
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        cfg.baseBackgroundColor = .systemGray5
        cfg.baseForegroundColor = .label
        cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
            return out
        }
        let btn = UIButton(configuration: cfg)
        btn.tag = index
        btn.addTarget(self, action: #selector(tabButtonTapped(_:)), for: .touchUpInside)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(tabLongPressed(_:)))
        btn.addGestureRecognizer(lp)
        return btn
    }

    private func updateTabHighlight() {
        for (i, btn) in tabButtons.enumerated() {
            var cfg = btn.configuration ?? UIButton.Configuration.filled()
            if i == currentSessionIndex {
                cfg.baseBackgroundColor = .wolfMoreGreen
                cfg.baseForegroundColor = .white
            } else {
                cfg.baseBackgroundColor = .systemGray5
                cfg.baseForegroundColor = .label
            }
            btn.configuration = cfg
        }
    }

    // MARK: - Session loading

    private func loadInitialSessions() {
        var codesToLoad: [String] = []
        let upper = sessionCode.uppercased()
        if !upper.isEmpty {
            if isEventCode(upper) {
                // Route event codes directly to LiveEventViewController
                DispatchQueue.main.async { self.openLiveEvent(code: upper) }
                loadingView.stopAnimating()
                loadingView.isHidden = true
                return
            }
            codesToLoad.append(upper)
        }

        let saved = UserDefaults.standard.stringArray(forKey: savedCodesKey) ?? []
        for code in saved where !codesToLoad.contains(code) && codesToLoad.count < maxSessions {
            codesToLoad.append(code)
        }

        guard !codesToLoad.isEmpty else {
            loadingView.stopAnimating()
            loadingView.isHidden = true
            return
        }

        Task {
            var loaded: [WolfSession] = []
            var resultsBySessionId: [String: [Int: WolfHoleResult]] = [:]

            for code in codesToLoad {
                guard let session = try? await SupabaseService.shared.fetchWolfSessionByCode(code: code) else { continue }
                loaded.append(session)
                let results: [WolfHoleResult]
                do {
                    results = try await SupabaseService.shared.fetchWolfHoleResults(sessionId: session.id)
                } catch {
                    print("ERROR fetchWolfHoleResults for \(session.id): \(error)")
                    results = []
                }
                print("DEBUG wolf fetch loaded: \(results.count) holes for session \(session.id)")
                for r in results {
                    print("DEBUG wolfHoleResult hole=\(r.hole) wolfSlot=\(String(describing: r.wolfSlot)) teamWon=\(String(describing: r.teamWon)) moneyDeltas=\(String(describing: r.moneyDeltas))")
                }
                var dict: [Int: WolfHoleResult] = [:]
                for r in results { dict[r.hole] = r }
                resultsBySessionId[session.id] = dict
            }

            DispatchQueue.main.async {
                self.loadingView.stopAnimating()
                self.loadingView.isHidden = true
                guard !loaded.isEmpty else {
                    self.showError(NSError(
                        domain: "WolfmoreGolf", code: 404,
                        userInfo: [NSLocalizedDescriptionKey: "Session not found. Check the code and try again."]))
                    return
                }
                self.sessions = loaded
                self.holeResultsBySessionId = resultsBySessionId
                self.currentSessionIndex = 0
                self.rebuildTabBar()
                self.applyCurrentSession()
                self.saveSessionCodes()
                Task { for session in loaded { await self.subscribeToSession(session) } }
            }
        }
    }

    private var currentSessionIsBestBall: Bool {
        currentHoleResults.values.contains { $0.decision == "bestball" }
    }
    private var currentSessionIsMatchPlay: Bool {
        currentHoleResults.values.contains { $0.decision == "matchplay" || $0.decision == "bestball" }
    }

    private func applyFormatBanner(session: WolfSession, results: [WolfHoleResult]) {
        let isBB = results.contains { $0.decision == "bestball" }
        let isMP = isBB || results.contains { $0.decision == "matchplay" }
        guard isMP, let first = results.first(where: { $0.wolfSlot != nil }) else {
            formatBannerHeight?.constant = 0
            formatBannerLabel.text = nil
            return
        }
        let names = session.playerNames
        let teamASeats = [first.wolfSlot, first.partnerSlot].compactMap { $0 }
        let teamBSeats = names.indices.filter { !teamASeats.contains($0) }

        func short(_ seat: Int) -> String {
            guard seat < names.count else { return "P\(seat+1)" }
            let n = names[seat].trimmingCharacters(in: .whitespaces)
            return n.components(separatedBy: " ").first ?? n
        }
        let formatName = isBB ? "Team Stroke Play" : "Match Play"
        let parsedSeats = results.first(where: { $0.mpSeats != nil })?
            .mpSeats?.split(separator: ",").compactMap({ Int($0) }) ?? []
        let pairing: String
        if parsedSeats.count >= 4 {
            pairing = "\(short(parsedSeats[0])) vs \(short(parsedSeats[1])) · \(short(parsedSeats[2])) vs \(short(parsedSeats[3]))"
        } else {
            let aNames = teamASeats.map(short).joined(separator: " & ")
            let bNames = teamBSeats.map(short).joined(separator: " & ")
            pairing = (!aNames.isEmpty && !bNames.isEmpty) ? "\(aNames) vs \(bNames)" : ""
        }
        formatBannerLabel.text = pairing.isEmpty ? formatName : "\(formatName)  ·  \(pairing)"
        formatBannerHeight?.constant = 36
    }

    private func applyCurrentSession() {
        guard let session = currentSession else { return }
        applySessionStatus(session.status)
        updateSessionInfoLabel(session: session)
        let results = Array(currentHoleResults.values)
        let isBB = results.contains { $0.decision == "bestball" }
        let isMP = isBB || results.contains { $0.decision == "matchplay" }
        let hdrFirst = results.first(where: { $0.wolfSlot != nil })
        let hdrTeamA = [hdrFirst?.wolfSlot, hdrFirst?.partnerSlot].compactMap { $0 }
        let hdrOrdered: [Int] = isBB ? hdrTeamA + session.playerNames.indices.filter { !hdrTeamA.contains($0) } : []
        cachedHeaderCell.configureAsHeader(playerNames: session.playerNames, isMatchPlay: isMP, isBestBall: isBB,
                                           orderedSeats: hdrOrdered)
        applyFormatBanner(session: session, results: results)
        namesHeaderView.isHidden = false
        tableView.reloadData()
    }

    private func updateSessionInfoLabel(session: WolfSession) {
        let hasEventCode = session.eventCode != nil && !(session.eventCode?.isEmpty ?? true)
        if let name = session.groupName, !name.isEmpty {
            let str = NSMutableAttributedString(
                string: name,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                    .foregroundColor: UIColor.label
                ]
            )
            str.append(NSAttributedString(
                string: "  \(session.code)",
                attributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 10, weight: .regular),
                    .foregroundColor: UIColor.secondaryLabel
                ]
            ))
            sessionInfoLabel.attributedText = str
            sessionInfoHeight?.constant = 28
        } else if hasEventCode {
            sessionInfoLabel.attributedText = nil
            sessionInfoHeight?.constant = 28
        } else {
            sessionInfoHeight?.constant = 0
            sessionInfoLabel.attributedText = nil
        }
        if hasEventCode {
            eventChipButton.setTitle("Event Board ›", for: .normal)
            eventChipButton.isHidden = false
        } else {
            eventChipButton.isHidden = true
        }
    }

    @objc private func eventChipTapped() {
        guard let evCode = currentSession?.eventCode else { return }
        openLiveEvent(code: evCode)
    }

    @objc private func refreshTapped() {
        guard let session = currentSession else { return }
        let sessionId = session.id
        Task {
            let results: [WolfHoleResult]
            do {
                results = try await SupabaseService.shared.fetchWolfHoleResults(sessionId: sessionId)
            } catch {
                print("ERROR fetchWolfHoleResults for \(sessionId): \(error)")
                results = []
            }
            print("DEBUG wolf fetch loaded: \(results.count) holes for session \(sessionId)")
            for r in results {
                print("DEBUG wolfHoleResult hole=\(r.hole) wolfSlot=\(String(describing: r.wolfSlot)) teamWon=\(String(describing: r.teamWon)) moneyDeltas=\(String(describing: r.moneyDeltas))")
            }
            var dict: [Int: WolfHoleResult] = [:]
            for r in results { dict[r.hole] = r }
            DispatchQueue.main.async {
                self.holeResultsBySessionId[sessionId] = dict
                if self.currentSession?.id == sessionId {
                    print("DEBUG spectator reloadData fired with \(dict.count) holes in dict")
                    self.tableView.reloadData()

                } else {
                    print("DEBUG spectator skipping reloadData: currentSession=\(String(describing: self.currentSession?.id)) != target=\(sessionId)")
                }
            }
        }
    }

    private func subscribeToSession(_ session: WolfSession) async {
        // Tear down any stale channels for this session before re-subscribing.
        // Scoped to this session only — unsubscribeAll would cancel other sessions' channels.
        await SupabaseService.shared.unsubscribeFromWolfSession(sessionId: session.id)

        let sessionId = session.id
        print("DEBUG wolf spectator subscribing to session: \(session.id)")
        let holeCallback: (WolfHoleResult) -> Void = { [weak self] result in
            print("DEBUG wolf hole realtime received: hole=\(result.hole) wolfSlot=\(String(describing: result.wolfSlot)) teamWon=\(String(describing: result.teamWon)) moneyDeltas=\(String(describing: result.moneyDeltas))")
            guard let self else { return }
            self.holeResultsBySessionId[sessionId, default: [:]][result.hole] = result
            if self.currentSession?.id == sessionId {
                let results = Array(self.currentHoleResults.values)
                let isBB = results.contains { $0.decision == "bestball" }
                let isMP = isBB || results.contains { $0.decision == "matchplay" }
                if let sess = self.currentSession {
                    let rtFirst = results.first(where: { $0.wolfSlot != nil })
                    let rtTeamA = [rtFirst?.wolfSlot, rtFirst?.partnerSlot].compactMap { $0 }
                    let rtOrdered: [Int] = isBB ? rtTeamA + sess.playerNames.indices.filter { !rtTeamA.contains($0) } : []
                    self.cachedHeaderCell.configureAsHeader(playerNames: sess.playerNames, isMatchPlay: isMP, isBestBall: isBB,
                                                            orderedSeats: rtOrdered)
                    self.applyFormatBanner(session: sess, results: results)
                }
                self.tableView.reloadData()
            }
        }
        SupabaseService.shared.subscribeToWolfHoles(sessionId: sessionId, onResult: holeCallback)
        try? await Task.sleep(nanoseconds: 500_000_000)
        SupabaseService.shared.subscribeToWolfHoleUpdates(sessionId: sessionId, onResult: holeCallback)
        try? await Task.sleep(nanoseconds: 500_000_000)
        SupabaseService.shared.subscribeToWolfSession(sessionId: sessionId) { [weak self] updated in
            guard let self else { return }
            if let idx = self.sessions.firstIndex(where: { $0.id == updated.id }) {
                self.sessions[idx] = updated
                self.rebuildTabBar()
                if self.currentSessionIndex == idx {
                    self.applySessionStatus(updated.status)
                    self.updateSessionInfoLabel(session: updated)
                }
            }
        }
    }

    // MARK: - Tab actions

    @objc private func tabButtonTapped(_ sender: UIButton) {
        let index = sender.tag
        guard sessions.indices.contains(index), index != currentSessionIndex else { return }
        currentSessionIndex = index
        updateTabHighlight()
        applyCurrentSession()
    }

    @objc private func tabLongPressed(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began, let btn = gr.view as? UIButton else { return }
        let index = btn.tag
        guard sessions.indices.contains(index) else { return }
        let code = sessions[index].code
        let alert = UIAlertController(
            title: "Remove \"\(code)\"?",
            message: "Stop watching this live game.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            self?.removeSession(at: index)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func removeSession(at index: Int) {
        guard sessions.indices.contains(index) else { return }
        let removed = sessions[index]
        Task { await SupabaseService.shared.unsubscribeFromWolfSession(sessionId: removed.id) }
        holeResultsBySessionId.removeValue(forKey: removed.id)
        sessions.remove(at: index)

        if sessions.isEmpty {
            saveSessionCodes()
            navigationController?.popViewController(animated: true)
            return
        }
        currentSessionIndex = min(currentSessionIndex, sessions.count - 1)
        rebuildTabBar()
        applyCurrentSession()
        saveSessionCodes()
    }

    @objc private func addSessionTapped() {
        guard sessions.count < maxSessions else { return }
        let alert = UIAlertController(
            title: "Watch a Game or Event",
            message: "Enter a 6-char session code or 7-char event code",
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
        alert.addAction(UIAlertAction(title: "Watch", style: .default) { [weak self, weak alert] _ in
            let code = (alert?.textFields?.first?.text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            guard !code.isEmpty else { return }
            self?.addSession(code: code)
        })
        present(alert, animated: true)
    }

    private func isEventCode(_ code: String) -> Bool {
        code.count == 7 && code.hasPrefix("E")
    }

    private func openLiveEvent(code: String) {
        WolfActions.showEventBoard(code: code, from: self)
    }

    private func addSession(code: String) {
        if isEventCode(code) {
            openLiveEvent(code: code)
            return
        }
        if let existing = sessions.firstIndex(where: { $0.code == code }) {
            currentSessionIndex = existing
            updateTabHighlight()
            applyCurrentSession()
            return
        }
        loadingView.isHidden = false
        loadingView.startAnimating()
        Task {
            do {
                let session = try await SupabaseService.shared.fetchWolfSessionByCode(code: code)
                let results: [WolfHoleResult]
                do {
                    results = try await SupabaseService.shared.fetchWolfHoleResults(sessionId: session.id)
                } catch {
                    print("ERROR fetchWolfHoleResults for \(session.id): \(error)")
                    results = []
                }
                var dict: [Int: WolfHoleResult] = [:]
                for r in results { dict[r.hole] = r }
                DispatchQueue.main.async {
                    self.sessions.append(session)
                    self.holeResultsBySessionId[session.id] = dict
                    self.currentSessionIndex = self.sessions.count - 1
                    self.loadingView.stopAnimating()
                    self.loadingView.isHidden = true
                    self.rebuildTabBar()
                    self.applyCurrentSession()
                    self.saveSessionCodes()
                    Task { await self.subscribeToSession(session) }
                }
            } catch {
                DispatchQueue.main.async {
                    self.loadingView.stopAnimating()
                    self.loadingView.isHidden = true
                    let alert = UIAlertController(
                        title: "Code Not Found",
                        message: "Check the code and try again.",
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    // MARK: - Status banner

    private func applySessionStatus(_ status: String) {
        if status == "archived" {
            statusBanner.text            = "This match has ended"
            statusBanner.backgroundColor = .systemGray
            statusBanner.isHidden        = false
        } else {
            statusBanner.text            = "LIVE"
            statusBanner.backgroundColor = .systemGreen
            statusBanner.isHidden        = false
        }
    }

    // MARK: - Clear all

    @objc private func clearAllTapped() {
        guard !sessions.isEmpty else { return }
        let alert = UIAlertController(
            title: "Clear All Sessions?",
            message: "Stop watching all \(sessions.count) live game(s).\n\nTip: Long-press a single tab to remove just that session.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Clear All", style: .destructive) { [weak self] _ in
            self?.clearAllSessions()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func clearAllSessions() {
        let toUnsub = sessions
        Task {
            for session in toUnsub {
                await SupabaseService.shared.unsubscribeFromWolfSession(sessionId: session.id)
            }
        }
        sessions.removeAll()
        holeResultsBySessionId.removeAll()
        UserDefaults.standard.removeObject(forKey: savedCodesKey)
        navigationController?.popViewController(animated: true)
    }

    // MARK: - Persistence

    private func saveSessionCodes() {
        UserDefaults.standard.set(sessions.map { $0.code }, forKey: savedCodesKey)
    }

    // MARK: - Error

    private func showError(_ error: Error) {
        let alert = UIAlertController(
            title: "Could Not Load Session",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }
}

// MARK: - UITableViewDataSource

extension WolfSpectatorViewController: UITableViewDataSource {

    /// Total holes to display for the current session.
    /// Rounds the max hole seen in results up to the nearest multiple of 18,
    /// so a 36-hole match shows 36 rows as soon as hole 19 data arrives.
    private var totalHolesForCurrentSession: Int {
        if currentSession?.nineHoleMatch == true { return 9 }
        guard let maxHole = currentHoleResults.keys.max() else { return STANDARD_HOLES }
        return ((maxHole + STANDARD_HOLES - 1) / STANDARD_HOLES) * STANDARD_HOLES
    }

    private var isNineHoleSession: Bool { currentSession?.nineHoleMatch == true }

    /// Maps a 1-based match position (1–9) to the physical 1-based course hole number.
    private func physicalHole(matchPosition: Int) -> Int {
        guard isNineHoleSession else { return matchPosition }
        // Prefer the DB value; fall back to the local game's starting hole if the session
        // was created before the nine_hole_starting_hole column existed in the schema.
        let startHole = currentSession?.nineHoleStartingHole
            ?? GameManager.shared.currentGame?.nineHoleStartingHole
            ?? 1
        let start   = max(1, min(STANDARD_HOLES, startHole))
        let isFront = start <= 9
        let base    = isFront ? 1 : 10
        let idx     = matchPosition - 1   // 0-based
        return base + (start - base + idx) % 9
    }

    /// For 9-hole sessions: the 9 physical holes in ascending numeric order (1–9 or 10–18).
    private var nineHolePhysicalHoles: [Int] {
        let startHole = currentSession?.nineHoleStartingHole
            ?? GameManager.shared.currentGame?.nineHoleStartingHole ?? 1
        let start = max(1, min(STANDARD_HOLES, startHole))
        return start <= 9 ? Array(1...9) : Array(10...18)
    }

    /// Reverse of physicalHole: given a physical hole (1-based) returns the match position (1-based).
    private func matchPositionForPhysical(_ ph: Int) -> Int {
        for mp in 1...9 {
            if physicalHole(matchPosition: mp) == ph { return mp }
        }
        return 1
    }

    private var summaryRowCount: Int {
        let isBB = SpectatorScoring.detect(results: Array(currentHoleResults.values)).isTeamMatch
        if isNineHoleSession       { return isBB ? 4 : 3 }
        return totalHolesForCurrentSession == 36 ? (isBB ? 8 : 7) : (isBB ? 5 : 4)
    }

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        (currentSession?.playerNames.count ?? 0) > 0 ? totalHolesForCurrentSession + summaryRowCount : 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: WolfHoleCell.reuseID, for: indexPath) as! WolfHoleCell
        guard let session = currentSession else { return cell }
        let allResults = Array(currentHoleResults.values)
        let fmt         = SpectatorScoring.detect(results: allResults)
        let isBestBall  = fmt.isBestBall
        let isTeamMatch = fmt.isTeamMatch
        let isMatchPlay = isTeamMatch || allResults.contains { $0.decision == "matchplay" }
        let totalHoles = totalHolesForCurrentSession
        let is36 = totalHoles == 36
        let pc = session.playerNames.count
        let summaryBase = totalHoles
        let summaryRow = indexPath.row - summaryBase

        // Team A seats derived from first result that has a wolfSlot (same for every hole in Match/BB).
        let firstMP = allResults.first(where: { $0.wolfSlot != nil })
        let teamASeats = [firstMP?.wolfSlot, firstMP?.partnerSlot].compactMap { $0 }

        // For Best Ball, columns are ordered Team A first, Team B second.
        let teamBSeats = session.playerNames.indices.filter { !teamASeats.contains($0) }
        let orderedSeats: [Int] = isTeamMatch ? teamASeats + Array(teamBSeats) : []
        // Player names in display order (Team A then Team B for Best Ball).
        let orderedNames: [String] = orderedSeats.isEmpty ? session.playerNames
            : orderedSeats.map { $0 < session.playerNames.count ? session.playerNames[$0] : "" }

        // Course pars + hole HCs for Best Ball net calculation.
        let matchedCourse = CourseLibrary.shared.courses
            .first(where: { $0.name.trimmingCharacters(in: .whitespaces) == session.courseName.trimmingCharacters(in: .whitespaces) })
        let coursePars: [Int] = matchedCourse?.pars ?? Array(repeating: 4, count: STANDARD_HOLES)
        let courseHCs:  [Int] = matchedCourse?.hcs  ?? Array(1...STANDARD_HOLES)

        if summaryRow >= 0 {
            let hcs = session.playerHandicaps ?? []
            if isNineHoleSession {
                switch summaryRow {
                case 0: cell.configureAsScoreTotals(results: allResults, playerCount: pc,
                                                    isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 1:
                    if isMatchPlay { cell.configureAsMatchPlayTotals(results: allResults, playerCount: pc,
                                                                      isBestBall: isTeamMatch, isNineHole: isNineHoleSession,
                                                                      coursePars: coursePars, courseHCs: courseHCs,
                                                                      teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else           { cell.configureAsTotals(results: allResults, playerCount: pc) }
                case 2:
                    if isTeamMatch { cell.configureAsBestBallNetTotals(results: allResults, playerCount: pc,
                                                                       isNineHole: isNineHoleSession,
                                                                       coursePars: coursePars, courseHCs: courseHCs,
                                                                       teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else          { cell.configureAsSkinsTotals(results: allResults, playerNames: session.playerNames) }
                case 3: cell.configureAsSkinsTotals(results: allResults, playerNames: orderedNames, isMatchPlay: isMatchPlay)
                default: break
                }
            } else if is36 {
                switch summaryRow {
                case 0: cell.configureAsScoreSubtotal(label: "F9",     holes: 1...9,  results: allResults, playerCount: pc,
                                                      isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 1: cell.configureAsScoreSubtotal(label: "1st 18", holes: 1...18, results: allResults, playerCount: pc,
                                                      isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 2: cell.configureAsScoreSubtotal(label: "2nd F9", holes: 19...27, results: allResults, playerCount: pc,
                                                      isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 3: cell.configureAsScoreSubtotal(label: "2nd 18", holes: 19...36, results: allResults, playerCount: pc,
                                                      isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 4: cell.configureAsScoreTotals(results: allResults, playerCount: pc,
                                                    isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 5:
                    if isMatchPlay { cell.configureAsMatchPlayTotals(results: allResults, playerCount: pc,
                                                                      isBestBall: isTeamMatch, isNineHole: isNineHoleSession,
                                                                      coursePars: coursePars, courseHCs: courseHCs,
                                                                      teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else           { cell.configureAsTotals(results: allResults, playerCount: pc) }
                case 6:
                    if isTeamMatch { cell.configureAsBestBallNetTotals(results: allResults, playerCount: pc,
                                                                       isNineHole: isNineHoleSession,
                                                                       coursePars: coursePars, courseHCs: courseHCs,
                                                                       teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else          { cell.configureAsSkinsTotals(results: allResults, playerNames: session.playerNames) }
                case 7: cell.configureAsSkinsTotals(results: allResults, playerNames: orderedNames, isMatchPlay: isMatchPlay)
                default: break
                }
            } else {
                switch summaryRow {
                case 0: cell.configureAsScoreSubtotal(label: "F9", holes: 1...9, results: allResults, playerCount: pc,
                                                      isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 1: cell.configureAsScoreTotals(results: allResults, playerCount: pc,
                                                    isMatchPlay: isMatchPlay, orderedSeats: orderedSeats)
                case 2:
                    if isMatchPlay { cell.configureAsMatchPlayTotals(results: allResults, playerCount: pc,
                                                                      isBestBall: isTeamMatch, isNineHole: isNineHoleSession,
                                                                      coursePars: coursePars, courseHCs: courseHCs,
                                                                      teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else           { cell.configureAsTotals(results: allResults, playerCount: pc) }
                case 3:
                    if isTeamMatch { cell.configureAsBestBallNetTotals(results: allResults, playerCount: pc,
                                                                       isNineHole: isNineHoleSession,
                                                                       coursePars: coursePars, courseHCs: courseHCs,
                                                                       teamASeats: teamASeats, playerHandicaps: hcs, orderedSeats: orderedSeats) }
                    else          { cell.configureAsSkinsTotals(results: allResults, playerNames: session.playerNames) }
                case 4: cell.configureAsSkinsTotals(results: allResults, playerNames: orderedNames, isMatchPlay: isMatchPlay)
                default: break
                }
            }
            return cell
        }

        // Hole rows
        // For 9-hole sessions rows are in physical order (1–9 or 10–18);
        // for all other sessions rows are in match/playing order.
        let displayHole: Int
        let matchPos: Int   // 1-based match position used for result lookups
        if isNineHoleSession {
            displayHole = nineHolePhysicalHoles[indexPath.row]
            matchPos    = matchPositionForPhysical(displayHole)
        } else {
            matchPos    = indexPath.row + 1
            displayHole = physicalHole(matchPosition: matchPos)
        }
        do {
            let playerCount = session.playerNames.count
            var cumulative = Array(repeating: 0.0, count: playerCount)
            for h in 1...matchPos {
                guard let r = currentHoleResults[h] else { continue }
                let deltas = r.moneyDeltas ?? r.payouts ?? []
                for (i, v) in deltas.enumerated() where i < playerCount { cumulative[i] += v }
            }
            let hasCumulative = currentHoleResults[matchPos] != nil

            // Running match score for match play (from Team A / wolfSlot perspective)
            var matchStatus: String? = nil
            var teamMatchDiff: Int? = nil
            if isMatchPlay {
                if isTeamMatch {
                    // Best Ball / Fourball: accumulate team best-NET-vs-par through this match position.
                    let isNine = isNineHoleSession
                    let (aSum, bSum) = SpectatorScoring.teamBestNetSums(
                        results: Array(currentHoleResults.values),
                        teamASeats: teamASeats,
                        playerCount: session.playerNames.count,
                        upThrough: matchPos,
                        coursePars: coursePars,
                        courseHCs: courseHCs,
                        playerHandicaps: session.playerHandicaps ?? [],
                        courseHoleIndex: isNine
                            ? { h in self.physicalHole(matchPosition: h) - 1 }
                            : { h in (h - 1) % STANDARD_HOLES }
                    )
                    let teamBSeats = session.playerNames.indices.filter { !teamASeats.contains($0) }
                    func shortName(_ seat: Int) -> String {
                        guard seat < session.playerNames.count else { return "P\(seat+1)" }
                        let n = session.playerNames[seat].trimmingCharacters(in: .whitespaces)
                        return n.components(separatedBy: " ").first ?? n
                    }
                    func teamLabel(_ seats: [Int]) -> String { seats.map(shortName).joined(separator: "/") }
                    let diff = aSum - bSum  // negative = A leads, positive = B leads
                    if diff < 0      { matchStatus = "\(teamLabel(teamASeats)) \(abs(diff))↑" }
                    else if diff > 0 { matchStatus = "\(teamLabel(Array(teamBSeats))) \(diff)↑" }
                    else             { matchStatus = "AS" }
                    teamMatchDiff = diff
                } else {
                    // Match Play hole-win accumulation.
                    // New rows carry mp_seats ("m1a,m1b[,m2a,m2b]") so we can compute from
                    // net scores — works at $0 stake and from hole 1 even when M1 halves.
                    // Old rows without mp_seats fall back to money-delta inference.

                    func statusString(aWins: Int, bWins: Int, aLabel: String, bLabel: String) -> String {
                        let diff = aWins - bWins
                        if diff == 0 { return "AS" }
                        if diff > 0  { return "\(aLabel) \(diff)↑" }
                        return "\(bLabel) \(abs(diff))↑"
                    }

                    let parsedSeats = Array(currentHoleResults.values)
                        .first(where: { $0.mpSeats != nil })?
                        .mpSeats?.split(separator: ",").compactMap({ Int($0) }) ?? []

                    if parsedSeats.count >= 2 {
                        // Net-score path: explicit seat assignments
                        let m1ASeat = parsedSeats[0]
                        let m1BSeat = parsedSeats[1]
                        let m2ASeat: Int? = parsedSeats.count >= 4 ? parsedSeats[2] : nil
                        let m2BSeat: Int? = parsedSeats.count >= 4 ? parsedSeats[3] : nil
                        let hcs = session.playerHandicaps ?? []
                        let m1Baseline = [m1ASeat, m1BSeat]
                            .compactMap { $0 < hcs.count ? hcs[$0] : nil }.min() ?? 0
                        let m2Baseline: Int = {
                            guard let s2a = m2ASeat, let s2b = m2BSeat else { return 0 }
                            return [s2a, s2b].compactMap { $0 < hcs.count ? hcs[$0] : nil }.min() ?? 0
                        }()

                        func mpPops(seat: Int, baseline: Int, si: Int) -> Int {
                            guard seat < hcs.count else { return 0 }
                            var delta = max(0, hcs[seat] - baseline)
                            if isNineHoleSession { delta = Int((Double(delta) / 2.0).rounded()) }
                            let n = isNineHoleSession ? 9 : STANDARD_HOLES
                            if delta <= n { return si <= delta ? 1 : 0 }
                            return 1 + (si <= delta - n ? 1 : 0)
                        }

                        var m1AWins = 0, m1BWins = 0, m2AWins = 0, m2BWins = 0
                        for h in 1...matchPos {
                            guard let r = currentHoleResults[h], let scores = r.scores else { continue }
                            let courseH = isNineHoleSession
                                ? physicalHole(matchPosition: h) - 1
                                : (h - 1) % STANDARD_HOLES
                            let si = courseH < courseHCs.count ? max(1, courseHCs[courseH]) : STANDARD_HOLES
                            if m1ASeat < scores.count, scores[m1ASeat] > 0,
                               m1BSeat < scores.count, scores[m1BSeat] > 0 {
                                let aNet = scores[m1ASeat] - mpPops(seat: m1ASeat, baseline: m1Baseline, si: si)
                                let bNet = scores[m1BSeat] - mpPops(seat: m1BSeat, baseline: m1Baseline, si: si)
                                if aNet < bNet { m1AWins += 1 } else if aNet > bNet { m1BWins += 1 }
                            }
                            if let s2a = m2ASeat, let s2b = m2BSeat,
                               s2a < scores.count, scores[s2a] > 0,
                               s2b < scores.count, scores[s2b] > 0 {
                                let aNet = scores[s2a] - mpPops(seat: s2a, baseline: m2Baseline, si: si)
                                let bNet = scores[s2b] - mpPops(seat: s2b, baseline: m2Baseline, si: si)
                                if aNet < bNet { m2AWins += 1 } else if aNet > bNet { m2BWins += 1 }
                            }
                        }

                        func firstName(_ seat: Int) -> String {
                            guard seat < session.playerNames.count else { return "P\(seat+1)" }
                            let n = session.playerNames[seat].trimmingCharacters(in: .whitespaces)
                            return n.components(separatedBy: " ").first ?? n
                        }
                        let m1Status = statusString(aWins: m1AWins, bWins: m1BWins,
                                                    aLabel: firstName(m1ASeat), bLabel: firstName(m1BSeat))
                        if let s2a = m2ASeat, let s2b = m2BSeat {
                            let m2Status = statusString(aWins: m2AWins, bWins: m2BWins,
                                                        aLabel: firstName(s2a), bLabel: firstName(s2b))
                            matchStatus = "\(m1Status)\n\(m2Status)"
                        } else {
                            matchStatus = m1Status
                        }
                    } else {
                        // Delta-inference fallback for rows written before mp_seats was added.
                        var m1AWins = 0, m1BWins = 0
                        var m2AWins = 0, m2BWins = 0
                        var m2AnchorSeat: Int? = nil

                        for h in 1...matchPos {
                            guard let r = currentHoleResults[h] else { continue }
                            let deltas = r.moneyDeltas ?? r.payouts ?? []
                            if let ws = r.wolfSlot, ws < deltas.count {
                                let m1ADelta = deltas[ws]
                                if m1ADelta > 0.001 { m1AWins += 1 } else if m1ADelta < -0.001 { m1BWins += 1 }

                                if r.partnerSlot == nil {
                                    if abs(m1ADelta) > 0.001 {
                                        let m1TeamBSeat = (0..<min(playerCount, deltas.count)).first {
                                            $0 != ws && abs(deltas[$0] + m1ADelta) < 0.001
                                        }
                                        let m1AllSeats = Set([ws, m1TeamBSeat].compactMap { $0 })
                                        let m2Seats = (0..<min(playerCount, deltas.count)).filter {
                                            !m1AllSeats.contains($0) && abs(deltas[$0]) > 0.001
                                        }
                                        if m2AnchorSeat == nil, !m2Seats.isEmpty {
                                            m2AnchorSeat = m2Seats.min()
                                        }
                                    }
                                    if let anchor = m2AnchorSeat, anchor < deltas.count {
                                        let d = deltas[anchor]
                                        if d > 0.001 { m2AWins += 1 } else if d < -0.001 { m2BWins += 1 }
                                    }
                                }
                            } else if let tw = r.teamWon {
                                if tw { m1AWins += 1 } else { m1BWins += 1 }
                            }
                        }

                        let m1Status = statusString(aWins: m1AWins, bWins: m1BWins, aLabel: "A", bLabel: "B")
                        if m2AnchorSeat != nil {
                            let m2Status = statusString(aWins: m2AWins, bWins: m2BWins, aLabel: "C", bLabel: "D")
                            matchStatus = "\(m1Status)\n\(m2Status)"
                        } else {
                            matchStatus = m1Status
                        }
                    }
                }
            }

            cell.configure(hole: displayHole, result: currentHoleResults[matchPos],
                           playerNames: session.playerNames,
                           cumulativeTotals: hasCumulative ? cumulative : [],
                           matchStatus: hasCumulative ? matchStatus : nil,
                           teamASeats: isTeamMatch ? teamASeats : [],
                           teamMatchDiff: hasCumulative ? teamMatchDiff : nil,
                           isMatchPlayRow: isMatchPlay,
                           orderedSeats: orderedSeats)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { nil }
}

// MARK: - WolfHoleCell

private final class WolfHoleCell: UITableViewCell {
    static let reuseID = "WolfHoleCell"

    private let holeLabel     = UILabel()
    private let decisionLabel = UILabel()
    private var scoreCols: [UILabel] = []
    private let scoreRow   = UIStackView()

    // Width constraints for the decision column and its alignment spacers in sub-rows;
    // all updated together so the sub-rows stay aligned when the column widens.
    private var decisionColumnConstraints: [NSLayoutConstraint] = []
    private var scoreColWidthConstraints: [NSLayoutConstraint] = []
    private var isMatchPlayLayout = false
    private var matchPlayColumnCount = 0

    private let moneyLabel = UILabel()
    private var moneyCols: [UILabel] = []
    private let moneyRow   = UIStackView()

    private let gameLabel  = UILabel()
    private var gameCols: [UILabel] = []
    private let gameRow    = UIStackView()

    private let skinsLabel = UILabel()
    private var skinsCols: [UILabel] = []
    private let skinsRow   = UIStackView()

    private let scoreEndSpacer = UIView()
    private let moneyEndSpacer = UIView()
    private let gameEndSpacer  = UIView()
    private let skinsEndSpacer = UIView()
    private var columnCount    = 0

    private let outerStack = UIStackView()

    private var holePressLevel: Int = 0 {
        didSet { if oldValue != holePressLevel { setNeedsLayout() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Rebuild press border layers on the hole label
        holeLabel.layer.sublayers?.filter { $0.name == "pb" }.forEach { $0.removeFromSuperlayer() }
        holeLabel.layer.borderWidth = 0
        holeLabel.clipsToBounds = false
        if holePressLevel > 0 {
            let b = holeLabel.bounds
            for i in 0..<min(holePressLevel, 3) {
                let inset = CGFloat(i) * 3.0
                let bl = CALayer()
                bl.name = "pb"
                bl.frame = b.insetBy(dx: inset, dy: inset)
                bl.borderWidth = 1.5
                bl.borderColor = UIColor.systemOrange.cgColor
                bl.cornerRadius = max(2, 4 - inset * 0.5)
                holeLabel.layer.addSublayer(bl)
            }
        }
        guard contentView.bounds.width > 0 else { return }
        if isMatchPlayLayout, matchPlayColumnCount > 0 {
            let inset  = contentView.layoutMargins.left + contentView.layoutMargins.right
            let avail  = contentView.bounds.width - inset
            // Items: holeLabel(32) + (N+1) spacings(6) + decisionLabel + N×scoreCol
            let fixedW = CGFloat(32) + CGFloat(6) * CGFloat(matchPlayColumnCount + 1)
            let remain = avail - fixedW
            let decW   = (remain * 0.33).rounded()
            let colW   = ((remain - decW) / CGFloat(matchPlayColumnCount)).rounded()
            let newDec = max(80, min(decW, 220))
            let newCol = max(36, colW)
            for c in decisionColumnConstraints where c.constant != newDec { c.constant = newDec }
            for c in scoreColWidthConstraints   where c.constant != newCol { c.constant = newCol }
        } else {
            let wolfColW: CGFloat = columnCount >= 7 ? 28 : columnCount == 6 ? 34 : 40
            for c in decisionColumnConstraints where c.constant != 46      { c.constant = 46 }
            for c in scoreColWidthConstraints   where c.constant != wolfColW { c.constant = wolfColW }
        }
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        outerStack.axis    = .vertical
        outerStack.spacing = 2
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(outerStack)
        NSLayoutConstraint.activate([
            outerStack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            outerStack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            outerStack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            outerStack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
        ])

        // Score row
        scoreRow.axis    = .horizontal
        scoreRow.spacing = 6
        outerStack.addArrangedSubview(scoreRow)

        configLabel(holeLabel, size: 15, weight: .regular, width: 32)
        scoreRow.addArrangedSubview(holeLabel)

        decisionColumnConstraints.append(configLabel(decisionLabel, size: 11, weight: .semibold, width: 46))
        decisionLabel.numberOfLines = 2
        decisionLabel.lineBreakMode = .byTruncatingTail
        scoreRow.addArrangedSubview(decisionLabel)

        for _ in 0..<MAX_PLAYERS {
            let l = UILabel()
            configLabel(l, size: 16, weight: .semibold, width: 40)
            scoreCols.append(l)
            scoreRow.addArrangedSubview(l)
        }

        scoreEndSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scoreRow.addArrangedSubview(scoreEndSpacer)

        // Money sub-row (hidden until a hole has non-zero money_deltas)
        moneyRow.axis     = .horizontal
        moneyRow.spacing  = 6
        moneyRow.isHidden = true
        outerStack.addArrangedSubview(moneyRow)

        configLabel(moneyLabel, size: 13, weight: .regular, width: 32)
        moneyLabel.text      = "$"
        moneyLabel.textColor = .secondaryLabel
        moneyRow.addArrangedSubview(moneyLabel)

        // Spacer to align money cols under score cols (width kept in sync via decisionColumnConstraints)
        let moneyDecisionSpacer = UIView()
        let moneySpacerC = moneyDecisionSpacer.widthAnchor.constraint(equalToConstant: 46)
        moneySpacerC.isActive = true
        decisionColumnConstraints.append(moneySpacerC)
        moneyRow.addArrangedSubview(moneyDecisionSpacer)

        for _ in 0..<MAX_PLAYERS {
            let l = UILabel()
            configLabel(l, size: 13, weight: .semibold, width: 40)
            moneyCols.append(l)
            moneyRow.addArrangedSubview(l)
        }

        moneyEndSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        moneyRow.addArrangedSubview(moneyEndSpacer)

        // Game dollars sub-row (running cumulative total through this hole)
        gameRow.axis     = .horizontal
        gameRow.spacing  = 6
        gameRow.isHidden = true
        outerStack.addArrangedSubview(gameRow)

        configLabel(gameLabel, size: 13, weight: .regular, width: 32)
        gameLabel.text      = "G$"
        gameLabel.textColor = .secondaryLabel
        gameRow.addArrangedSubview(gameLabel)

        let gameDecisionSpacer = UIView()
        let gameSpacerC = gameDecisionSpacer.widthAnchor.constraint(equalToConstant: 46)
        gameSpacerC.isActive = true
        decisionColumnConstraints.append(gameSpacerC)
        gameRow.addArrangedSubview(gameDecisionSpacer)

        for _ in 0..<MAX_PLAYERS {
            let l = UILabel()
            configLabel(l, size: 13, weight: .semibold, width: 40)
            gameCols.append(l)
            gameRow.addArrangedSubview(l)
        }

        gameEndSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        gameRow.addArrangedSubview(gameEndSpacer)

        // Skins sub-row: "{N}S" for winner, "C" for tied carryover players
        skinsRow.axis     = .horizontal
        skinsRow.spacing  = 6
        skinsRow.isHidden = true
        outerStack.addArrangedSubview(skinsRow)

        configLabel(skinsLabel, size: 13, weight: .regular, width: 32)
        skinsLabel.text      = "Skins"
        skinsLabel.textColor = .secondaryLabel
        skinsRow.addArrangedSubview(skinsLabel)

        let skinsDecisionSpacer = UIView()
        let skinsSpacerC = skinsDecisionSpacer.widthAnchor.constraint(equalToConstant: 46)
        skinsSpacerC.isActive = true
        decisionColumnConstraints.append(skinsSpacerC)
        skinsRow.addArrangedSubview(skinsDecisionSpacer)

        for _ in 0..<MAX_PLAYERS {
            let l = UILabel()
            configLabel(l, size: 13, weight: .semibold, width: 40)
            skinsCols.append(l)
            skinsRow.addArrangedSubview(l)
        }

        skinsEndSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        skinsRow.addArrangedSubview(skinsEndSpacer)

        columnCount = MAX_PLAYERS
    }

    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    private func configLabel(_ l: UILabel, size: CGFloat, weight: UIFont.Weight, width: CGFloat) -> NSLayoutConstraint {
        l.font      = .systemFont(ofSize: size, weight: weight)
        l.textAlignment = .center
        l.adjustsFontSizeToFitWidth = true
        l.minimumScaleFactor = 0.7
        l.lineBreakMode = .byClipping
        l.numberOfLines = 1
        let c = l.widthAnchor.constraint(equalToConstant: width)
        c.isActive = true
        return c
    }

    private func setupColumns(playerCount: Int, isMatchPlay: Bool = false) {
        let wideLayout = isMatchPlay && playerCount <= 4
        isMatchPlayLayout    = wideLayout
        matchPlayColumnCount = wideLayout ? playerCount : 0
        scoreEndSpacer.isHidden = wideLayout
        guard playerCount > 0, playerCount != columnCount else { return }
        columnCount = playerCount
        let colWidth: CGFloat = playerCount >= 7 ? 28 : playerCount == 6 ? 34 : 40
        let scoreFS:  CGFloat = playerCount > MAX_PLAYERS ? 14 : 16
        let subFS:    CGFloat = playerCount > MAX_PLAYERS ? 11 : 13
        scoreColWidthConstraints = rebuildCols(&scoreCols, in: scoreRow, endSpacer: scoreEndSpacer, size: scoreFS, colWidth: colWidth)
        rebuildCols(&moneyCols, in: moneyRow, endSpacer: moneyEndSpacer, size: subFS,   colWidth: colWidth)
        rebuildCols(&gameCols,  in: gameRow,  endSpacer: gameEndSpacer,  size: subFS,   colWidth: colWidth)
        rebuildCols(&skinsCols, in: skinsRow, endSpacer: skinsEndSpacer, size: subFS,   colWidth: colWidth)
    }

    @discardableResult
    private func rebuildCols(_ cols: inout [UILabel], in row: UIStackView, endSpacer: UIView, size: CGFloat, colWidth: CGFloat) -> [NSLayoutConstraint] {
        for l in cols { row.removeArrangedSubview(l); l.removeFromSuperview() }
        row.removeArrangedSubview(endSpacer); endSpacer.removeFromSuperview()
        cols.removeAll()
        var constraints: [NSLayoutConstraint] = []
        for _ in 0..<columnCount {
            let l = UILabel()
            constraints.append(configLabel(l, size: size, weight: .semibold, width: colWidth))
            cols.append(l); row.addArrangedSubview(l)
        }
        row.addArrangedSubview(endSpacer)
        return constraints
    }

    func configureAsHeader(playerNames: [String], isMatchPlay: Bool = false, isBestBall: Bool = false,
                           orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerNames.count, isMatchPlay: isMatchPlay)
        holePressLevel = 0
        holeLabel.text        = "Hole"
        holeLabel.textColor   = .secondaryLabel
        decisionLabel.text    = isBestBall ? "BB" : isMatchPlay ? "MP" : ""
        decisionLabel.textColor = .secondaryLabel
        decisionLabel.font    = .systemFont(ofSize: 10, weight: .semibold)

        let orderedNames = orderedSeats.isEmpty ? playerNames : orderedSeats.map { $0 < playerNames.count ? playerNames[$0] : "" }
        let labels = Self.deduplicatedDisplayNames(orderedNames)
        for (i, col) in scoreCols.enumerated() {
            col.text                    = i < labels.count ? labels[i] : ""
            col.textColor               = .label
            col.font                    = .systemFont(ofSize: 11, weight: .bold)
            col.adjustsFontSizeToFitWidth = true
            col.minimumScaleFactor      = 0.7
            col.lineBreakMode           = .byClipping
        }
        moneyRow.isHidden  = true
        gameRow.isHidden   = true
        skinsRow.isHidden  = true
    }

    /// Returns the shortest display label per player that keeps every entry unique.
    /// Pass 1: first name up to 8 chars ("Michael")
    /// Pass 2: if duplicates, append last-name initial ("Tom B")
    /// Pass 3: if still duplicates, append first 3 of last name ("Tom But")
    static func deduplicatedDisplayNames(_ names: [String]) -> [String] {
        func parts(_ raw: String) -> (first: String, last: String) {
            let tokens = raw.trimmingCharacters(in: .whitespaces).components(separatedBy: " ")
            let first = tokens.first ?? ""
            let last  = tokens.count > 1 ? tokens.last! : ""
            return (first, last)
        }

        // Pass 1 — first name, max 8
        var result = names.map { String(parts($0).first.prefix(8)) }
        guard result.count != Set(result).count else { return result }

        // Pass 2 — first name + last initial ("Tom B")
        result = names.map { raw in
            let (first, last) = parts(raw)
            let f = String(first.prefix(8))
            guard let li = last.first else { return f }
            return "\(f) \(li)"
        }
        guard result.count != Set(result).count else { return result }

        // Pass 3 — first name + first 3 of last ("Tom But")
        result = names.map { raw in
            let (first, last) = parts(raw)
            let f = String(first.prefix(8))
            let l = String(last.prefix(3))
            return l.isEmpty ? f : "\(f) \(l)"
        }
        return result
    }

    func configureAsScoreTotals(results: [WolfHoleResult], playerCount: Int,
                                isMatchPlay: Bool = false, orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerCount, isMatchPlay: isMatchPlay)
        holePressLevel = 0
        holeLabel.text        = "Score"
        holeLabel.textColor   = .secondaryLabel
        holeLabel.font        = .systemFont(ofSize: 13, weight: .semibold)
        decisionLabel.text    = ""

        var totals = Array(repeating: 0, count: playerCount)
        for result in results {
            guard let scores = result.scores else { continue }
            for j in 0..<playerCount {
                let seat = orderedSeats.isEmpty ? j : orderedSeats[j]
                guard seat < scores.count, scores[seat] > 0 else { continue }
                totals[j] += scores[seat]
            }
        }

        for (i, col) in scoreCols.enumerated() {
            guard i < playerCount else { col.text = ""; continue }
            col.font      = .systemFont(ofSize: 16, weight: .bold)
            col.text      = totals[i] > 0 ? "\(totals[i])" : "—"
            col.textColor = .label
        }
        moneyRow.isHidden = true
        gameRow.isHidden  = true
        skinsRow.isHidden = true
    }

    func configureAsScoreSubtotal(label: String, holes: ClosedRange<Int>, results: [WolfHoleResult],
                                  playerCount: Int, isMatchPlay: Bool = false, orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerCount, isMatchPlay: isMatchPlay)
        holePressLevel = 0
        holeLabel.text      = label
        holeLabel.textColor = .secondaryLabel
        holeLabel.font      = .systemFont(ofSize: 13, weight: .semibold)
        decisionLabel.text  = ""

        var totals = Array(repeating: 0, count: playerCount)
        for result in results where holes.contains(result.hole) {
            guard let scores = result.scores else { continue }
            for j in 0..<playerCount {
                let seat = orderedSeats.isEmpty ? j : orderedSeats[j]
                guard seat < scores.count, scores[seat] > 0 else { continue }
                totals[j] += scores[seat]
            }
        }

        for (i, col) in scoreCols.enumerated() {
            guard i < playerCount else { col.text = ""; continue }
            col.font      = .systemFont(ofSize: 14, weight: .semibold)
            col.text      = totals[i] > 0 ? "\(totals[i])" : "—"
            col.textColor = .secondaryLabel
        }
        moneyRow.isHidden = true
        gameRow.isHidden  = true
        skinsRow.isHidden = true
    }

    func configureAsTotals(results: [WolfHoleResult], playerCount: Int) {
        setupColumns(playerCount: playerCount)
        holePressLevel = 0
        holeLabel.text        = "Total"
        holeLabel.textColor   = .secondaryLabel
        holeLabel.font        = .systemFont(ofSize: 13, weight: .semibold)
        decisionLabel.text    = ""

        var totals = Array(repeating: 0.0, count: playerCount)
        for result in results {
            let deltas = result.moneyDeltas ?? result.payouts ?? []
            for (i, v) in deltas.enumerated() where i < playerCount {
                totals[i] += v
            }
        }

        for (i, col) in scoreCols.enumerated() {
            guard i < playerCount else { col.text = ""; continue }
            let v = totals[i]
            let absV = Swift.abs(v)
            let formatted = absV.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(absV))
                : String(format: "%.2f", absV)
            col.font = .systemFont(ofSize: 13, weight: .bold)
            if v > 0      { col.text = "+\(formatted)"; col.textColor = .systemGreen }
            else if v < 0 { col.text = "−\(formatted)"; col.textColor = .systemRed }
            else          { col.text = "0";              col.textColor = .secondaryLabel }
        }
        moneyRow.isHidden = true
        gameRow.isHidden  = true
        skinsRow.isHidden = true
    }

    func configureAsSkinsTotals(results: [WolfHoleResult], playerNames: [String], isMatchPlay: Bool = false) {
        setupColumns(playerCount: playerNames.count, isMatchPlay: isMatchPlay)
        holePressLevel = 0
        holeLabel.text      = "Skins"
        holeLabel.textColor = .systemYellow
        holeLabel.font      = .systemFont(ofSize: 13, weight: .semibold)
        moneyRow.isHidden   = true
        gameRow.isHidden    = true
        skinsRow.isHidden   = true

        // Replay the pot to show current carryover count (sorted so multi-round games work)
        var currentPot = 1
        for r in results.sorted(by: { $0.hole < $1.hole }) {
            if r.skinWinner != nil {
                currentPot = 1
            } else if r.skinTiedSeats != nil {
                currentPot += 1
            }
        }
        decisionLabel.text      = currentPot > 1 ? "\(currentPot)C" : ""
        decisionLabel.textColor = .systemYellow
        decisionLabel.font      = .systemFont(ofSize: 11, weight: .bold)

        // Tally skins won per player — use trimmed case-insensitive matching for robustness
        var skinsPerPlayer = Array(repeating: 0, count: playerNames.count)
        for r in results {
            guard let raw = r.skinWinner else { continue }
            let winner = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let idx = playerNames.firstIndex(where: {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == winner
            }) {
                skinsPerPlayer[idx] += r.skinCount ?? 1
            }
        }

        let playerCount = playerNames.count
        for (i, col) in scoreCols.enumerated() {
            guard i < playerCount else { col.text = ""; continue }
            let total = skinsPerPlayer[i]
            col.font = .systemFont(ofSize: 13, weight: total > 0 ? .bold : .regular)
            if total > 0 {
                col.text      = "\(total)"
                col.textColor = .systemYellow
            } else {
                col.text      = "—"
                col.textColor = .secondaryLabel
            }
        }
    }

    func configureAsMatchPlayTotals(results: [WolfHoleResult], playerCount: Int,
                                     isBestBall: Bool = false,
                                     isNineHole: Bool = false,
                                     coursePars: [Int] = [],
                                     courseHCs: [Int] = [],
                                     teamASeats: [Int] = [],
                                     playerHandicaps: [Int] = [],
                                     orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerCount, isMatchPlay: true)
        holePressLevel = 0
        holeLabel.text      = isBestBall ? "BB" : "Match"
        holeLabel.textColor = .secondaryLabel
        holeLabel.font      = .systemFont(ofSize: 13, weight: .semibold)
        moneyRow.isHidden   = true
        gameRow.isHidden    = true
        skinsRow.isHidden   = true
        decisionLabel.text  = ""

        if isBestBall {
            // Best Ball footer: show team best-NET-vs-par total once per team.
            // With orderedSeats, Team A occupies columns 0..<teamASeats.count.
            let teamACount = teamASeats.count
            let teamBSeats = (0..<playerCount).filter { !teamASeats.contains($0) }
            let baseHC = playerHandicaps.isEmpty ? 0 : (playerHandicaps.min() ?? 0)
            func bbPops(seat: Int, si: Int) -> Int {
                guard !playerHandicaps.isEmpty, seat < playerHandicaps.count else { return 0 }
                var delta = max(0, playerHandicaps[seat] - baseHC)
                if isNineHole { delta = Int((Double(delta) / 2.0).rounded()) }
                let n = isNineHole ? 9 : STANDARD_HOLES
                if delta <= n { return si <= delta ? 1 : 0 }
                return 1 + (si <= delta - n ? 1 : 0)
            }
            var aSum = 0, bSum = 0
            for r in results {
                guard let scores = r.scores else { continue }
                let courseH = (r.hole - 1) % STANDARD_HOLES
                let par = courseH < coursePars.count ? coursePars[courseH] : 4
                let si  = courseH < courseHCs.count ? max(1, courseHCs[courseH]) : STANDARD_HOLES
                let aBest = teamASeats.compactMap { seat -> Int? in
                    guard seat < scores.count, scores[seat] > 0 else { return nil }
                    return scores[seat] - bbPops(seat: seat, si: si)
                }.min()
                let bBest = teamBSeats.compactMap { seat -> Int? in
                    guard seat < scores.count, scores[seat] > 0 else { return nil }
                    return scores[seat] - bbPops(seat: seat, si: si)
                }.min()
                if let a = aBest { aSum += a - par }
                if let b = bBest { bSum += b - par }
            }
            func toParStr(_ v: Int) -> String { v == 0 ? "E" : v > 0 ? "+\(v)" : "\(v)" }
            for (j, col) in scoreCols.enumerated() {
                guard j < playerCount else { col.text = ""; continue }
                col.font = .systemFont(ofSize: 13, weight: .bold)
                let isTeamA = j < teamACount
                // Show total only in first column of each team; blank the rest.
                if j == 0 || j == teamACount {
                    let total = isTeamA ? aSum : bSum
                    col.text      = toParStr(total)
                    col.textColor = total < 0 ? .systemGreen : total > 0 ? .systemRed : .secondaryLabel
                } else {
                    col.text      = ""
                    col.textColor = .secondaryLabel
                }
            }
            return
        }

        // Match Play: tally each player's hole wins/losses from moneyDeltas.
        // wins/losses are indexed by seat; map to display column via orderedSeats.
        var wins  = Array(repeating: 0, count: playerCount)
        var losses = Array(repeating: 0, count: playerCount)
        for r in results {
            guard let deltas = r.moneyDeltas ?? r.payouts else {
                if let tw = r.teamWon, let ws = r.wolfSlot, ws < playerCount {
                    if tw { wins[ws] += 1 } else { losses[ws] += 1 }
                }
                continue
            }
            for (i, d) in deltas.enumerated() where i < playerCount {
                if d > 0.001 { wins[i] += 1 } else if d < -0.001 { losses[i] += 1 }
            }
        }
        for (j, col) in scoreCols.enumerated() {
            guard j < playerCount else { col.text = ""; continue }
            let seat = orderedSeats.isEmpty ? j : orderedSeats[j]
            let diff = wins[seat] - losses[seat]
            col.font = .systemFont(ofSize: 13, weight: .bold)
            if diff == 0 {
                col.text      = "AS"
                col.textColor = .secondaryLabel
            } else if diff > 0 {
                col.text      = "↑\(diff)"
                col.textColor = .systemGreen
            } else {
                col.text      = "↓\(abs(diff))"
                col.textColor = .systemRed
            }
        }
    }

    func configureAsBestBallNetTotals(results: [WolfHoleResult], playerCount: Int,
                                      isNineHole: Bool = false,
                                      coursePars: [Int] = [],
                                      courseHCs: [Int] = [],
                                      teamASeats: [Int] = [],
                                      playerHandicaps: [Int] = [],
                                      orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerCount, isMatchPlay: true)
        holePressLevel = 0
        holeLabel.text      = "BB Net"
        holeLabel.textColor = .secondaryLabel
        holeLabel.font      = .systemFont(ofSize: 12, weight: .regular)
        moneyRow.isHidden   = true
        gameRow.isHidden    = true
        skinsRow.isHidden   = true
        decisionLabel.text  = ""

        let teamACount = teamASeats.count
        let teamBSeats = (0..<playerCount).filter { !teamASeats.contains($0) }
        let baseHC = playerHandicaps.isEmpty ? 0 : (playerHandicaps.min() ?? 0)
        func bbPops(seat: Int, si: Int) -> Int {
            guard !playerHandicaps.isEmpty, seat < playerHandicaps.count else { return 0 }
            var delta = max(0, playerHandicaps[seat] - baseHC)
            if isNineHole { delta = Int((Double(delta) / 2.0).rounded()) }
            let n = isNineHole ? 9 : STANDARD_HOLES
            if delta <= n { return si <= delta ? 1 : 0 }
            return 1 + (si <= delta - n ? 1 : 0)
        }
        var aTotal = 0, bTotal = 0, aHoles = 0, bHoles = 0
        for r in results {
            guard let scores = r.scores else { continue }
            let courseH = (r.hole - 1) % STANDARD_HOLES
            let si = courseH < courseHCs.count ? max(1, courseHCs[courseH]) : STANDARD_HOLES
            let aBest = teamASeats.compactMap { seat -> Int? in
                guard seat < scores.count, scores[seat] > 0 else { return nil }
                return scores[seat] - bbPops(seat: seat, si: si)
            }.min()
            let bBest = teamBSeats.compactMap { seat -> Int? in
                guard seat < scores.count, scores[seat] > 0 else { return nil }
                return scores[seat] - bbPops(seat: seat, si: si)
            }.min()
            if let a = aBest { aTotal += a; aHoles += 1 }
            if let b = bBest { bTotal += b; bHoles += 1 }
        }
        // Show net total once in first column of each team; blank the rest.
        for (j, col) in scoreCols.enumerated() {
            guard j < playerCount else { col.text = ""; continue }
            col.font      = .systemFont(ofSize: 12, weight: .bold)
            col.textColor = .secondaryLabel
            let isTeamA = j < teamACount
            if j == 0 || j == teamACount {
                let total = isTeamA ? aTotal : bTotal
                let holes = isTeamA ? aHoles : bHoles
                col.text = holes > 0 ? "\(total)" : ""
            } else {
                col.text = ""
            }
        }
    }

    func configure(hole: Int, result: WolfHoleResult?, playerNames: [String], cumulativeTotals: [Double] = [],
                   matchStatus: String? = nil, teamASeats: [Int] = [], teamMatchDiff: Int? = nil,
                   isMatchPlayRow: Bool = false, orderedSeats: [Int] = []) {
        setupColumns(playerCount: playerNames.count)
        holePressLevel       = result?.wolfPlayer ?? 0
        holeLabel.text       = "\(hole)"
        holeLabel.textColor  = holePressLevel > 0 ? .systemOrange : .label

        // Match play: show running score in decision column.
        // Team formats: small colored chip ("1↑"/"AS") — no names, background matches leading team.
        // Singles: names on two lines with word-wrap and auto-shrink so score is never hidden.
        if let ms = matchStatus, let td = teamMatchDiff {
            // Team format chip
            decisionLabel.numberOfLines  = 1
            decisionLabel.lineBreakMode  = .byClipping
            decisionLabel.adjustsFontSizeToFitWidth = true
            decisionLabel.minimumScaleFactor        = 0.6
            decisionLabel.font           = .systemFont(ofSize: 13, weight: .bold)
            decisionLabel.textAlignment  = .center
            decisionLabel.text           = ms
            decisionLabel.layer.cornerRadius  = 4
            decisionLabel.layer.masksToBounds = true
            if td == 0 {
                decisionLabel.backgroundColor = .clear
                decisionLabel.textColor       = .secondaryLabel
            } else if td < 0 {
                decisionLabel.backgroundColor = UIColor.systemYellow.withAlphaComponent(0.30)
                decisionLabel.textColor       = .label
            } else {
                decisionLabel.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.25)
                decisionLabel.textColor       = .label
            }
        } else if let ms = matchStatus {
            // Singles — names + score, word-wrap, auto-shrink so score never clips
            let isDual = ms.contains("\n")
            decisionLabel.numberOfLines  = isDual ? 0 : 2
            decisionLabel.lineBreakMode  = .byWordWrapping
            decisionLabel.adjustsFontSizeToFitWidth = !isDual
            decisionLabel.minimumScaleFactor        = 0.65
            decisionLabel.font           = .systemFont(ofSize: isDual ? 9 : 10, weight: .bold)
            decisionLabel.textAlignment  = .center
            decisionLabel.text           = ms
            decisionLabel.textColor      = ms == "AS" ? .secondaryLabel : .systemGreen
            decisionLabel.backgroundColor         = .clear
            decisionLabel.layer.cornerRadius      = 0
            decisionLabel.layer.masksToBounds     = false
        } else {
            decisionLabel.lineBreakMode  = .byTruncatingTail
            decisionLabel.adjustsFontSizeToFitWidth = false
            decisionLabel.backgroundColor         = .clear
            decisionLabel.layer.cornerRadius      = 0
            decisionLabel.layer.masksToBounds     = false
        let dec = result?.decision ?? ""
        let isRev = dec.hasSuffix("+reverse") || dec == "reverse"
        let baseStr: String
        let baseColor: UIColor
        switch isRev ? String(dec.prefix(while: { $0 != "+" })) : dec {
        case "alone":
            baseStr = "A"; baseColor = .systemOrange
        case "reroll":
            baseStr = "RR"; baseColor = .systemYellow
        case "roll":
            baseStr = "R"; baseColor = .label
        default:
            baseStr = ""; baseColor = .label
        }
        decisionLabel.text      = isRev ? (baseStr.isEmpty ? "↺" : "\(baseStr)↺") : baseStr
        decisionLabel.textColor = isRev && baseStr.isEmpty ? .systemCyan : baseColor
        decisionLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        }

        // Match play / Best Ball: scores only + match status; no $ / G$ / SK rows
        if matchStatus != nil {
            let deltas = result?.moneyDeltas ?? result?.payouts ?? []
            let isBB = !teamASeats.isEmpty
            for (i, col) in scoreCols.enumerated() {
                let seat = orderedSeats.isEmpty ? i : orderedSeats[i]
                col.font = .systemFont(ofSize: 16, weight: .semibold)
                col.layer.cornerRadius  = isBB ? 4 : 0
                col.layer.masksToBounds = isBB
                if isBB {
                    col.backgroundColor = teamASeats.contains(seat)
                        ? UIColor.systemYellow.withAlphaComponent(0.22)
                        : UIColor.systemBlue.withAlphaComponent(0.15)
                } else {
                    col.backgroundColor = .clear
                }
                if let r = result, let scores = r.scores, seat < scores.count, scores[seat] > 0 {
                    col.text = "\(scores[seat])"
                    let delta = seat < deltas.count ? deltas[seat] : 0.0
                    if delta > 0.001       { col.textColor = .systemGreen }
                    else if delta < -0.001 { col.textColor = .systemRed }
                    else                   { col.textColor = .label }
                } else {
                    col.text      = "—"
                    col.textColor = .tertiaryLabel
                }
            }
            moneyRow.isHidden = true
            gameRow.isHidden  = true
            skinsRow.isHidden = true
            // Match-play wide layout: 2–4 players fill the full row width.
            let wideLayout = playerNames.count <= 4
            if wideLayout != isMatchPlayLayout || playerNames.count != matchPlayColumnCount {
                isMatchPlayLayout    = wideLayout
                matchPlayColumnCount = playerNames.count
                scoreEndSpacer.isHidden = wideLayout
                setNeedsLayout()
            }
            return
        }

        let wolfSlot    = result?.wolfSlot
        let partnerSlot = result?.partnerSlot

        // Wolf team indices for orange coloring.
        // Derive from money-delta sign when deltas are available — correctly identifies all
        // team members including a 3rd partner in 7-player games. Falls back to the explicit
        // wolfSlot/partnerSlot pair for in-progress holes that have no payouts yet.
        let wolfTeamIndices: Set<Int>
        if let ws = wolfSlot {
            let deltas = result?.moneyDeltas ?? result?.payouts ?? []
            let wolfDelta = ws < deltas.count ? deltas[ws] : 0.0
            if !deltas.isEmpty, abs(wolfDelta) > 0.001 {
                wolfTeamIndices = Set(deltas.indices.filter { i in
                    wolfDelta > 0 ? deltas[i] > 0.001 : deltas[i] < -0.001
                })
            } else {
                var team: Set<Int> = [ws]
                if let ps = partnerSlot { team.insert(ps) }
                wolfTeamIndices = team
            }
        } else {
            wolfTeamIndices = []
        }

        for (i, col) in scoreCols.enumerated() {
            col.font = .systemFont(ofSize: 16, weight: .semibold)
            col.backgroundColor     = .clear
            col.layer.cornerRadius  = 0
            col.layer.masksToBounds = false
            if let r = result, let scores = r.scores, i < scores.count, scores[i] > 0 {
                col.text      = "\(scores[i])"
                col.textColor = wolfTeamIndices.contains(i) ? .systemOrange : .label
            } else {
                col.text      = "—"
                col.textColor = .tertiaryLabel
            }
        }

        // Money sub-row: show whenever a hole result exists (display 0 for zero deltas)
        if let deltas = result?.moneyDeltas ?? result?.payouts {
            moneyRow.isHidden = false
            for (i, col) in moneyCols.enumerated() {
                if i < deltas.count {
                    let v = deltas[i]
                    let absV = Swift.abs(v)
                    let formatted = absV.truncatingRemainder(dividingBy: 1) == 0
                        ? String(Int(absV))
                        : String(format: "%.2f", absV)
                    if v > 0 {
                        col.text      = "\(formatted)"
                        col.textColor = .systemGreen
                    } else if v < 0 {
                        col.text      = "\(formatted)"
                        col.textColor = .systemRed
                    } else {
                        col.text      = "0"
                        col.textColor = .secondaryLabel
                    }
                } else {
                    col.text      = ""
                    col.textColor = .tertiaryLabel
                }
            }
        } else {
            moneyRow.isHidden = true
        }

        // Game dollars sub-row: running cumulative total through this hole
        if !cumulativeTotals.isEmpty {
            gameRow.isHidden = false
            for (i, col) in gameCols.enumerated() {
                guard i < cumulativeTotals.count else { col.text = ""; col.textColor = .tertiaryLabel; continue }
                let v = cumulativeTotals[i]
                let absV = Swift.abs(v)
                let formatted = absV.truncatingRemainder(dividingBy: 1) == 0
                    ? String(Int(absV))
                    : String(format: "%.2f", absV)
                if v > 0      { col.text = "\(formatted)"; col.textColor = .systemGreen }
                else if v < 0 { col.text = "\(formatted)"; col.textColor = .systemRed }
                else          { col.text = "0";             col.textColor = .secondaryLabel }
            }
        } else {
            gameRow.isHidden = true
        }

        // Skins sub-row: hidden for >5 player sessions (Skins is off for those rounds).
        let skinWinner = result?.skinWinner
        let skinCount  = result?.skinCount ?? 1
        let tiedSeats: Set<Int> = {
            guard let raw = result?.skinTiedSeats else { return [] }
            return Set(raw.split(separator: ",").compactMap { Int($0) })
        }()
        let hasSkinActivity = skinWinner != nil || !tiedSeats.isEmpty
        if hasSkinActivity, playerNames.count <= MAX_PLAYERS {
            skinsRow.isHidden = false
            for (i, col) in skinsCols.enumerated() {
                let playerName = i < playerNames.count ? playerNames[i] : nil
                if let winner = skinWinner?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   let name = playerName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   winner == name {
                    col.text      = "\(skinCount)"
                    col.textColor = .systemYellow
                } else if tiedSeats.contains(i) {
                    col.text      = "C"
                    col.textColor = .secondaryLabel
                } else {
                    col.text      = ""
                    col.textColor = .tertiaryLabel
                }
            }
        } else {
            skinsRow.isHidden = true
        }

        // Match-play wide layout: 2–4 players fill the full row width.
        let wideLayout = isMatchPlayRow && playerNames.count <= 4
        if wideLayout != isMatchPlayLayout || playerNames.count != matchPlayColumnCount {
            isMatchPlayLayout    = wideLayout
            matchPlayColumnCount = playerNames.count
            scoreEndSpacer.isHidden = wideLayout
            setNeedsLayout()
        }
    }
}

// MARK: - UITableViewDelegate

extension WolfSpectatorViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? { nil }
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 0 }
}

