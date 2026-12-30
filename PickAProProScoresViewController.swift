import UIKit

/// Organizer screen: list of assigned pros with per-round entry status.
/// One section per counting round. Tap a row to enter/edit scores.
final class PickAProProScoresViewController: UITableViewController {

    // MARK: - State

    private let event:  ClubEventRecord
    private let roster: [PickAProPlayerRecord]
    private var pros:   [TournamentPro]
    private var allScores: [ProRoundScore] = []
    private var isLoading = false

    private var assignedPros: [TournamentPro] {
        let ids = Set(roster.compactMap { $0.proId })
        return pros.filter { ids.contains($0.id) }.sorted { $0.name < $1.name }
    }

    private var rounds: [Int] {
        PickAProValidator.availableRounds(for: event.countingRounds ?? "sat")
    }

    // MARK: - Init

    init(event: ClubEventRecord, roster: [PickAProPlayerRecord], pros: [TournamentPro]) {
        self.event  = event
        self.roster = roster
        self.pros   = pros
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Pro Scores"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "plain")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadScores()
    }

    // MARK: - Load

    private func loadScores() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            do {
                let scores = try await SupabaseService.shared.fetchAllProScores(tournamentId: event.id)
                async let prosRefresh = SupabaseService.shared.fetchTournamentPros(tournamentId: event.id)
                let updatedPros = try await prosRefresh
                await MainActor.run {
                    self.allScores = scores
                    self.pros      = updatedPros
                    self.isLoading = false
                    self.tableView.reloadData()
                }
            } catch {
                await MainActor.run { self.isLoading = false }
            }
        }
    }

    private func isEntered(proId: UUID, day: Int) -> Bool {
        allScores.contains { $0.proId == proId && $0.day == day }
    }

    private func enteredCount(proId: UUID, day: Int) -> Int {
        allScores.filter { $0.proId == proId && $0.day == day }.count
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { rounds.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(assignedPros.count, 1)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        let r = rounds[section]
        if rounds.count == 1 {
            return event.tourCourseName ?? "Tour Course"
        }
        return r == 1 ? "Round 1 — Saturday" : "Round 2 — Sunday"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
        guard !assignedPros.isEmpty else {
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "No pros assigned yet"
            cfg.textProperties.color = .secondaryLabel
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell
        }
        let pro = assignedPros[indexPath.row]
        let day = rounds[indexPath.section]
        let members = PickAProValidator.memberNamesForPro(pro.id, in: roster)
        let memberStr = members.isEmpty ? "—" : members.joined(separator: ", ")
        let count = enteredCount(proId: pro.id, day: day)
        let status = count == 18 ? "Entered" : count > 0 ? "\(count)/18 holes" : "Not entered"
        var cfg = UIListContentConfiguration.valueCell()
        cfg.text = "\(pro.name)  →  \(memberStr)"
        cfg.secondaryText = status
        cfg.secondaryTextProperties.color = count == 18 ? .systemGreen : .secondaryLabel
        cell.contentConfiguration = cfg
        cell.accessoryType = .disclosureIndicator
        cell.selectionStyle = .default
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !assignedPros.isEmpty else { return }
        let pro = assignedPros[indexPath.row]
        let day = rounds[indexPath.section]
        let members = roster.filter { $0.proId == pro.id }
        let entryVC = PickAProProScoreEntryViewController(
            event: event, pro: pro, day: day, membersAssigned: members)
        entryVC.onScoresSaved = { [weak self] in self?.loadScores() }
        navigationController?.pushViewController(entryVC, animated: true)
    }
}
