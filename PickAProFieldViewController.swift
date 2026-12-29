import UIKit

/// Organizer's tournament management screen — member roster, groups, join code.
/// Non-organizers see the same screen in read-only mode (management actions hidden).
final class PickAProFieldViewController: UITableViewController {

    // MARK: - State

    private var event: ClubEventRecord
    private var roster: [PickAProPlayerRecord] = []
    private var isLoading = false

    private var isOrganizer: Bool {
        event.organizerDeviceId == DeviceID.id
    }
    private var groupSummary: [(name: String, count: Int)] {
        PickAProValidator.groupSummary(from: roster)
    }

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case code, info, members, groups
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
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: "plain")
        tableView.register(MemberCell.self,        forCellReuseIdentifier: MemberCell.reuseID)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .action, target: self, action: #selector(shareTapped))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadRoster()
    }

    // MARK: - Load

    private func loadRoster() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                let rows = try await SupabaseService.shared.fetchPickAProRoster(tournamentId: event.id)
                await MainActor.run {
                    self.roster = rows
                    self.isLoading = false
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.isLoading = false }
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .code:    return 1
        case .info:    return infoRows.count
        case .members: return roster.count + (isOrganizer ? 1 : 0)  // +1 for Add row
        case .groups:  return groupSummary.isEmpty ? 1 : groupSummary.count
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .code:    return "Join Code"
        case .info:    return "Tournament"
        case .members: return "Members (\(roster.count)/\(event.maxEntries))"
        case .groups:  return "Groups"
        }
    }

    private var infoRows: [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if let te = event.tourEventName, !te.isEmpty  { rows.append(("Tour Event", te)) }
        if let tc = event.tourCourseName, !tc.isEmpty { rows.append(("Tour Course", tc)) }
        rows.append(("Counting", PickAProValidator.countingRoundsDisplay(event.countingRounds ?? "sat")))
        rows.append(("Status", statusDisplay(event.status)))
        return rows
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {

        case .code:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            cell.textLabel?.text = event.code
            cell.textLabel?.font = UIFont.monospacedSystemFont(ofSize: 28, weight: .bold)
            cell.textLabel?.textAlignment = .center
            cell.accessoryType = .none
            return cell

        case .info:
            let row = infoRows[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            cell.textLabel?.text = row.label
            cell.detailTextLabel?.text = row.value
            cell.selectionStyle = .none
            var cfg = UIListContentConfiguration.valueCell()
            cfg.text = row.label
            cfg.secondaryText = row.value
            cell.contentConfiguration = cfg
            return cell

        case .members:
            if indexPath.row == roster.count {
                // "Add Member" row (organizer only)
                let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
                cell.textLabel?.text = "Add Member by Hand…"
                cell.textLabel?.textColor = .systemBlue
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: MemberCell.reuseID, for: indexPath) as! MemberCell
            cell.configure(with: roster[indexPath.row])
            return cell

        case .groups:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            if groupSummary.isEmpty {
                cell.textLabel?.text = isOrganizer ? "No groups yet — assign members via member rows" : "No groups"
                cell.textLabel?.textColor = .secondaryLabel
                cell.selectionStyle = .none
            } else {
                let g = groupSummary[indexPath.row]
                cell.textLabel?.text = "\(g.name)  (\(g.count))"
                cell.selectionStyle = .none
            }
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .code:
            UIPasteboard.general.string = event.code
            showBanner("Code copied")
        case .members where indexPath.row == roster.count:
            addMemberByHand()
        case .members:
            if isOrganizer { memberActionSheet(for: roster[indexPath.row], at: indexPath) }
        default: break
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard isOrganizer,
              indexPath.section == Section.members.rawValue,
              indexPath.row < roster.count else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            self?.confirmRemove(at: indexPath)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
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
                    self.tableView.reloadSections([Section.members.rawValue], with: .automatic)
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    private func memberActionSheet(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let sheet = UIAlertController(title: player.playerName, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Change Group", style: .default) { [weak self] _ in
            self?.changeGroupSheet(for: player, at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Remove from Group", style: .default) { [weak self] _ in
            self?.setGroup(nil, for: player, at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Remove Member", style: .destructive) { [weak self] _ in
            self?.confirmRemove(at: indexPath)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
        }
        present(sheet, animated: true)
    }

    private func changeGroupSheet(for player: PickAProPlayerRecord, at indexPath: IndexPath) {
        let sheet = UIAlertController(title: "Assign to Group", message: nil, preferredStyle: .actionSheet)
        for g in groupSummary {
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
            let name = ac?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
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
                    self.tableView.reloadSections([Section.members.rawValue, Section.groups.rawValue], with: .automatic)
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Helpers

    private func statusDisplay(_ s: String) -> String {
        switch s {
        case "setup":    return "Setting Up"
        case "active":   return "Active"
        case "finished": return "Finished"
        default:         return s.capitalized
        }
    }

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
            banner.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            banner.heightAnchor.constraint(equalToConstant: 36),
        ])
        UIView.animate(withDuration: 0.3, delay: 1.2, options: [], animations: { banner.alpha = 0 }) { _ in banner.removeFromSuperview() }
    }
}

// MARK: - MemberCell

private final class MemberCell: UITableViewCell {
    static let reuseID = "MemberCell"

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(with p: PickAProPlayerRecord) {
        textLabel?.text = p.playerName
        var parts = [p.displayHandicap]
        if let c = p.homeCourseName { parts.append(c) }
        if let g = p.group          { parts.append("[\(g)]") }
        detailTextLabel?.text = parts.joined(separator: "  ·  ")
        detailTextLabel?.textColor = .secondaryLabel
    }
}

