import UIKit

final class PickAProLeaderboardViewController: UITableViewController {

    // MARK: - State

    private var event: ClubEventRecord
    private let isOrganizer: Bool

    private var roster:       [PickAProPlayerRecord]  = []
    private var pros:         [TournamentPro]          = []
    private var memberScores: [PickAProAllMemberScore] = []
    private var proScores:    [ProRoundScore]          = []
    private var isLoading     = false

    // Filter: for "both", nil = overall; 1 = round 1; 2 = round 2
    private var selectedRound: Int? = nil
    // nil = all groups
    private var selectedGroup: String? = nil

    private var displayedRows: [LeaderboardDisplayRow] = []

    // MARK: - Init

    init(event: ClubEventRecord, isOrganizer: Bool) {
        self.event      = event
        self.isOrganizer = isOrganizer
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Leaderboard"
        tableView.register(LeaderboardRowCell.self, forCellReuseIdentifier: LeaderboardRowCell.reuseID)
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: "empty")
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        if isOrganizer && event.status != "closed" {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "Close Event", style: .plain,
                target: self, action: #selector(closeEventTapped))
            navigationItem.rightBarButtonItem?.tintColor = .systemRed
        }
        loadData()
    }

    // MARK: - Load

    @objc private func handleRefresh() { loadData() }

    private func loadData() {
        guard !isLoading else {
            refreshControl?.endRefreshing()
            return
        }
        isLoading = true
        Task {
            async let eventFetch   = SupabaseService.shared.fetchPickAProEvent(id: event.id)
            async let rosterFetch  = SupabaseService.shared.fetchPickAProRoster(tournamentId: event.id)
            async let prosFetch    = SupabaseService.shared.fetchTournamentPros(tournamentId: event.id)
            async let mScoreFetch  = SupabaseService.shared.fetchPickAProAllMemberScores(tournamentId: event.id)
            async let pScoreFetch  = SupabaseService.shared.fetchAllProScores(tournamentId: event.id)
            do {
                let (e, r, p, ms, ps) = try await (eventFetch, rosterFetch, prosFetch, mScoreFetch, pScoreFetch)
                await MainActor.run {
                    self.event        = e
                    self.roster       = r
                    self.pros         = p
                    self.memberScores = ms
                    self.proScores    = ps
                    self.isLoading    = false
                    self.updateTitle()
                    self.updateCloseButton()
                    self.rebuildHeader()
                    self.recomputeRows()
                    self.tableView.reloadData()
                    self.refreshControl?.endRefreshing()
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.refreshControl?.endRefreshing()
                }
            }
        }
    }

    // MARK: - Compute rows

    private func recomputeRows() {
        let isBoth  = (event.countingRounds ?? "sat") == "both"
        let tourPars = event.tourPars ?? Array(repeating: 4, count: 18)

        var rows: [LeaderboardDisplayRow]

        if isBoth && selectedRound == nil {
            let combined = PickAProLeaderboardEngine.buildAllCombined(
                roster: roster, pros: pros,
                memberScores: memberScores, proScores: proScores, tourPars: tourPars)
            rows = PickAProLeaderboardEngine.rankCombined(combined)
        } else {
            let day = selectedRound ?? 1
            let entries = PickAProLeaderboardEngine.buildAllEntries(
                roster: roster, pros: pros, day: day,
                memberScores: memberScores, proScores: proScores, tourPars: tourPars)
            rows = PickAProLeaderboardEngine.rank(entries)
        }

        if event.status == "closed" {
            rows = PickAProLeaderboardEngine.applyClosedSort(rows)
        }
        if let grp = selectedGroup {
            rows = rows.filter { $0.group == grp }
        }
        displayedRows = rows
    }

    // MARK: - Header (segments)

    private func rebuildHeader() {
        let isBoth  = (event.countingRounds ?? "sat") == "both"
        let groups  = Array(Set(roster.compactMap { $0.group }.filter { !$0.isEmpty })).sorted()

        var controls: [UIView] = []

        if isBoth {
            let seg = UISegmentedControl(items: ["Overall", "Round 1", "Round 2"])
            seg.selectedSegmentIndex = selectedRound == nil ? 0 : selectedRound!
            seg.addTarget(self, action: #selector(roundSegmentChanged(_:)), for: .valueChanged)
            controls.append(seg)
        }

        if !groups.isEmpty {
            var items = ["All"] + groups
            let seg = UISegmentedControl(items: items)
            let idx = selectedGroup.flatMap { groups.firstIndex(of: $0).map { $0 + 1 } } ?? 0
            seg.selectedSegmentIndex = idx
            seg.addTarget(self, action: #selector(groupSegmentChanged(_:)), for: .valueChanged)
            controls.append(seg)
        }

        guard !controls.isEmpty else {
            tableView.tableHeaderView = nil
            return
        }

        let stack = UIStackView(arrangedSubviews: controls)
        stack.axis = .vertical
        stack.spacing = 8
        stack.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        stack.isLayoutMarginsRelativeArrangement = true

        let w = tableView.bounds.width > 0 ? tableView.bounds.width : UIScreen.main.bounds.width
        let h = stack.systemLayoutSizeFitting(
            CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        stack.frame = CGRect(x: 0, y: 0, width: w, height: h)
        tableView.tableHeaderView = stack
    }

    @objc private func roundSegmentChanged(_ seg: UISegmentedControl) {
        selectedRound = seg.selectedSegmentIndex == 0 ? nil : seg.selectedSegmentIndex
        recomputeRows()
        tableView.reloadData()
    }

    @objc private func groupSegmentChanged(_ seg: UISegmentedControl) {
        let groups = Array(Set(roster.compactMap { $0.group }.filter { !$0.isEmpty })).sorted()
        selectedGroup = seg.selectedSegmentIndex == 0 ? nil : groups[seg.selectedSegmentIndex - 1]
        recomputeRows()
        tableView.reloadData()
    }

    // MARK: - Title / button

    private func updateTitle() {
        title = event.status == "closed" ? "Leaderboard (FINAL)" : "Leaderboard"
    }

    private func updateCloseButton() {
        if event.status == "closed" {
            navigationItem.rightBarButtonItem = nil
        }
    }

    // MARK: - Close event

    @objc private func closeEventTapped() {
        let alert = UIAlertController(
            title: "Close Event?",
            message: "This marks the leaderboard FINAL and locks all score edits. This cannot be undone.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Close Event", style: .destructive) { [weak self] _ in
            self?.performClose()
        })
        present(alert, animated: true)
    }

    private func performClose() {
        Task {
            do {
                try await SupabaseService.shared.closePickAProTournament(tournamentId: event.id)
                await MainActor.run { self.loadData() }
            } catch {
                await MainActor.run {
                    let alert = UIAlertController(
                        title: "Close Failed", message: error.localizedDescription, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(displayedRows.count, 1)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard !displayedRows.isEmpty else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "empty", for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = isLoading ? "Loading…" : "No data yet"
            cfg.textProperties.color = .secondaryLabel
            cell.contentConfiguration = cfg
            cell.selectionStyle = .none
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: LeaderboardRowCell.reuseID, for: indexPath) as! LeaderboardRowCell
        cell.configure(row: displayedRows[indexPath.row], isEventClosed: event.status == "closed")
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard !displayedRows.isEmpty else { return nil }
        let complete = displayedRows.filter { $0.status == .complete }.count
        return "\(complete) of \(displayedRows.count) teams complete"
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !displayedRows.isEmpty else { return }
        let row = displayedRows[indexPath.row]
        guard !row.detailEntries.isEmpty else { return }
        let detail = PickAProLeaderboardDetailViewController(entries: row.detailEntries, event: event)
        navigationController?.pushViewController(detail, animated: true)
    }
}

// MARK: - LeaderboardRowCell

private final class LeaderboardRowCell: UITableViewCell {
    static let reuseID = "LBRow"

    private let nameLabel     = UILabel()
    private let subtitleLabel = UILabel()
    private let totalLabel    = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        nameLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        nameLabel.numberOfLines = 1
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.8
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        totalLabel.font = .systemFont(ofSize: 24, weight: .bold)
        totalLabel.textAlignment = .right
        totalLabel.setContentHuggingPriority(.required, for: .horizontal)
        totalLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        totalLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(nameLabel)
        contentView.addSubview(subtitleLabel)
        contentView.addSubview(totalLabel)

        NSLayoutConstraint.activate([
            totalLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            totalLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            totalLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),

            nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 11),
            nameLabel.trailingAnchor.constraint(equalTo: totalLabel.leadingAnchor, constant: -8),

            subtitleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            subtitleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            subtitleLabel.trailingAnchor.constraint(equalTo: totalLabel.leadingAnchor, constant: -8),
            subtitleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(row: LeaderboardDisplayRow, isEventClosed: Bool = false) {
        let teamName = row.proName.map { "\(row.playerName) & \($0)" } ?? row.playerName
        nameLabel.text = teamName

        switch row.status {
        case .complete:
            let mStr = row.memberTotal.map { "\($0)" } ?? "—"
            let pStr = row.proTotal.map    { "\($0)" } ?? "—"
            subtitleLabel.text      = "Member \(mStr) · Pro \(pStr)"
            subtitleLabel.textColor = .secondaryLabel
            totalLabel.text         = row.teamTotal.map { "\($0)" } ?? "—"
            totalLabel.textColor    = .label
        case .proPending:
            let mStr = row.memberTotal.map { "Member \($0)" } ?? ""
            subtitleLabel.text      = mStr.isEmpty ? "Pro not yet entered" : "\(mStr) · Pro not yet entered"
            subtitleLabel.textColor = .systemOrange
            totalLabel.text         = ""
        case .waitingOnMember:
            subtitleLabel.text      = isEventClosed ? "No card" : "Waiting on card"
            subtitleLabel.textColor = isEventClosed ? .systemRed : .tertiaryLabel
            totalLabel.text         = ""
        }
    }
}
