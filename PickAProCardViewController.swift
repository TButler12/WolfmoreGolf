import UIKit

final class PickAProCardViewController: UITableViewController {

    // MARK: - State

    private let event:  ClubEventRecord
    private let player: PickAProPlayerRecord
    private let day:    Int   // 1 = Sat, 2 = Sun

    private var entries: [MemberHoleScore]  // 18 entries, .pending until entered
    private var isLoading = false

    private var pars:     [Int] { player.homeCoursePars ?? Array(repeating: 4,  count: 18) }
    private var hcs:      [Int] { player.homeCourseHcs  ?? Array(repeating: 10, count: 18) }
    private var memberHC: Int   { Int(player.handicap.rounded()) }

    var onCardSubmitted: (() -> Void)?

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case importRow, holes, submitRow
    }

    // MARK: - Init

    init(event: ClubEventRecord, player: PickAProPlayerRecord, day: Int) {
        self.event   = event
        self.player  = player
        self.day     = day
        self.entries = Array(repeating: .pending, count: 18)
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "My Card — Day \(day) (\(day == 1 ? "Sat" : "Sun"))"
        tableView.register(HoleScoreCell.self, forCellReuseIdentifier: HoleScoreCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "plain")
        loadExistingScores()
    }

    // MARK: - Load existing scores (organizer unlocked → member re-enters)

    private func loadExistingScores() {
        Task {
            guard let rows = try? await SupabaseService.shared.fetchPickAProMemberCard(
                playerId: player.id, tournamentId: event.id, day: day
            ), !rows.isEmpty else { return }
            await MainActor.run {
                for row in rows {
                    let i = row.holeNumber - 1
                    guard i >= 0 && i < 18 else { continue }
                    if row.pickUp {
                        self.entries[i] = .pickup
                    } else if let g = row.grossScore {
                        self.entries[i] = .gross(g)
                    }
                }
                self.tableView.reloadData()
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .importRow:  return 1
        case .holes:      return 18
        case .submitRow:  return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .importRow:  return nil
        case .holes:      return player.homeCourseName ?? "Home Course"
        case .submitRow:  return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == Section.holes.rawValue else { return nil }
        if let t = runningTotal() {
            return "Total: \(t) pts"
        }
        let filled = entries.filter { $0 != .pending }.count
        return "\(filled) of 18 holes entered"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {

        case .importRow:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "Import from Today's Round"
            cfg.textProperties.color = .systemBlue
            cell.contentConfiguration = cfg
            cell.selectionStyle = .default
            return cell

        case .holes:
            let cell = tableView.dequeueReusableCell(withIdentifier: HoleScoreCell.reuseID, for: indexPath) as! HoleScoreCell
            let i = indexPath.row
            let par    = pars.count > i ? pars[i]  : 4
            let hcRank = hcs.count  > i ? hcs[i]   : i + 1
            let pts    = PickAProScoringEngine.memberHolePoints(
                entries[i], par: par, memberHC: memberHC, holeHCRank: hcRank)
            cell.configure(holeNumber: i + 1, par: par, score: entries[i], points: pts)
            return cell

        case .submitRow:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            let complete = PickAProValidator.isCardComplete(entries)
            var cfg = cell.defaultContentConfiguration()
            cfg.text = "Submit Card"
            cfg.textProperties.color = complete ? .systemBlue : .secondaryLabel
            cell.contentConfiguration = cfg
            cell.selectionStyle = complete ? .default : .none
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .importRow:
            importFromLocalRound()
        case .holes:
            showScorePicker(for: indexPath.row, at: indexPath)
        case .submitRow:
            if PickAProValidator.isCardComplete(entries) { confirmSubmit() }
        }
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        indexPath.section == Section.holes.rawValue ? 48 : UITableView.automaticDimension
    }

    // MARK: - Score picker

    private func showScorePicker(for holeIndex: Int, at indexPath: IndexPath) {
        let par   = pars.count > holeIndex ? pars[holeIndex] : 4
        let sheet = UIAlertController(
            title: "Hole \(holeIndex + 1) — Par \(par)",
            message: nil,
            preferredStyle: .actionSheet
        )
        for score in 1...12 {
            let isCurrent: Bool
            if case .gross(let g) = entries[holeIndex] { isCurrent = g == score } else { isCurrent = false }
            let title = isCurrent ? "✓ \(score)" : "\(score)"
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.setEntry(.gross(score), at: holeIndex)
            })
        }
        let isPickup = entries[holeIndex] == .pickup
        sheet.addAction(UIAlertAction(
            title: isPickup ? "✓ Pickup (0 pts)" : "Pickup (0 pts)",
            style: .default) { [weak self] _ in
            self?.setEntry(.pickup, at: holeIndex)
        })
        if entries[holeIndex] != .pending {
            sheet.addAction(UIAlertAction(title: "Clear", style: .destructive) { [weak self] _ in
                self?.setEntry(.pending, at: holeIndex)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let cell = tableView.cellForRow(at: indexPath) {
            sheet.popoverPresentationController?.sourceView = cell
        }
        present(sheet, animated: true)
    }

    private func setEntry(_ score: MemberHoleScore, at index: Int) {
        entries[index] = score
        tableView.reloadSections(IndexSet(integer: Section.holes.rawValue), with: .none)
        tableView.reloadRows(at: [IndexPath(row: 0, section: Section.submitRow.rawValue)], with: .none)
    }

    // MARK: - Import

    private func importFromLocalRound() {
        guard let game = GameManager.shared.localGameData,
              !game.scores.isEmpty else {
            showAlert("No local round found. Play a round first, then come back to import.")
            return
        }
        let raw      = game.scores[0]
        let imported = PickAProValidator.importLocalRound(raw)
        let filled   = imported.filter { $0 != .pending }.count
        guard filled > 0 else {
            showAlert("No scores found in your most recent round.")
            return
        }
        let ac = UIAlertController(
            title: "Import \(filled) score\(filled == 1 ? "" : "s")?",
            message: "Scores from your most recent local round will fill in this card. You can still edit any hole before submitting.",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Import", style: .default) { [weak self] _ in
            guard let self else { return }
            self.entries = imported
            self.tableView.reloadData()
        })
        present(ac, animated: true)
    }

    // MARK: - Submit

    private func confirmSubmit() {
        let total    = runningTotal() ?? 0
        let dayLabel = day == 1 ? "Saturday" : "Sunday"
        let ac = UIAlertController(
            title: "Submit card?",
            message: "Your \(dayLabel) card (\(total) pts) will be locked. Ask the organizer to unlock it if you need to make changes.",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Submit", style: .default) { [weak self] _ in
            self?.performSubmit()
        })
        present(ac, animated: true)
    }

    private func performSubmit() {
        isLoading = true
        let submissions = buildSubmissions()
        Task {
            do {
                try await SupabaseService.shared.submitPickAProCard(
                    tournamentId: event.id,
                    playerId: player.id,
                    day: day,
                    scores: submissions
                )
                await MainActor.run {
                    self.isLoading = false
                    self.onCardSubmitted?()
                    self.navigationController?.popViewController(animated: true)
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.showAlert(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Helpers

    private func runningTotal() -> Int? {
        let pointsList: [Int?] = (0..<18).map { i in
            let par    = pars.count > i ? pars[i]  : 4
            let hcRank = hcs.count  > i ? hcs[i]   : i + 1
            return PickAProScoringEngine.memberHolePoints(
                entries[i], par: par, memberHC: memberHC, holeHCRank: hcRank)
        }
        return PickAProScoringEngine.roundTotal(pointsList)
    }

    private func buildSubmissions() -> [PickAProScoreSubmission] {
        (0..<18).map { i in
            let par    = pars.count > i ? pars[i]  : 4
            let hcRank = hcs.count  > i ? hcs[i]   : i + 1
            let pts    = PickAProScoringEngine.memberHolePoints(
                entries[i], par: par, memberHC: memberHC, holeHCRank: hcRank) ?? 0
            let gross: Int?
            let pickUp: Bool
            switch entries[i] {
            case .gross(let g): gross = g;    pickUp = false
            case .pickup:       gross = nil;  pickUp = true
            case .pending:      gross = nil;  pickUp = false
            }
            return PickAProScoreSubmission(
                holeNumber: i + 1,
                grossScore: gross,
                pickUp: pickUp,
                points: pts
            )
        }
    }

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
}

// MARK: - HoleScoreCell

private final class HoleScoreCell: UITableViewCell {
    static let reuseID = "HoleScoreCell"

    private let holeLabel  = UILabel()
    private let scoreLabel = UILabel()
    private let ptsLabel   = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default

        holeLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        holeLabel.setContentHuggingPriority(.required, for: .horizontal)

        scoreLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        scoreLabel.textAlignment = .center

        ptsLabel.font = .systemFont(ofSize: 13)
        ptsLabel.textColor = .secondaryLabel
        ptsLabel.textAlignment = .right
        ptsLabel.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [holeLabel, scoreLabel, ptsLabel])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(holeNumber: Int, par: Int, score: MemberHoleScore, points: Int?) {
        holeLabel.text = "H\(holeNumber)  P\(par)"
        switch score {
        case .pending:
            scoreLabel.text = "—"
            scoreLabel.textColor = .tertiaryLabel
        case .pickup:
            scoreLabel.text = "Pickup"
            scoreLabel.textColor = .secondaryLabel
        case .gross(let g):
            scoreLabel.text = "\(g)"
            scoreLabel.textColor = .label
        }
        if let p = points {
            ptsLabel.text = "\(p) pt\(p == 1 ? "" : "s")"
            ptsLabel.textColor = p > 0 ? .systemGreen : .secondaryLabel
        } else {
            ptsLabel.text = "—"
            ptsLabel.textColor = .tertiaryLabel
        }
    }
}
