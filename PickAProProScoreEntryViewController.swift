import UIKit

final class PickAProProScoreEntryViewController: UITableViewController {

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case front, back, options, saveButton
    }

    // MARK: - State

    private let event: ClubEventRecord
    private let pro: TournamentPro
    private let day: Int
    private let membersAssigned: [PickAProPlayerRecord]
    private let tourPars: [Int]

    private var scores: [Int?] = Array(repeating: nil, count: 18)
    private var officialTotal: String = ""
    private var withdrewAfterHole: Int?
    private var isSaving = false

    var onScoresSaved: (() -> Void)?

    // MARK: - Init

    init(event: ClubEventRecord, pro: TournamentPro, day: Int, membersAssigned: [PickAProPlayerRecord]) {
        self.event = event
        self.pro = pro
        self.day = day
        self.membersAssigned = membersAssigned
        let pars = event.tourPars ?? []
        tourPars = pars.count == 18 ? pars : Array(repeating: 4, count: 18)
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let multiRound = PickAProValidator.availableRounds(for: event.countingRounds ?? "sat").count > 1
        let suffix = multiRound ? (day == 1 ? " — Round 1" : " — Round 2") : ""
        title = "\(pro.name)\(suffix)"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "hole")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "plain")
        tableView.keyboardDismissMode = .onDrag
        withdrewAfterHole = pro.withdrewAfterHole
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.5
        tableView.addGestureRecognizer(lp)
        loadExistingScores()
    }

    // MARK: - Load

    private func loadExistingScores() {
        Task {
            guard let fetched = try? await SupabaseService.shared.fetchProRoundScores(
                tournamentId: event.id, proId: pro.id, day: day
            ) else { return }
            await MainActor.run {
                for s in fetched where s.holeNumber >= 1 && s.holeNumber <= 18 {
                    self.scores[s.holeNumber - 1] = s.grossScore
                }
                self.tableView.reloadData()
            }
        }
    }

    // MARK: - Helpers

    private func holeIndex(for indexPath: IndexPath) -> Int {
        indexPath.section == Section.front.rawValue ? indexPath.row : indexPath.row + 9
    }

    private func isWDHole(_ holeNum: Int) -> Bool {
        withdrewAfterHole.map { holeNum > $0 } ?? false
    }

    private func nineStats(section: Section) -> (gross: Int, pts: Int, count: Int) {
        let range = section == .front ? 0..<9 : 9..<18
        var gross = 0, pts = 0, count = 0
        for i in range {
            let par = tourPars[i]
            let holeNum = i + 1
            if let g = scores[i] {
                gross += g
                pts += PickAProScoringEngine.proHolePoints(.gross(g), par: par) ?? 0
                count += 1
            } else if isWDHole(holeNum) {
                gross += par
                pts += PickAProScoringEngine.proHolePoints(.withdrawn, par: par) ?? 0
                count += 1
            }
        }
        return (gross, pts, count)
    }

    private var canSave: Bool {
        guard !isSaving else { return false }
        if let wd = withdrewAfterHole, wd > 0 {
            return (0..<min(wd, 18)).allSatisfy { scores[$0] != nil }
        }
        return !scores.contains(nil)
    }

    private func buildSubmissions() -> [ProScoreSubmission] {
        let filled = PickAProValidator.proScoresWithWD(
            scores: scores, withdrawnAfterHole: withdrewAfterHole, pars: tourPars)
        return filled.enumerated().compactMap { i, s in
            guard let g = s else { return nil }
            return ProScoreSubmission(holeNumber: i + 1, grossScore: g)
        }
    }

    private var mismatchWarning: String? {
        guard let total = Int(officialTotal), total > 0 else { return nil }
        let filled = PickAProValidator.proScoresWithWD(
            scores: scores, withdrawnAfterHole: withdrewAfterHole, pars: tourPars)
        guard PickAProValidator.hasProRoundTotalMismatch(scores: filled, officialTotal: total) else { return nil }
        let entered = filled.compactMap { $0 }.reduce(0, +)
        return "⚠ Entered scores total \(entered), not \(total)"
    }

    private func scoreName(gross: Int, par: Int) -> String {
        let rel = gross - par
        if rel <= -3 { return "Albatross" }
        switch rel {
        case -2: return "Eagle"
        case -1: return "Birdie"
        case  0: return "Par"
        case  1: return "Bogey"
        case  2: return "Double"
        default: return "+\(rel)"
        }
    }

    private func scoreColor(gross: Int, par: Int) -> UIColor {
        let rel = gross - par
        if rel < 0 { return .systemGreen }
        if rel > 0 { return .systemRed }
        return .label
    }

    // MARK: - Save

    private func saveTapped() {
        guard canSave else { return }
        let submissions = buildSubmissions()
        isSaving = true
        tableView.reloadData()
        Task {
            do {
                try await SupabaseService.shared.upsertProRoundScores(
                    tournamentId: event.id,
                    proId: pro.id,
                    day: day,
                    scores: submissions,
                    withdrewAfterHole: withdrewAfterHole
                )
                await MainActor.run {
                    self.isSaving = false
                    self.onScoresSaved?()
                    self.navigationController?.popViewController(animated: true)
                }
            } catch {
                await MainActor.run {
                    self.isSaving = false
                    self.tableView.reloadData()
                    let alert = UIAlertController(
                        title: "Save Failed",
                        message: error.localizedDescription,
                        preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
            }
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .front, .back:  return 9
        case .options:       return 2
        case .saveButton:    return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .front:           return "Front Nine"
        case .back:            return "Back Nine"
        case .options, .saveButton: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .front:
            let s = nineStats(section: .front)
            return s.count == 0 ? nil : "Front: Gross \(s.gross)  ·  \(s.pts) pts"
        case .back:
            let s = nineStats(section: .back)
            return s.count == 0 ? nil : "Back: Gross \(s.gross)  ·  \(s.pts) pts"
        case .options:
            return mismatchWarning
        case .saveButton:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {
        case .front, .back:  return holeCell(at: indexPath)
        case .options:       return optionsCell(at: indexPath)
        case .saveButton:    return saveCell(at: indexPath)
        }
    }

    // MARK: - Cell builders

    private func holeCell(at indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "hole", for: indexPath)
        let i = holeIndex(for: indexPath)
        let holeNum = i + 1
        let par = tourPars[i]
        let wd = isWDHole(holeNum)

        var cfg = UIListContentConfiguration.valueCell()
        cfg.text = "Hole \(holeNum)   Par \(par)"

        if wd {
            cfg.secondaryText = "WD  (par used)"
            cfg.textProperties.color = .secondaryLabel
            cfg.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .none
        } else if let g = scores[i] {
            let pts = PickAProScoringEngine.proHolePoints(.gross(g), par: par) ?? 0
            let name = scoreName(gross: g, par: par)
            cfg.secondaryText = "\(g)  \(name)  \(pts)pt\(pts == 1 ? "" : "s")"
            cfg.secondaryTextProperties.color = scoreColor(gross: g, par: par)
            cell.selectionStyle = .default
        } else {
            cfg.secondaryText = "—"
            cfg.secondaryTextProperties.color = .secondaryLabel
            cell.selectionStyle = .default
        }

        cell.contentConfiguration = cfg
        cell.accessoryType = .none
        return cell
    }

    private func optionsCell(at indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
        var cfg = UIListContentConfiguration.valueCell()
        if indexPath.row == 0 {
            cfg.text = "Official Total"
            cfg.secondaryText = officialTotal.isEmpty ? "Optional" : officialTotal
            cfg.secondaryTextProperties.color = officialTotal.isEmpty ? .secondaryLabel : .label
        } else {
            cfg.text = "Withdrew After Hole"
            if let wd = withdrewAfterHole {
                cfg.secondaryText = "\(wd)"
                cfg.secondaryTextProperties.color = .label
            } else {
                cfg.secondaryText = "None"
                cfg.secondaryTextProperties.color = .secondaryLabel
            }
        }
        cell.contentConfiguration = cfg
        cell.selectionStyle = .default
        cell.accessoryType = .none
        return cell
    }

    private func saveCell(at indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
        var cfg = UIListContentConfiguration.cell()
        cfg.text = isSaving ? "Saving…" : "Save Scores"
        cfg.textProperties.alignment = .center
        cfg.textProperties.color = canSave ? .systemBlue : .secondaryLabel
        cell.contentConfiguration = cfg
        cell.selectionStyle = canSave ? .default : .none
        return cell
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .front, .back:
            let i = holeIndex(for: indexPath)
            guard !isWDHole(i + 1) else { return }
            scores[i] = PickAProValidator.cycleProScore(scores[i], par: tourPars[i])
            tableView.reloadSections(
                IndexSet([indexPath.section, Section.options.rawValue, Section.saveButton.rawValue]),
                with: .none)
        case .options:
            indexPath.row == 0 ? promptOfficialTotal() : promptWD()
        case .saveButton:
            saveTapped()
        }
    }

    // MARK: - Prompts

    private func promptOfficialTotal() {
        let alert = UIAlertController(
            title: "Official Round Total",
            message: "Enter the total gross from the official scorecard.",
            preferredStyle: .alert)
        alert.addTextField { [weak self] tf in
            tf.keyboardType = .numberPad
            tf.text = self?.officialTotal
            tf.placeholder = "e.g. 68"
        }
        alert.addAction(UIAlertAction(title: "Clear", style: .destructive) { [weak self] _ in
            self?.officialTotal = ""
            self?.tableView.reloadSections(IndexSet(integer: Section.options.rawValue), with: .none)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.officialTotal = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            self?.tableView.reloadSections(IndexSet(integer: Section.options.rawValue), with: .none)
        })
        present(alert, animated: true)
    }

    private func promptWD() {
        let sheet = UIAlertController(title: "Withdrew After Hole", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "No Withdrawal", style: .destructive) { [weak self] _ in
            self?.withdrewAfterHole = nil
            self?.tableView.reloadData()
        })
        for hole in 1...18 {
            sheet.addAction(UIAlertAction(title: "After Hole \(hole)", style: .default) { [weak self] _ in
                self?.withdrewAfterHole = hole
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    // MARK: - Long press (type score)

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point) else { return }
        let sec = Section(rawValue: indexPath.section)
        guard sec == .front || sec == .back else { return }
        let i = holeIndex(for: indexPath)
        guard !isWDHole(i + 1) else { return }
        let par = tourPars[i]

        let alert = UIAlertController(
            title: "Hole \(i + 1)  (Par \(par))",
            message: "Enter gross score:",
            preferredStyle: .alert)
        alert.addTextField { tf in
            tf.keyboardType = .numberPad
            tf.placeholder = "\(par)"
            if let existing = self.scores[i] { tf.text = "\(existing)" }
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            guard let self else { return }
            if let text = alert.textFields?.first?.text, let g = Int(text), g > 0 {
                self.scores[i] = g
                self.tableView.reloadSections(
                    IndexSet([indexPath.section, Section.options.rawValue, Section.saveButton.rawValue]),
                    with: .none)
            }
        })
        present(alert, animated: true)
    }
}
