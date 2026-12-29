//
//  RemoteMatchesViewController.swift
//  WolfmoreGolf
//
import UIKit

final class RemoteMatchesViewController: UIViewController {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let segmentedControl = UISegmentedControl(items: ["1v1", "2v2", "Tournament"])
    private var todayMatches: [MatchRecord] = []
    private var pastMatches:  [MatchRecord] = []
    private var myTournaments: [PickAProTournamentRow] = []
    private var isLoading = false
    private var isTournamentsLoading = false

    private var isTournamentTab: Bool { segmentedControl.selectedSegmentIndex == 2 }

    // Match sections filtered to the active segment type
    private var allSections: [(header: String, rows: [MatchRecord], isPast: Bool)] {
        var out: [(String, [MatchRecord], Bool)] = []
        let today: [MatchRecord]
        let past:  [MatchRecord]
        switch segmentedControl.selectedSegmentIndex {
        case 0:
            today = todayMatches.filter { !RemoteMatchRouter.isBestBall($0) }
            past  = pastMatches.filter  { !RemoteMatchRouter.isBestBall($0) }
        case 1:
            today = todayMatches.filter { RemoteMatchRouter.isBestBall($0) }
            past  = pastMatches.filter  { RemoteMatchRouter.isBestBall($0) }
        default:
            today = []; past = []
        }
        if !today.isEmpty { out.append(("Active Matches", today, false)) }
        if !past.isEmpty  { out.append(("Past Matches",   past,  true))  }
        return out
    }

    // Tournament tab content model
    private enum TournamentRow {
        case createButton
        case joinButton
        case tournament(PickAProTournamentRow)
        case empty(String)
    }
    private var tournamentSections: [(header: String?, rows: [TournamentRow])] {
        var out: [(String?, [TournamentRow])] = []
        out.append((nil, [.createButton, .joinButton]))
        if isTournamentsLoading {
            out.append(("My Tournaments", [.empty("Loading…")]))
        } else if myTournaments.isEmpty {
            out.append(("My Tournaments", [.empty("No tournaments yet")]))
        } else {
            out.append(("My Tournaments", myTournaments.map { .tournament($0) }))
        }
        return out
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Remote Matches"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(newMatchTapped))
        setupSegmentedControl()
        setupTableView()
    }

    private func setupSegmentedControl() {
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(segmentedControl)
        segmentedControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(MatchCell.self,            forCellReuseIdentifier: MatchCell.reuseID)
        tableView.register(TournamentActionCell.self, forCellReuseIdentifier: TournamentActionCell.reuseID)
        tableView.register(TournamentRowCell.self,    forCellReuseIdentifier: TournamentRowCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func segmentChanged() {
        tableView.reloadData()
        if isTournamentTab && myTournaments.isEmpty && !isTournamentsLoading {
            loadTournaments()
        }
    }

    @objc private func newMatchTapped() {
        if isTournamentTab { return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "New Nassau 1v1", style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.startLiveMatch(from: self)
        })
        sheet.addAction(UIAlertAction(title: "New Best Ball Nassau 2v2", style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.startBestBallMatch(from: self)
        })
        sheet.addAction(UIAlertAction(title: "Join Match", style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.joinRemoteMatch(from: self)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(sheet, animated: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isLoading = false
        loadMatches()
        if isTournamentTab { loadTournaments() }
    }

    private func loadMatches() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                let fetched = try await SupabaseService.shared.fetchActiveMatches()
                await MainActor.run {
                    let hidden = HiddenMatchStore.hiddenIds()
                    let sorted = fetched.filter { !hidden.contains($0.id) }.sorted {
                        let d0 = Self.parseSupabaseDate($0.createdAt ?? "") ?? .distantPast
                        let d1 = Self.parseSupabaseDate($1.createdAt ?? "") ?? .distantPast
                        return d0 > d1
                    }
                    let startOfToday = Calendar.current.startOfDay(for: Date())
                    self.todayMatches = sorted.filter {
                        (Self.parseSupabaseDate($0.createdAt ?? "") ?? .distantPast) >= startOfToday
                    }
                    self.pastMatches = sorted.filter {
                        (Self.parseSupabaseDate($0.createdAt ?? "") ?? .distantPast) < startOfToday
                    }
                    self.isLoading = false
                    if !self.isTournamentTab { self.tableView.reloadData() }
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    if !self.isTournamentTab {
                        self.showAlert(title: "Load Failed", message: error.localizedDescription)
                    }
                }
            }
        }
    }

    private func loadTournaments() {
        guard !isTournamentsLoading else { return }
        isTournamentsLoading = true
        let deviceId = DeviceID.id
        Task {
            do {
                let rows = try await SupabaseService.shared.fetchMyPickAProTournaments(deviceId: deviceId)
                await MainActor.run {
                    self.myTournaments = rows
                    self.isTournamentsLoading = false
                    if self.isTournamentTab { self.tableView.reloadData() }
                }
            } catch {
                await MainActor.run {
                    self.isTournamentsLoading = false
                    if self.isTournamentTab { self.tableView.reloadData() }
                }
            }
        }
    }

    private func createTournamentTapped() {
        let vc = PickAProCreateViewController()
        navigationController?.pushViewController(vc, animated: true)
    }

    private func joinTournamentTapped() {
        let vc = ClubEventJoinViewController()
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    private func openTournament(_ t: PickAProTournamentRow) {
        Task {
            do {
                let event = try await SupabaseService.shared.fetchPickAProEvent(id: t.id)
                await MainActor.run {
                    let vc = PickAProFieldViewController(event: event)
                    self.navigationController?.pushViewController(vc, animated: true)
                }
            } catch {
                await MainActor.run {
                    self.showAlert(title: "Load Failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func match(at indexPath: IndexPath) -> MatchRecord {
        allSections[indexPath.section].rows[indexPath.row]
    }

    private func removeMatch(at indexPath: IndexPath) {
        let m = match(at: indexPath)
        HiddenMatchStore.hide(id: m.id)
        let isPast = allSections[indexPath.section].isPast
        if isPast {
            pastMatches.removeAll { $0.id == m.id }
        } else {
            todayMatches.removeAll { $0.id == m.id }
        }
        if tableView.numberOfRows(inSection: indexPath.section) == 1 {
            tableView.deleteSections([indexPath.section], with: .automatic)
        } else {
            tableView.deleteRows(at: [indexPath], with: .automatic)
        }
    }

    private func isActiveMatch(_ match: MatchRecord) -> Bool {
        guard let ids = GameManager.shared.currentGame?.remoteMatchIds, !ids.isEmpty else {
            guard let activeId = GameManager.shared.currentGame?.remoteMatchId else { return false }
            return match.id == activeId
        }
        return ids.contains(match.id)
    }

    // Supabase returns timestamps like "2026-05-30T14:22:33.123456+00:00".
    // Try progressively looser parsers until one succeeds.
    static func parseSupabaseDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        // 1) with fractional seconds + timezone offset (most common Supabase format)
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        // 2) without fractional seconds
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) { return d }
        // 3) DateFormatter fallback for "+00:00" offset variants
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSSZZZZZ",
                    "yyyy-MM-dd'T'HH:mm:ssZZZZZ"] {
            df.dateFormat = fmt
            if let d = df.date(from: raw) { return d }
        }
        return nil
    }

    private func showAlert(title: String, message: String) {
        let ac = UIAlertController(title: title, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
}

// MARK: - UITableViewDataSource

extension RemoteMatchesViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        if isTournamentTab { return tournamentSections.count }
        if isLoading || allSections.isEmpty { return 1 }
        return allSections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if isTournamentTab { return tournamentSections[section].rows.count }
        if isLoading || allSections.isEmpty { return 0 }
        return allSections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if isTournamentTab { return tournamentSections[section].header }
        if isLoading { return "Loading…" }
        if allSections.isEmpty { return "No Matches" }
        return allSections[section].header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if isTournamentTab {
            switch tournamentSections[indexPath.section].rows[indexPath.row] {
            case .createButton:
                let cell = tableView.dequeueReusableCell(withIdentifier: TournamentActionCell.reuseID, for: indexPath) as! TournamentActionCell
                cell.configure(title: "Create Pro Tournament", systemImage: "plus.circle.fill",   tint: .systemGreen)
                return cell
            case .joinButton:
                let cell = tableView.dequeueReusableCell(withIdentifier: TournamentActionCell.reuseID, for: indexPath) as! TournamentActionCell
                cell.configure(title: "Join with Code",         systemImage: "arrow.right.circle.fill", tint: .systemBlue)
                return cell
            case .tournament(let t):
                let cell = tableView.dequeueReusableCell(withIdentifier: TournamentRowCell.reuseID, for: indexPath) as! TournamentRowCell
                cell.configure(with: t)
                return cell
            case .empty(let msg):
                let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
                cell.textLabel?.text = msg
                cell.textLabel?.textColor = .secondaryLabel
                cell.isUserInteractionEnabled = false
                return cell
            }
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: MatchCell.reuseID, for: indexPath) as! MatchCell
        let m = match(at: indexPath)
        let isPast = allSections[indexPath.section].isPast
        cell.configure(with: m, current: isActiveMatch(m), ended: isPast)
        return cell
    }
}

// MARK: - UITableViewDelegate

extension RemoteMatchesViewController: UITableViewDelegate {

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if isTournamentTab {
            switch tournamentSections[indexPath.section].rows[indexPath.row] {
            case .createButton:
                createTournamentTapped()
            case .joinButton:
                joinTournamentTapped()
            case .tournament(let t):
                openTournament(t)
            case .empty:
                break
            }
            return
        }
        guard let nav = navigationController else { return }
        RemoteMatchRouter.open(match(at: indexPath), from: nav)
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        if isTournamentTab { return nil }
        let action = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            self?.removeMatch(at: indexPath)
            done(true)
        }
        action.backgroundColor = .systemRed
        return UISwipeActionsConfiguration(actions: [action])
    }
}

// MARK: - MatchCell

private final class MatchCell: UITableViewCell {

    static let reuseID = "MatchCell"

    private let borderBar  = UIView()
    private let codeLabel  = UILabel()
    private let detailLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        borderBar.translatesAutoresizingMaskIntoConstraints = false
        borderBar.layer.cornerRadius = 2
        contentView.addSubview(borderBar)

        codeLabel.font = .systemFont(ofSize: 18, weight: .medium)
        codeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(codeLabel)

        detailLabel.font = .systemFont(ofSize: 13)
        detailLabel.numberOfLines = 2
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            borderBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            borderBar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            borderBar.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            borderBar.widthAnchor.constraint(equalToConstant: 4),

            codeLabel.leadingAnchor.constraint(equalTo: borderBar.trailingAnchor, constant: 12),
            codeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            codeLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),

            detailLabel.leadingAnchor.constraint(equalTo: codeLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: codeLabel.trailingAnchor),
            detailLabel.topAnchor.constraint(equalTo: codeLabel.bottomAnchor, constant: 2),
            detailLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])

        accessoryType = .disclosureIndicator
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(with match: MatchRecord, current: Bool, ended: Bool) {
        codeLabel.text = "Code: \(match.code)"
        codeLabel.textColor = current ? .label : (ended ? .secondaryLabel : .label)

        let summary: String
        if RemoteMatchRouter.isBestBall(match) {
            let team1Names = match.players?.filter { $0.team == "1" }.map { $0.name } ?? []
            let team2Names = match.players?.filter { $0.team == "2" }.map { $0.name } ?? []
            let t1 = team1Names.isEmpty ? "Team 1" : team1Names.joined(separator: "/")
            let t2 = team2Names.isEmpty ? "Team 2" : team2Names.joined(separator: "/")
            summary = "Best Ball Nassau 2v2 · \(t1) vs \(t2)"
        } else {
            let host = match.hostName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                         ?? match.courseA ?? "Unknown"
            let opp  = match.opponentName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            summary = "Nassau · \(host)" + (opp.map { " vs \($0)" } ?? "")
        }

        var details: [String] = [summary]
        if ended {
            details.append("Ended")
        } else if let raw = match.createdAt,
                  let date = RemoteMatchesViewController.parseSupabaseDate(raw) {
            details.append(Self.relativeTime(from: date))
        }
        detailLabel.text = details.joined(separator: " · ")
        detailLabel.textColor = current ? .secondaryLabel : (ended ? .tertiaryLabel : .secondaryLabel)

        borderBar.backgroundColor = current ? .systemGreen : .systemGray3
    }

    private static func relativeTime(from date: Date) -> String {
        let secs = Int(Date().timeIntervalSince(date))
        if secs < 60  { return "just now" }
        if secs < 3600 { return "\(secs / 60)m ago" }
        if secs < 86400 { return "\(secs / 3600)h ago" }
        return "\(secs / 86400)d ago"
    }
}

// MARK: - TournamentActionCell

private final class TournamentActionCell: UITableViewCell {

    static let reuseID = "TournamentActionCell"

    private let iconView   = UIImageView()
    private let titleLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(iconView)

        titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, systemImage: String, tint: UIColor) {
        titleLabel.text = title
        titleLabel.textColor = tint
        iconView.image = UIImage(systemName: systemImage)
        iconView.tintColor = tint
    }
}

// MARK: - TournamentRowCell

private final class TournamentRowCell: UITableViewCell {

    static let reuseID = "TournamentRowCell"

    private let nameLabel   = UILabel()
    private let detailLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        nameLabel.font = .systemFont(ofSize: 16, weight: .medium)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        detailLabel.font = .systemFont(ofSize: 13)
        detailLabel.textColor = .secondaryLabel
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),

            detailLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
            detailLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            detailLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])

        accessoryType = .disclosureIndicator
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(with t: PickAProTournamentRow) {
        nameLabel.text = t.name
        var parts: [String] = [statusDisplay(t.status)]
        if t.isOrganizer             { parts.append("Organizer") }
        if let pro = t.assignedProName { parts.append("Pro: \(pro)") }
        detailLabel.text = parts.joined(separator: " · ")
    }

    private func statusDisplay(_ status: String) -> String {
        switch status {
        case "setup":    return "Setting up"
        case "active":   return "Active"
        case "finished": return "Finished"
        default:         return status.capitalized
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
