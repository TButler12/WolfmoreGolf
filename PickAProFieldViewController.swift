import UIKit
import UserNotifications

/// Organizer's tournament management screen — member roster, groups, join code.
/// Non-organizers see the same screen in read-only mode (management actions hidden).
final class PickAProFieldViewController: UITableViewController {

    // MARK: - State

    private var event: ClubEventRecord
    private var roster: [PickAProPlayerRecord] = []
    private var pros: [TournamentPro] = []
    private var isLoading = false
    private var localGroupNames: Set<String> = []

    private var proNameById: [UUID: String] {
        Dictionary(uniqueKeysWithValues: pros.map { ($0.id, $0.name) })
    }

    private var isOrganizer: Bool {
        event.organizerDeviceId == DeviceID.id
    }
    private var combinedGroupSummary: [(name: String, count: Int)] {
        var summary = PickAProValidator.groupSummary(from: roster)
        for name in localGroupNames.sorted() {
            if !summary.contains(where: { $0.name == name }) {
                summary.append((name: name, count: 0))
            }
        }
        return summary.sorted { $0.name < $1.name }
    }

    // MARK: - Sections

    private enum Section: Equatable {
        case code, myAssignment, myCard, info, members, groups, actions, leaderboard
    }

    // Organizer sees code/info/members/groups/actions (no personal assignment row).
    // Members see code/myAssignment/[myCard]/info/members/groups/[leaderboard].
    // leaderboard appears for members once assignments are locked (something to show).
    private var sections: [Section] {
        if isOrganizer {
            return [.code, .info, .members, .groups, .actions]
        }
        var s: [Section] = [.code, .myAssignment]
        if shouldShowCardEntry { s.append(.myCard) }
        s += [.info, .members, .groups]
        if event.assignmentLocked { s.append(.leaderboard) }
        return s
    }

    private var me: PickAProPlayerRecord? {
        roster.first(where: { $0.playerDeviceId == DeviceID.id })
    }

    private var shouldShowCardEntry: Bool { event.assignmentLocked }

    private var reminderNotificationID: String { "pickapro-reminder-\(event.id.uuidString)" }

    private func sectionIndex(_ s: Section) -> Int { sections.firstIndex(of: s)! }

    // MARK: - Reuse IDs

    private enum ReuseID {
        static let code    = "codeCell"
        static let buttons = "codeButtonsCell"
        static let info    = "infoCell"
        static let plain   = "plainCell"
        static let member  = MemberCell.reuseID
    }

    // MARK: - Init

    init(event: ClubEventRecord) {
        self.event = event
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = event.name
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: ReuseID.code)
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: ReuseID.info)
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: ReuseID.plain)
        tableView.register(CodeButtonsCell.self,   forCellReuseIdentifier: ReuseID.buttons)
        tableView.register(MemberCell.self,        forCellReuseIdentifier: ReuseID.member)
        let shareItem = UIBarButtonItem(
            barButtonSystemItem: .action, target: self, action: #selector(shareTapped))
        navigationItem.rightBarButtonItem = shareItem
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadRoster()
    }

    // MARK: - Load

    @objc private func handleRefresh() {
        guard !isLoading else { refreshControl?.endRefreshing(); return }
        loadRoster()
    }

    private func loadRoster() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            async let rosterResult = SupabaseService.shared.fetchPickAProRoster(tournamentId: event.id)
            async let prosResult   = SupabaseService.shared.fetchTournamentPros(tournamentId: event.id)
            async let eventResult  = SupabaseService.shared.fetchPickAProEvent(id: event.id)
            do {
                let (rows, proRows, updatedEvent) = try await (rosterResult, prosResult, eventResult)
                await MainActor.run {
                    self.roster    = rows
                    self.pros      = proRows
                    self.event     = updatedEvent
                    self.isLoading = false
                    self.tableView.reloadData()
                    self.refreshControl?.endRefreshing()
                    self.scheduleCardReminderIfNeeded()
                }
            } catch let error as NSError where error.domain == "PickAPro" && error.code == 404 {
                await MainActor.run {
                    self.isLoading = false
                    self.refreshControl?.endRefreshing()
                    let ac = UIAlertController(
                        title: "Event Removed",
                        message: "This tournament no longer exists.",
                        preferredStyle: .alert)
                    ac.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
                        self?.navigationController?.popViewController(animated: true)
                    })
                    self.present(ac, animated: true)
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.refreshControl?.endRefreshing()
                }
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .code:         return 2
        case .myAssignment: return 1
        case .myCard:       return PickAProValidator.availableRounds(for: event.countingRounds ?? "sat").count
        case .info:         return infoRows.count
        case .members:
            if roster.isEmpty { return isOrganizer ? 2 : 1 }
            return roster.count + (isOrganizer ? 1 : 0)
        case .groups:
            let gs = combinedGroupSummary
            return (gs.isEmpty ? 1 : gs.count) + (isOrganizer ? 1 : 0)
        case .actions:
            return actionTitles.count
        case .leaderboard:
            return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch sections[section] {
        case .code:         return "Join Code"
        case .myAssignment: return "Your Assignment"
        case .myCard:       return event.countingRounds == "both" ? "My Cards" : "My Card"
        case .info:         return "Tournament"
        case .members:      return "Members (\(roster.count)/\(event.maxEntries))"
        case .groups:       return "Groups"
        case .actions:      return "Manage"
        case .leaderboard:  return nil
        }
    }

    private var infoRows: [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if let te = event.tourEventName, !te.isEmpty  { rows.append(("Tour Event", te)) }
        if let tc = event.tourCourseName, !tc.isEmpty { rows.append(("Tour Course", tc)) }
        rows.append(("Counts", PickAProValidator.countingRoundsDisplay(event.countingRounds ?? "sat")))
        if let s = event.playWindowStart, let e = event.playWindowEnd,
           let display = PickAProValidator.playWindowDisplay(start: s, end: e) {
            rows.append(("Play any day", display))
        }
        if isOrganizer, let pars = event.tourPars, pars.count == 18 {
            let front = pars[0..<9].reduce(0, +)
            let back  = pars[9..<18].reduce(0, +)
            rows.append(("Tour Pars", "\(front) + \(back) = \(front + back)"))
        }
        rows.append(("Stage", stagePipeline))
        // Warn organizer/members when window is open but scores aren't locked yet
        if event.assignmentLocked && !event.proScoresFinalized
                && PickAProValidator.isWithinPlayWindow(event: event) {
            rows.append(("Note", "Pro scores not yet finalized — leaderboard updates when finalized"))
        }
        return rows
    }

    private var stagePipeline: String {
        func m(_ done: Bool) -> String { done ? "✓" : "◦" }
        let windowDone = playWindowPast() || allCardsIn
        return "\(m(true)) Set up  \(m(event.assignmentLocked)) Pros  \(m(event.proScoresFinalized)) Scores  \(m(windowDone)) Play  \(m(event.status == "closed")) Final"
    }

    private var allCardsIn: Bool {
        guard !roster.isEmpty else { return false }
        let rounds = PickAProValidator.availableRounds(for: event.countingRounds ?? "sat")
        return roster.allSatisfy { p in
            rounds.allSatisfy { r in r == 1 ? p.cardSubmittedDay1 : p.cardSubmittedDay2 }
        }
    }

    private func playWindowPast() -> Bool {
        guard let endStr = event.playWindowEnd else { return false }
        let tz = event.timeZone.flatMap { TimeZone(identifier: $0) } ?? TimeZone(identifier: "UTC")!
        let f  = DateFormatter()
        f.locale     = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone   = tz
        return f.string(from: Date()) > endStr
    }

    private var actionTitles: [String] {
        let finalize = event.proScoresFinalized ? "Unfinalize Pro Scores" : "Finalize Pro Scores"
        return ["Pros", "Assign Pros", "Pro Scores", "Leaderboard", finalize, "Delete Tournament"]
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {

        case .myAssignment:
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.info, for: indexPath)
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = "Your Pro"
            if event.assignmentLocked {
                if let me = roster.first(where: { $0.playerDeviceId == DeviceID.id }),
                   let proId = me.proId,
                   let pro = pros.first(where: { $0.id == proId }) {
                    cfg.secondaryText = pro.name
                    cfg.secondaryTextProperties.font = .systemFont(ofSize: 17, weight: .semibold)
                    cfg.secondaryTextProperties.color = .label
                } else {
                    cfg.secondaryText = "Assignment pending"
                    cfg.secondaryTextProperties.color = .secondaryLabel
                }
            } else {
                cfg.secondaryText = "Pros assigned Friday night"
                cfg.secondaryTextProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell

        case .myCard:
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            let round = indexPath.row + 1
            let isBoth = event.countingRounds == "both"
            let roundLabel = isBoth ? "Round \(round)" : "Round 1"
            let submitted = round == 1 ? (me?.cardSubmittedDay1 ?? false)
                                       : (me?.cardSubmittedDay2 ?? false)
            let windowOpen = PickAProValidator.isWithinPlayWindow(event: event)
            if event.status == "closed" {
                cfg.text = "\(roundLabel) – event closed"
                cfg.textProperties.color = .secondaryLabel
                cell.selectionStyle = .none
            } else if submitted {
                cfg.text = "\(roundLabel) submitted ✓"
                cfg.textProperties.color = .secondaryLabel
                cell.selectionStyle = .none
            } else if windowOpen {
                cfg.text = "Enter \(roundLabel) card"
                cfg.textProperties.color = .systemBlue
                cell.selectionStyle = .default
            } else {
                cfg.text = "\(roundLabel) – window closed"
                cfg.textProperties.color = .secondaryLabel
                cell.selectionStyle = .none
            }
            cell.contentConfiguration = cfg
            return cell

        case .code:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.code, for: indexPath)
                var cfg = cell.defaultContentConfiguration()
                cfg.text = event.code
                cfg.textProperties.font = UIFont.monospacedSystemFont(ofSize: 32, weight: .bold)
                cfg.textProperties.alignment = .center
                cell.contentConfiguration = cfg
                cell.selectionStyle = .default
                cell.accessoryType = .none
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.buttons, for: indexPath) as! CodeButtonsCell
                cell.onCopy  = { [weak self] in self?.copyCode() }
                cell.onShare = { [weak self] in self?.shareTapped() }
                cell.onQR    = { [weak self] in self?.showQR() }
                return cell
            }

        case .info:
            let row = infoRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.info, for: indexPath)
            if row.label == "Stage" || row.label == "Note" {
                var cfg = cell.defaultContentConfiguration()
                cfg.text = row.value
                cfg.textProperties.font        = .preferredFont(forTextStyle: .footnote)
                cfg.textProperties.color       = row.label == "Note" ? .systemOrange : .secondaryLabel
                cfg.textProperties.numberOfLines = 0
                cell.contentConfiguration = cfg
                cell.selectionStyle = .none
                cell.accessoryType  = .none
                return cell
            }
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = row.label
            cfg.secondaryText = row.value
            cell.contentConfiguration = cfg
            let editableLabels: Set<String> = ["Play any day", "Tour Pars"]
            let isEditableByOrganizer = isOrganizer && editableLabels.contains(row.label)
            cell.selectionStyle = isEditableByOrganizer ? .default : .none
            cell.accessoryType  = isEditableByOrganizer ? .disclosureIndicator : .none
            return cell

        case .leaderboard:
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "Leaderboard"
            cfg.textProperties.color = .systemBlue
            cell.contentConfiguration = cfg
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
            return cell

        case .members:
            let addRow = roster.isEmpty ? 1 : roster.count
            if roster.isEmpty && indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
                var cfg = cell.defaultContentConfiguration()
                cfg.text = "No members yet — share the code above"
                cfg.textProperties.color = .secondaryLabel
                cell.contentConfiguration = cfg
                cell.selectionStyle = .none
                return cell
            }
            if isOrganizer && indexPath.row == addRow {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
                var cfg = cell.defaultContentConfiguration()
                cfg.text = "Add Member by Hand…"
                cfg.textProperties.color = .systemBlue
                cell.contentConfiguration = cfg
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.member, for: indexPath) as! MemberCell
            let member = roster[indexPath.row]
            let proName: String? = event.assignmentLocked
                ? member.proId.flatMap { proNameById[$0] }
                : nil
            cell.configure(with: member, proName: proName)
            return cell

        case .groups:
            let gs = combinedGroupSummary
            let addRow = gs.isEmpty ? 1 : gs.count
            if isOrganizer && indexPath.row == addRow {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
                var cfg = cell.defaultContentConfiguration()
                cfg.text = "Add Group…"
                cfg.textProperties.color = .systemBlue
                cell.contentConfiguration = cfg
                return cell
            }
            if gs.isEmpty {
                let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
                var cfg = cell.defaultContentConfiguration()
                let hint = isOrganizer
                    ? "No groups yet — tap a member row to assign them to a group"
                    : "No groups"
                cfg.text = hint
                cfg.textProperties.color = .secondaryLabel
                cfg.textProperties.numberOfLines = 0
                cell.contentConfiguration = cfg
                cell.selectionStyle = .none
                return cell
            }
            let g = gs[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "\(g.name)  (\(g.count))"
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell

        case .actions:
            let cell = tableView.dequeueReusableCell(withIdentifier: ReuseID.plain, for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = actionTitles[indexPath.row]
            let isDelete   = indexPath.row == actionTitles.count - 1
            let isFinalize = indexPath.row == actionTitles.count - 2
            if isDelete {
                cfg.textProperties.color = .systemRed
            } else if isFinalize {
                cfg.textProperties.color = event.proScoresFinalized ? .secondaryLabel : .label
            }
            cell.contentConfiguration = cfg
            cell.accessoryType = (isDelete || isFinalize) ? .none : .disclosureIndicator
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section] {
        case .code where indexPath.row == 0:
            copyCode()
        case .info where isOrganizer && infoRows[indexPath.row].label == "Play any day":
            pushEditWindowVC()
        case .info where isOrganizer && infoRows[indexPath.row].label == "Tour Pars":
            pushEditTourParsVC()
        case .myAssignment:
            break
        case .myCard:
            let round = indexPath.row + 1
            guard let memberRecord = me else { break }
            let submitted = round == 1 ? memberRecord.cardSubmittedDay1 : memberRecord.cardSubmittedDay2
            guard !submitted else { break }
            guard PickAProValidator.isWithinPlayWindow(event: event) else { break }
            let cardVC = PickAProCardViewController(event: event, player: memberRecord, day: round)
            cardVC.onCardSubmitted = { [weak self] in self?.loadRoster() }
            navigationController?.pushViewController(cardVC, animated: true)
        case .members where indexPath.row == (roster.isEmpty ? 1 : roster.count) && isOrganizer:
            addMemberByHand()
        case .members where !roster.isEmpty:
            if isOrganizer { memberActionSheet(for: roster[indexPath.row], at: indexPath) }
        case .groups where isOrganizer && indexPath.row == (combinedGroupSummary.isEmpty ? 1 : combinedGroupSummary.count):
            addGroupTapped()
        case .leaderboard:
            pushLeaderboardVC()
        case .actions:
            switch indexPath.row {
            case 0: pushProsVC()
            case 1: pushAssignVC()
            case 2: pushProScoresVC()
            case 3: pushLeaderboardVC()
            case 4: event.proScoresFinalized ? confirmUnfinalizeProScores() : confirmFinalizeProScores()
            case 5: confirmDeleteTournament()
            default: break
            }
        default: break
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard isOrganizer,
              sections[indexPath.section] == .members,
              !roster.isEmpty,
              indexPath.row < roster.count else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            self?.confirmRemove(at: indexPath)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }

    // MARK: - Code Actions

    private func copyCode() {
        UIPasteboard.general.string = event.code
        showBanner("Copied")
    }

    private func showQR() {
        let url = ShareLinks.joinClubEvent(code: event.code)
        let vc = QRCodeViewController(url: url, codeText: event.code)
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    // MARK: - Organizer Actions

    @objc private func shareTapped() {
        let link = ShareLinks.joinClubEvent(code: event.code)
        let name = event.tourEventName.map { " — \($0)" } ?? ""
        let text = "Join \"\(event.name)\"\(name) Pick a Pro Tournament on WolfMore Golf. Code: \(event.code)"
        let vc = UIActivityViewController(activityItems: [link, text], applicationActivities: nil)
        vc.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(vc, animated: true)
    }

    private func addGroupTapped() {
        let ac = UIAlertController(title: "New Group", message: "Enter a name (e.g. 'A Flight', 'Group 1')", preferredStyle: .alert)
        ac.addTextField { $0.placeholder = "Group name" }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak ac] _ in
            guard let self else { return }
            let name = (ac?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            self.localGroupNames.insert(name)
            self.tableView.reloadSections(IndexSet(integer: self.sectionIndex(.groups)), with: .automatic)
        })
        present(ac, animated: true)
    }

    private func pushProsVC() {
        navigationController?.pushViewController(
            PickAProProsViewController(event: event), animated: true)
    }

    private func pushProScoresVC() {
        navigationController?.pushViewController(
            PickAProProScoresViewController(event: event, roster: roster, pros: pros),
            animated: true)
    }

    private func pushAssignVC() {
        let vc = PickAProAssignViewController(event: event)
        vc.onEventUpdated = { [weak self] updated in
            self?.event = updated
            self?.tableView.reloadData()
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func pushLeaderboardVC() {
        navigationController?.pushViewController(
            PickAProLeaderboardViewController(event: event, isOrganizer: isOrganizer),
            animated: true)
    }

    private func pushEditWindowVC() {
        let vc = PickAProEditWindowViewController(event: event)
        vc.onWindowUpdated = { [weak self] in
            self?.loadRoster()
        }
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    private func pushEditTourParsVC() {
        guard let pars = event.tourPars else { return }
        let hasCards = roster.contains { $0.cardSubmittedDay1 || $0.cardSubmittedDay2 }
        let vc = PickAProEditTourParsViewController(event: event, currentPars: pars, hasSubmittedCards: hasCards)
        vc.onTourParsUpdated = { [weak self] in
            self?.loadRoster()
        }
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    private func confirmDeleteTournament() {
        let ac = UIAlertController(
            title: "Delete Tournament?",
            message: "This will permanently delete the tournament, all members, and all scores. This cannot be undone.",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.performDeleteTournament()
        })
        present(ac, animated: true)
    }

    private func performDeleteTournament() {
        Task {
            do {
                try await SupabaseService.shared.deleteClubEvent(id: event.id)
                await MainActor.run {
                    self.navigationController?.popViewController(animated: true)
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func showComingSoon(_ feature: String) {
        let ac = UIAlertController(title: feature, message: "Coming in a future update.", preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    private func addMemberByHand() {
        let ac = UIAlertController(title: "Add Member", message: nil, preferredStyle: .alert)
        ac.addTextField { $0.placeholder = "Name" }
        ac.addTextField { tf in
            tf.placeholder = "Handicap (e.g. 12)"
            tf.keyboardType = .decimalPad
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak ac] _ in
            guard let self else { return }
            let name = ac?.textFields?[0].text?.trimmingCharacters(in: .whitespaces) ?? ""
            let hcStr = ac?.textFields?[1].text ?? ""
            guard !name.isEmpty else { self.showAlert("Name is required."); return }
            let hc = Double(hcStr) ?? 0
            self.performAddMember(name: name, handicap: hc)
        })
        present(ac, animated: true)
    }

    private func performAddMember(name: String, handicap: Double) {
        Task {
            do {
                let record = try await SupabaseService.shared.addPickAProMember(
                    tournamentId: event.id, name: name, handicap: handicap)
                await MainActor.run {
                    self.roster.append(record)
                    self.roster.sort { $0.playerName < $1.playerName }
                    self.tableView.reloadSections(IndexSet(integer: self.sectionIndex(.members)), with: .automatic)
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func memberActionSheet(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let hcNote = player.wasHandicapOverridden ? " (overridden)" : ""
        let sheet = UIAlertController(title: player.playerName,
                                      message: player.displayHandicap + hcNote,
                                      preferredStyle: .actionSheet)
        // Claim actions — shown first when a claim is pending, so organiser sees them immediately.
        if player.hasPendingClaim {
            sheet.addAction(UIAlertAction(title: "Approve Claim", style: .default) { [weak self] _ in
                self?.confirmApproveClaim(for: player)
            })
            sheet.addAction(UIAlertAction(title: "Deny Claim", style: .default) { [weak self] _ in
                self?.performDenyClaim(for: player)
            })
        }
        sheet.addAction(UIAlertAction(title: "Change Group", style: .default) { [weak self] _ in
            self?.changeGroupSheet(for: player, at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Remove from Group", style: .default) { [weak self] _ in
            self?.setGroup(nil, for: player, at: indexPath)
        })
        if event.assignmentLocked {
            sheet.addAction(UIAlertAction(title: "Edit Handicap…", style: .default) { [weak self] _ in
                self?.editHandicap(for: player, at: indexPath)
            })
        }
        if player.cardSubmittedDay1 {
            sheet.addAction(UIAlertAction(title: "Unlock Card (Day 1)", style: .default) { [weak self] _ in
                self?.unlockCard(for: player, day: 1)
            })
        }
        if player.cardSubmittedDay2 && event.countingRounds == "both" {
            sheet.addAction(UIAlertAction(title: "Unlock Card (Day 2)", style: .default) { [weak self] _ in
                self?.unlockCard(for: player, day: 2)
            })
        }
        if player.playerDeviceId != nil {
            sheet.addAction(UIAlertAction(title: "Unlink Device", style: .destructive) { [weak self] _ in
                self?.confirmUnlinkDevice(for: player)
            })
        }
        sheet.addAction(UIAlertAction(title: "Remove Member", style: .destructive) { [weak self] _ in
            self?.confirmRemove(at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
        }
        present(sheet, animated: true)
    }

    // MARK: - Claim management

    private func confirmApproveClaim(for player: PickAProPlayerRecord) {
        let ac = UIAlertController(
            title: "Approve Claim",
            message: "\(player.playerName) wants to link their phone to this entry. Approve?",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Approve", style: .default) { [weak self] _ in
            self?.performApproveClaim(for: player)
        })
        present(ac, animated: true)
    }

    private func performApproveClaim(for player: PickAProPlayerRecord) {
        Task {
            do {
                try await SupabaseService.shared.approvePickAProClaim(
                    tournamentId: event.id, playerId: player.id)
                await MainActor.run { self.loadRoster() }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func performDenyClaim(for player: PickAProPlayerRecord) {
        Task {
            do {
                try await SupabaseService.shared.denyPickAProClaim(
                    tournamentId: event.id, playerId: player.id)
                await MainActor.run { self.loadRoster() }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func confirmUnlinkDevice(for player: PickAProPlayerRecord) {
        let ac = UIAlertController(
            title: "Unlink Device",
            message: "Remove device access for \(player.playerName)? They can re-claim their spot from a new device.",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Unlink", style: .destructive) { [weak self] _ in
            self?.performUnlinkDevice(for: player)
        })
        present(ac, animated: true)
    }

    private func performUnlinkDevice(for player: PickAProPlayerRecord) {
        Task {
            do {
                try await SupabaseService.shared.unlinkPickAProDevice(
                    tournamentId: event.id, playerId: player.id)
                await MainActor.run { self.loadRoster() }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func unlockCard(for player: PickAProPlayerRecord, day: Int) {
        Task {
            do {
                try await SupabaseService.shared.unlockPickAProCard(
                    tournamentId: event.id, playerId: player.id, day: day)
                await MainActor.run {
                    if let idx = self.roster.firstIndex(where: { $0.id == player.id }) {
                        if day == 1 { self.roster[idx].cardSubmittedDay1 = false }
                        else        { self.roster[idx].cardSubmittedDay2 = false }
                    }
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func changeGroupSheet(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let sheet = UIAlertController(title: "Assign to Group", message: nil, preferredStyle: .actionSheet)
        for g in combinedGroupSummary {
            sheet.addAction(UIAlertAction(title: g.name, style: .default) { [weak self] _ in
                self?.setGroup(g.name, for: player, at: indexPath)
            })
        }
        sheet.addAction(UIAlertAction(title: "New Group…", style: .default) { [weak self] _ in
            self?.promptNewGroup(for: player, at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
        }
        present(sheet, animated: true)
    }

    private func promptNewGroup(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let ac = UIAlertController(title: "New Group", message: "Enter a group name (e.g. 'A Flight', 'Group 1')", preferredStyle: .alert)
        ac.addTextField { $0.placeholder = "Group name" }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Assign", style: .default) { [weak self, weak ac] _ in
            let name = (ac?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            self?.setGroup(name, for: player, at: indexPath)
        })
        present(ac, animated: true)
    }

    private func setGroup(_ group: String?, for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        Task {
            do {
                try await SupabaseService.shared.setPickAProGroup(playerId: player.id, group: group)
                await MainActor.run {
                    if let idx = self.roster.firstIndex(where: { $0.id == player.id }) {
                        self.roster[idx].group = group
                    }
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func confirmRemove(at indexPath: IndexPath) {
        guard indexPath.row < roster.count else { return }
        let player = roster[indexPath.row]
        let ac = UIAlertController(
            title: "Remove \(player.playerName)?",
            message: "They will be removed from the tournament.",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            self?.performRemove(player: player, at: indexPath)
        })
        present(ac, animated: true)
    }

    private func performRemove(player: PickAProPlayerRecord, at indexPath: IndexPath) {
        Task {
            do {
                try await SupabaseService.shared.removePickAProMember(playerId: player.id)
                await MainActor.run {
                    self.roster.removeAll { $0.id == player.id }
                    self.tableView.reloadSections(IndexSet([self.sectionIndex(.members), self.sectionIndex(.groups)]), with: .automatic)
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Finalize / Unfinalize Pro Scores

    private func confirmFinalizeProScores() {
        let ac = UIAlertController(
            title: "Finalize Pro Scores?",
            message: "Pro scores will be locked. Members can still submit their cards. You can unfinalize if you need to make a correction.",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Finalize", style: .default) { [weak self] _ in
            self?.performFinalizeProScores()
        })
        present(ac, animated: true)
    }

    private func performFinalizeProScores() {
        Task {
            do {
                try await SupabaseService.shared.finalizeProScores(tournamentId: event.id)
                await MainActor.run { self.loadRoster() }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func confirmUnfinalizeProScores() {
        let ac = UIAlertController(
            title: "Unfinalize Pro Scores?",
            message: "Pro scores will be unlocked for editing. The leaderboard will continue to reflect the current scores until you re-finalize.",
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Unfinalize", style: .destructive) { [weak self] _ in
            self?.performUnfinalizeProScores()
        })
        present(ac, animated: true)
    }

    private func performUnfinalizeProScores() {
        Task {
            do {
                try await SupabaseService.shared.unfinalizeProScores(tournamentId: event.id)
                await MainActor.run { self.loadRoster() }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Edit Member Handicap

    private func editHandicap(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let ac = UIAlertController(
            title: "Edit Handicap",
            message: "\(player.playerName) — current: \(player.displayHandicap)",
            preferredStyle: .alert)
        ac.addTextField { tf in
            tf.placeholder = "New handicap (e.g. 12 or -2)"
            tf.keyboardType = .decimalPad
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak ac] _ in
            guard let self else { return }
            let text = ac?.textFields?.first?.text ?? ""
            guard let hc = Double(text) else { self.showAlert("Enter a valid number."); return }
            self.performUpdateHandicap(player: player, handicap: hc, at: indexPath)
        })
        present(ac, animated: true)
    }

    private func performUpdateHandicap(player: PickAProPlayerRecord, handicap: Double, at indexPath: IndexPath) {
        Task {
            do {
                try await SupabaseService.shared.updateMemberHandicap(
                    tournamentId: event.id, playerId: player.id, handicap: handicap)
                await MainActor.run {
                    if let idx = self.roster.firstIndex(where: { $0.id == player.id }) {
                        self.roster[idx].handicap = handicap
                        self.tableView.reloadRows(at: [indexPath], with: .none)
                    }
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Card Reminder Notification
    // Local notification only — push notifications are not wired.
    // Scheduled 2 days before play_window_end at 10 am (device timezone).
    // Cancelled automatically if cards are already submitted.

    private func scheduleCardReminderIfNeeded() {
        guard !isOrganizer,
              event.assignmentLocked,
              let endStr = event.playWindowEnd else { return }

        let rounds = PickAProValidator.availableRounds(for: event.countingRounds ?? "sat")
        let needsCard = rounds.contains { r in
            r == 1 ? !(me?.cardSubmittedDay1 ?? false) : !(me?.cardSubmittedDay2 ?? false)
        }

        let center = UNUserNotificationCenter.current()
        if !needsCard {
            center.removePendingNotificationRequests(withIdentifiers: [reminderNotificationID])
            return
        }

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let endDate = f.date(from: endStr) else { return }

        var comps = Calendar.current.dateComponents([.year, .month, .day], from: endDate)
        comps.day = (comps.day ?? 0) - 2
        comps.hour   = 10
        comps.minute = 0

        guard let reminderDate = Calendar.current.date(from: comps),
              reminderDate > Date() else { return }

        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content      = UNMutableNotificationContent()
            content.title    = "Submit your Pick a Pro card"
            content.body     = "\(self.event.name) — play window closes in 2 days."
            content.sound    = .default
            let trigger  = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request  = UNNotificationRequest(
                identifier: self.reminderNotificationID, content: content, trigger: trigger)
            center.add(request)
        }
    }

    // MARK: - Helpers

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    private func showBanner(_ text: String) {
        let banner = UILabel()
        banner.text = text
        banner.textAlignment = .center
        banner.backgroundColor = UIColor.systemGray.withAlphaComponent(0.85)
        banner.textColor = .white
        banner.layer.cornerRadius = 8
        banner.clipsToBounds = true
        banner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            banner.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),
            banner.heightAnchor.constraint(equalToConstant: 36),
        ])
        UIView.animate(withDuration: 0.3, delay: 1.2, options: [], animations: { banner.alpha = 0 }) { _ in
            banner.removeFromSuperview()
        }
    }
}

// MARK: - CodeButtonsCell

private final class CodeButtonsCell: UITableViewCell {
    static let reuseID = "CodeButtonsCell"

    var onCopy:  (() -> Void)?
    var onShare: (() -> Void)?
    var onQR:    (() -> Void)?

    private let copyButton  = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private let qrButton    = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        for (btn, title, icon) in [
            (copyButton,  "Copy",    "doc.on.doc"),
            (shareButton, "Share",   "square.and.arrow.up"),
            (qrButton,    "QR",      "qrcode"),
        ] as [(UIButton, String, String)] {
            var cfg = UIButton.Configuration.tinted()
            cfg.title = title
            cfg.image = UIImage(systemName: icon)
            cfg.imagePadding = 4
            cfg.cornerStyle = .medium
            btn.configuration = cfg
            btn.translatesAutoresizingMaskIntoConstraints = false
        }

        copyButton.addTarget(self,  action: #selector(copyTapped),  for: .touchUpInside)
        shareButton.addTarget(self, action: #selector(shareTapped), for: .touchUpInside)
        qrButton.addTarget(self,    action: #selector(qrTapped),    for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [copyButton, shareButton, qrButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            stack.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func copyTapped()  { onCopy?() }
    @objc private func shareTapped() { onShare?() }
    @objc private func qrTapped()    { onQR?() }
}

// MARK: - MemberCell

private final class MemberCell: UITableViewCell {
    static let reuseID = "MemberCell"

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(with p: PickAProPlayerRecord, proName: String? = nil) {
        textLabel?.text = p.playerName
        var parts = [p.displayHandicap]
        if let c = p.homeCourseName { parts.append(c) }
        if let g = p.group          { parts.append("[\(g)]") }
        if let pn = proName         { parts.append(pn) }
        var cardBadges: [String] = []
        if p.cardSubmittedDay1 { cardBadges.append("D1 ✓") }
        if p.cardSubmittedDay2 { cardBadges.append("D2 ✓") }
        if !cardBadges.isEmpty { parts.append(cardBadges.joined(separator: " ")) }
        if p.hasPendingClaim   { parts.append("Claim pending") }
        detailTextLabel?.text = parts.joined(separator: "  ·  ")
        detailTextLabel?.textColor = p.hasPendingClaim ? .systemOrange : .secondaryLabel
    }
}

// MARK: - QRCodeViewController

private final class QRCodeViewController: UIViewController {

    private let url:      String
    private let codeText: String

    init(url: String, codeText: String) {
        self.url      = url
        self.codeText = codeText
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(closeTapped))
        title = "Scan to Join"

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.layer.magnificationFilter = .nearest
        imageView.image = generateQR()
        imageView.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = codeText
        label.font = UIFont.monospacedSystemFont(ofSize: 28, weight: .bold)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        let hint = UILabel()
        hint.text = "Scan to open the join screen"
        hint.font = .preferredFont(forTextStyle: .footnote)
        hint.textColor = .secondaryLabel
        hint.textAlignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [imageView, label, hint])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 280),
            imageView.heightAnchor.constraint(equalToConstant: 280),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
        ])
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func generateQR() -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(url.data(using: .utf8), forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = 280.0 / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
