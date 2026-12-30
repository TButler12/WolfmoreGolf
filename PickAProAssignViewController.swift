import UIKit

final class PickAProAssignViewController: UITableViewController {

    // MARK: - State

    private var event: ClubEventRecord
    private var members: [PickAProPlayerRecord] = []
    private var pros: [TournamentPro] = []
    private var assignments: [UUID: UUID?] = [:]  // playerId → proId (nil = cleared)
    private var isLoading = false

    var onEventUpdated: ((ClubEventRecord) -> Void)?

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case members, actions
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
        title = "Assign Pros"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadData()
    }

    // MARK: - Load

    private func loadData() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            async let membersResult = SupabaseService.shared.fetchPickAProRoster(tournamentId: event.id)
            async let prosResult    = SupabaseService.shared.fetchTournamentPros(tournamentId: event.id)
            async let eventResult   = SupabaseService.shared.fetchPickAProEvent(id: event.id)
            do {
                let (newMembers, newPros, updatedEvent) = try await (membersResult, prosResult, eventResult)
                await MainActor.run {
                    self.members = newMembers
                    self.pros    = newPros
                    self.event   = updatedEvent
                    for m in newMembers { self.assignments[m.id] = m.proId }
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
        case .members: return max(members.count, 1)
        case .actions: return 2
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .members: return "Members"
        case .actions: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == Section.actions.rawValue else { return nil }
        return event.assignmentLocked
            ? "Assignments are locked — members can see their pro. Unlock to reassign."
            : "Lock assignments when pros are finalised. Members see their pro once locked."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        switch Section(rawValue: indexPath.section)! {
        case .members:
            if members.isEmpty {
                var cfg = cell.defaultContentConfiguration()
                cfg.text = "No members yet"
                cfg.textProperties.color = .secondaryLabel
                cell.contentConfiguration = cfg
                cell.selectionStyle = .none
            } else {
                let member = members[indexPath.row]
                let assignedProId: UUID? = assignments[member.id] ?? nil
                let proName = assignedProId.flatMap { id in pros.first { $0.id == id }?.name } ?? "—"
                var cfg = UIListContentConfiguration.valueCell()
                cfg.text = member.playerName
                cfg.secondaryText = proName
                cell.contentConfiguration = cfg
                cell.selectionStyle = pros.isEmpty ? .none : .default
            }
            cell.accessoryType = .none

        case .actions:
            var cfg = cell.defaultContentConfiguration()
            if indexPath.row == 0 {
                cfg.text = "Random Draw"
                cfg.textProperties.color = pros.isEmpty ? .secondaryLabel : .systemBlue
                cell.selectionStyle = pros.isEmpty ? .none : .default
            } else {
                let isLocked = event.assignmentLocked
                cfg.text = isLocked ? "Unlock Assignments" : "Lock Assignments"
                let hasAny = assignments.values.contains { $0 != nil }
                cfg.textProperties.color = (hasAny || isLocked) ? .systemBlue : .secondaryLabel
                cell.selectionStyle = (hasAny || isLocked) ? .default : .none
            }
            cell.contentConfiguration = cfg
            cell.accessoryType = .none
        }
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .members where !members.isEmpty && !pros.isEmpty:
            showProPicker(for: members[indexPath.row], at: indexPath)
        case .actions where indexPath.row == 0:
            if !pros.isEmpty { performRandomDraw() }
        case .actions where indexPath.row == 1:
            let hasAny = assignments.values.contains { $0 != nil }
            if hasAny || event.assignmentLocked { confirmToggleLock() }
        default: break
        }
    }

    // MARK: - Pro Picker

    private func showProPicker(for member: PickAProPlayerRecord, at indexPath: IndexPath) {
        let sheet = UIAlertController(title: member.playerName, message: "Assign a pro", preferredStyle: .actionSheet)
        for pro in pros {
            let isAssigned = (assignments[member.id] ?? nil) == pro.id
            let title = isAssigned ? "✓ \(pro.name)" : pro.name
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.persistAssignment(proId: pro.id, for: member)
            })
        }
        if (assignments[member.id] ?? nil) != nil {
            sheet.addAction(UIAlertAction(title: "Remove Assignment", style: .destructive) { [weak self] _ in
                self?.persistAssignment(proId: nil, for: member)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
        }
        present(sheet, animated: true)
    }

    private func persistAssignment(proId: UUID?, for member: PickAProPlayerRecord) {
        assignments[member.id] = proId
        tableView.reloadData()
        Task {
            do {
                try await SupabaseService.shared.saveAssignments(
                    tournamentId: event.id,
                    assignments: [member.id: proId])
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Random Draw

    private func performRandomDraw() {
        let existing = assignments.compactMapValues { $0 }
        let draw = PickAProValidator.randomDraw(members: members, pros: pros, existingAssignments: existing)
        assignments = draw.mapValues { Optional($0) }
        tableView.reloadData()
        Task {
            do {
                try await SupabaseService.shared.saveAssignments(
                    tournamentId: event.id,
                    assignments: draw.mapValues { Optional($0) })
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Lock / Unlock

    private func confirmToggleLock() {
        let willLock = !event.assignmentLocked
        let title   = willLock ? "Lock Assignments?" : "Unlock Assignments?"
        let message = willLock
            ? "Members will see their assigned pro the next time they open the app. You can still unlock and reassign before the first counting round."
            : "Assignments will be hidden from members until you lock again."
        let actionTitle = willLock ? "Lock" : "Unlock"
        let ac = UIAlertController(title: title, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: actionTitle, style: .default) { [weak self] _ in
            self?.performToggleLock(lock: willLock)
        })
        present(ac, animated: true)
    }

    private func performToggleLock(lock: Bool) {
        Task {
            do {
                if lock {
                    try await SupabaseService.shared.lockAssignments(tournamentId: event.id)
                } else {
                    try await SupabaseService.shared.unlockAssignments(tournamentId: event.id)
                }
                let updated = try await SupabaseService.shared.fetchPickAProEvent(id: event.id)
                await MainActor.run {
                    self.event = updated
                    self.onEventUpdated?(updated)
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.showAlert(error.localizedDescription) }
            }
        }
    }

    // MARK: - Helpers

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
}
