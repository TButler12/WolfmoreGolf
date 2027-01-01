import UIKit

/// Shown when a member enters a valid Pick a Pro code after pros have been locked.
/// Lets the member identify themselves in the roster and request organizer approval.
/// On approval, `player_device_id` is updated to this device; all prior data is preserved.
final class PickAProClaimViewController: UITableViewController {

    private let event: ClubEventRecord
    private var roster: [PickAProPlayerRecord] = []
    private var isLoading = false
    private var pollTimer: Timer?

    // Snapshot of whose claim we submitted this session (persists across polls).
    private var submittedClaimPlayerId: UUID?

    init(event: ClubEventRecord) {
        self.event = event
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Claim Your Spot"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "info")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh, target: self, action: #selector(refreshTapped))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadRoster()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Load

    @objc private func refreshTapped() { loadRoster() }

    private func loadRoster() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                let players = try await SupabaseService.shared.fetchPickAProRoster(tournamentId: event.id)
                await MainActor.run {
                    self.isLoading = false
                    self.roster = players
                    self.tableView.reloadData()
                    self.checkForApproval(in: players)
                    self.schedulePollIfNeeded(players)
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.showAlert(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Approval check and polling

    private func checkForApproval(in players: [PickAProPlayerRecord]) {
        guard players.contains(where: { $0.playerDeviceId == DeviceID.id }) else { return }
        // This device is now linked — navigate to the field VC, replacing this VC in the stack.
        let fieldVC = PickAProFieldViewController(event: event)
        var stack = navigationController?.viewControllers ?? []
        if let idx = stack.lastIndex(where: { $0 is PickAProClaimViewController }) {
            stack[idx] = fieldVC
            navigationController?.setViewControllers(stack, animated: true)
        }
    }

    private func schedulePollIfNeeded(_ players: [PickAProPlayerRecord]) {
        // Poll only while a claim from this device is pending (not yet approved/denied).
        let hasPendingClaim = players.contains(where: { $0.claimPendingDeviceId == DeviceID.id })
        if hasPendingClaim, pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                self?.loadRoster()
            }
        } else if !hasPendingClaim {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    // MARK: - Row states

    private enum RowState {
        case mine          // already linked to this device
        case pendingMine   // this device's claim is awaiting approval
        case pendingOther  // a different device's claim is pending
        case available     // no device linked, no pending claim
    }

    private func rowState(for player: PickAProPlayerRecord) -> RowState {
        if player.playerDeviceId == DeviceID.id          { return .mine }
        if player.claimPendingDeviceId == DeviceID.id    { return .pendingMine }
        if player.claimPendingDeviceId != nil            { return .pendingOther }
        return .available
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : max(roster.count, 1)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 1 ? "Roster" : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1, !roster.isEmpty else { return nil }
        let hasPending = roster.contains(where: { $0.claimPendingDeviceId == DeviceID.id })
        return hasPending
            ? "Your request has been sent. The organizer needs to approve it from their device."
            : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "info", for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "Pros have been assigned — code joins are closed."
            cfg.secondaryText = isLoading
                ? "Loading roster…"
                : "If the organiser added you by hand (or you switched phones), tap your name to request access."
            cfg.textProperties.color = .secondaryLabel
            cfg.textProperties.numberOfLines = 0
            cfg.secondaryTextProperties.numberOfLines = 0
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell
        }

        if roster.isEmpty {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = isLoading ? "Loading…" : "No members in this tournament."
            cfg.textProperties.color = .secondaryLabel
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell
        }

        let player = roster[indexPath.row]
        let state  = rowState(for: player)
        let cell   = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var cfg    = cell.defaultContentConfiguration()
        cfg.text   = player.playerName

        var detail = [player.displayHandicap]
        if let hc = player.homeCourseName { detail.append(hc) }

        switch state {
        case .mine:
            detail.append("This is you ✓")
            cfg.secondaryText = detail.joined(separator: "  ·  ")
            cfg.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .none
            cell.accessoryType = .checkmark
        case .pendingMine:
            detail.append("Awaiting approval…")
            cfg.secondaryText = detail.joined(separator: "  ·  ")
            cfg.secondaryTextProperties.color = .systemOrange
            cell.selectionStyle = .none
            cell.accessoryType = .none
        case .pendingOther:
            detail.append("Claim pending")
            cfg.textProperties.color = .tertiaryLabel
            cfg.secondaryText = detail.joined(separator: "  ·  ")
            cfg.secondaryTextProperties.color = .tertiaryLabel
            cell.selectionStyle = .none
            cell.accessoryType = .none
        case .available:
            cfg.secondaryText = detail.joined(separator: "  ·  ")
            cfg.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
        }

        cell.contentConfiguration = cfg
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1, !roster.isEmpty else { return }
        let player = roster[indexPath.row]
        guard rowState(for: player) == .available else { return }
        confirmClaim(for: player)
    }

    // MARK: - Claim actions

    private func confirmClaim(for player: PickAProPlayerRecord) {
        var lines = [player.playerName, player.displayHandicap]
        if let hc = player.homeCourseName { lines.append(hc) }
        lines.append("")
        lines.append("This sends a request to the organiser to link this phone to \(player.playerName)'s entry.")
        let ac = UIAlertController(
            title: "Is this you?",
            message: lines.joined(separator: "\n"),
            preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Request Access", style: .default) { [weak self] _ in
            self?.submitClaim(for: player)
        })
        present(ac, animated: true)
    }

    private func submitClaim(for player: PickAProPlayerRecord) {
        let spinner = UIAlertController(title: nil, message: "Sending request…", preferredStyle: .alert)
        present(spinner, animated: true)
        Task {
            do {
                _ = try await SupabaseService.shared.submitPickAProClaim(
                    tournamentId: event.id, playerId: player.id)
                await MainActor.run {
                    self.submittedClaimPlayerId = player.id
                    spinner.dismiss(animated: true) { self.loadRoster() }
                }
            } catch {
                await MainActor.run {
                    spinner.dismiss(animated: false) { self.showAlert(error.localizedDescription) }
                }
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
