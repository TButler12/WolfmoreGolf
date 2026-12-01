import UIKit

final class RemoteBestBallJoinViewController: UIViewController {

    // MARK: - Config & callback

    struct Config {
        let match:          MatchRecord
        let activePlayers:  [RemoteBestBallSetupViewController.PlayerInfo]
        let joinerCourse:   String
    }

    var onConfirm: ((_ team1: RemoteBestBallSetupViewController.PlayerInfo,
                     _ team2: RemoteBestBallSetupViewController.PlayerInfo) -> Void)?

    // MARK: - State

    private let config: Config
    private var team1: RemoteBestBallSetupViewController.PlayerInfo
    private var team2: RemoteBestBallSetupViewController.PlayerInfo

    // MARK: - Controls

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
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Join Best Ball"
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
        btn.setTitle("Join Match", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        btn.backgroundColor  = .systemBlue
        btn.setTitleColor(.white, for: .normal)
        btn.layer.cornerRadius = 12
        btn.addTarget(self, action: #selector(joinTapped), for: .touchUpInside)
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

    @objc private func joinTapped() {
        let t1 = team1; let t2 = team2
        dismiss(animated: true) { [weak self] in
            self?.onConfirm?(t1, t2)
        }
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
                self.tableView.reloadRows(at: [IndexPath(row: teamIndex - 1, section: 1)], with: .none)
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

    // MARK: - Helpers

    private var hostTeam1Name: String {
        config.match.players?.first(where: { $0.side == "A" && $0.team == "1" })?.name ?? "—"
    }
    private var hostTeam2Name: String {
        config.match.players?.first(where: { $0.side == "A" && $0.team == "2" })?.name ?? "—"
    }
    private var stakeText: String {
        let v = config.match.stake ?? 1
        return v == floor(v) ? "$\(Int(v)) per player" : String(format: "$%.2f per player", v)
    }
    private var allowanceText: String {
        let a = config.match.hcAllowance ?? 1.0
        return a == 0.9 ? "90% allowance" : "100% allowance"
    }
}

// MARK: - UITableViewDataSource / Delegate

extension RemoteBestBallJoinViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 4 : 2
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Match" : "Your Players"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.selectionStyle = .none
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            cell.textLabel?.text       = "Host Course"
            let course = config.match.courseA ?? ""
            let isPlaceholder = course.isEmpty || course.caseInsensitiveCompare("WolfMore") == .orderedSame
            cell.detailTextLabel?.text = isPlaceholder ? "—" : course
        case (0, 1):
            cell.textLabel?.text       = "Team 1 (Host)"
            cell.detailTextLabel?.text = hostTeam1Name
        case (0, 2):
            cell.textLabel?.text       = "Team 2 (Host)"
            cell.detailTextLabel?.text = hostTeam2Name
        case (0, 3):
            cell.textLabel?.text       = "Rules"
            cell.detailTextLabel?.text = "\(stakeText) · \(allowanceText)"
        case (1, 0):
            cell.textLabel?.text       = "Team 1"
            cell.detailTextLabel?.text = "\(team1.name) (HC \(team1.courseHc))"
            if config.activePlayers.count > 2 {
                cell.accessoryType  = .disclosureIndicator
                cell.selectionStyle = .default
            }
        case (1, 1):
            cell.textLabel?.text       = "Team 2"
            cell.detailTextLabel?.text = "\(team2.name) (HC \(team2.courseHc))"
            if config.activePlayers.count > 2 {
                cell.accessoryType  = .disclosureIndicator
                cell.selectionStyle = .default
            }
        default: break
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        pickPlayer(for: indexPath.row + 1)
    }
}
