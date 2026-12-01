import UIKit

final class RemoteBestBallSetupViewController: UIViewController {

    // MARK: - Config & callback

    struct PlayerInfo {
        let slot:     Int
        let name:     String
        let courseHc: Int
        let uuid:     UUID?
    }

    struct Config {
        let activePlayers: [PlayerInfo]
        let initialStake:  Double
    }

    var onConfirm: ((_ team1: PlayerInfo, _ team2: PlayerInfo,
                     _ stake: Double, _ allowance: Double) -> Void)?

    // MARK: - State

    private let config: Config
    private var team1: PlayerInfo
    private var team2: PlayerInfo
    private var selectedStake:     Double
    private var selectedAllowance: Double = 1.0

    static let presetStakes: [Double] = [1, 2, 5, 10, 20]

    // MARK: - Controls

    private lazy var stakeSegment: UISegmentedControl = {
        let titles = Self.presetStakes.map { stakeTitle($0) }
        let s = UISegmentedControl(items: titles + ["Other…"])
        if let idx = Self.presetStakes.firstIndex(of: selectedStake) {
            s.selectedSegmentIndex = idx
        } else {
            s.setTitle(stakeTitle(selectedStake), forSegmentAt: Self.presetStakes.count)
            s.selectedSegmentIndex = Self.presetStakes.count
        }
        s.addTarget(self, action: #selector(stakeChanged), for: .valueChanged)
        return s
    }()

    private lazy var allowanceSegment: UISegmentedControl = {
        let s = UISegmentedControl(items: ["100%", "90%"])
        s.selectedSegmentIndex = selectedAllowance == 0.9 ? 1 : 0
        s.addTarget(self, action: #selector(allowanceChanged), for: .valueChanged)
        return s
    }()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    // MARK: - Init

    init(config: Config) {
        self.config = config
        let myName = (ProfileStore.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let me = config.activePlayers.first {
            !myName.isEmpty && $0.name.localizedCaseInsensitiveCompare(myName) == .orderedSame
        } ?? config.activePlayers[0]
        let other = config.activePlayers.first { $0.slot != me.slot } ?? config.activePlayers[1]
        self.team1 = me
        self.team2 = other
        self.selectedStake = config.initialStake
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Start Best Ball"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Cancel", style: .plain, target: self, action: #selector(cancelTapped))
        tableView.dataSource = self
        tableView.delegate   = self
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        tableView.tableFooterView = buildFooter()
    }

    // MARK: - Footer

    private func buildFooter() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 80))
        let btn = UIButton(type: .system)
        btn.setTitle("Create & Share Invite", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        btn.backgroundColor  = .systemBlue
        btn.setTitleColor(.white, for: .normal)
        btn.layer.cornerRadius = 12
        btn.addTarget(self, action: #selector(createTapped), for: .touchUpInside)
        btn.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(btn)
        NSLayoutConstraint.activate([
            btn.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            btn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            btn.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            btn.heightAnchor.constraint(equalToConstant: 50)
        ])
        return container
    }

    // MARK: - Actions

    @objc private func cancelTapped() { dismiss(animated: true) }

    @objc private func createTapped() {
        let t1 = team1; let t2 = team2
        let stake = selectedStake; let allowance = selectedAllowance
        dismiss(animated: true) { [weak self] in
            self?.onConfirm?(t1, t2, stake, allowance)
        }
    }

    @objc private func stakeChanged(_ s: UISegmentedControl) {
        if s.selectedSegmentIndex < Self.presetStakes.count {
            selectedStake = Self.presetStakes[s.selectedSegmentIndex]
            s.setTitle("Other…", forSegmentAt: Self.presetStakes.count)
        } else {
            showCustomStakeEntry()
        }
    }

    @objc private func allowanceChanged(_ s: UISegmentedControl) {
        selectedAllowance = s.selectedSegmentIndex == 1 ? 0.9 : 1.0
    }

    // MARK: - Player picker

    private func pickPlayer(for teamIndex: Int) {
        let other = teamIndex == 1 ? team2 : team1
        let available = config.activePlayers.filter { $0.slot != other.slot }
        guard available.count > 1 else { return }
        let sheet = UIAlertController(title: "Team \(teamIndex) Player", message: nil, preferredStyle: .actionSheet)
        for p in available {
            sheet.addAction(UIAlertAction(title: "\(p.name) (HC \(p.courseHc))", style: .default) { [weak self] _ in
                guard let self else { return }
                if teamIndex == 1 { self.team1 = p } else { self.team2 = p }
                self.tableView.reloadRows(at: [IndexPath(row: teamIndex - 1, section: 0)], with: .none)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    // MARK: - Custom stake

    private func showCustomStakeEntry() {
        let alert = UIAlertController(title: "Custom Stake",
                                      message: "Whole dollars (1–1000)", preferredStyle: .alert)
        alert.addTextField { tf in tf.keyboardType = .numberPad; tf.placeholder = "15" }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            guard let self else { return }
            let idx = Self.presetStakes.firstIndex(of: selectedStake) ?? Self.presetStakes.count
            stakeSegment.selectedSegmentIndex = idx
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            guard let self else { return }
            let raw = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let v = Int(raw), v >= 1, v <= 1000 {
                selectedStake = Double(v)
                stakeSegment.setTitle("$\(v)", forSegmentAt: Self.presetStakes.count)
                stakeSegment.selectedSegmentIndex = Self.presetStakes.count
            } else {
                let idx = Self.presetStakes.firstIndex(of: selectedStake) ?? Self.presetStakes.count
                stakeSegment.selectedSegmentIndex = idx
            }
        })
        present(alert, animated: true)
    }

    // MARK: - Helpers

    private func stakeTitle(_ v: Double) -> String {
        v == floor(v) ? "$\(Int(v))" : String(format: "$%.2f", v)
    }
}

// MARK: - UITableViewDataSource / Delegate

extension RemoteBestBallSetupViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 2 : 2
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Players" : "Rules"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        let pct = selectedAllowance == 0.9 ? "90%" : "100%"
        return "Best ball match play — front 9, back 9, and overall. \(pct) handicap allowance. No presses. $\(Int(selectedStake)) per player."
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.selectionStyle = .none
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            cell.textLabel?.text = "Team 1"
            cell.detailTextLabel?.text = "\(team1.name) (HC \(team1.courseHc))"
            if config.activePlayers.count > 2 {
                cell.accessoryType  = .disclosureIndicator
                cell.selectionStyle = .default
            }
        case (0, 1):
            cell.textLabel?.text = "Team 2"
            cell.detailTextLabel?.text = "\(team2.name) (HC \(team2.courseHc))"
            if config.activePlayers.count > 2 {
                cell.accessoryType  = .disclosureIndicator
                cell.selectionStyle = .default
            }
        case (1, 0):
            cell.textLabel?.text = "Stake per player"
            stakeSegment.frame   = CGRect(x: 0, y: 0, width: 265, height: 31)
            cell.accessoryView   = stakeSegment
        case (1, 1):
            cell.textLabel?.text = "Allowance"
            allowanceSegment.frame = CGRect(x: 0, y: 0, width: 140, height: 31)
            cell.accessoryView     = allowanceSegment
        default: break
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        pickPlayer(for: indexPath.row + 1)
    }
}
