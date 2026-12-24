import UIKit

fileprivate extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

final class NassauJoinAcceptViewController: UIViewController {

    struct Config {
        let match:        MatchRecord
        let joinerName:   String
        let joinerCourse: String
        let joinerHc:     Int   // 0 = unknown
    }

    var onAccept:  (() -> Void)?
    var onDecline: (() -> Void)?

    private let config: Config
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    init(config: Config) {
        self.config = config
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        buildUI()
    }

    // MARK: - UI

    private func buildUI() {
        // Title
        let titleLabel = UILabel()
        titleLabel.text = "Join Remote Match?"
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        // Buttons
        let declineBtn = UIButton(type: .system)
        declineBtn.setTitle("Decline", for: .normal)
        declineBtn.titleLabel?.font = .systemFont(ofSize: 17, weight: .regular)
        declineBtn.addTarget(self, action: #selector(declineTapped), for: .touchUpInside)

        var acceptConfig = UIButton.Configuration.filled()
        acceptConfig.title = "Join"
        acceptConfig.baseBackgroundColor = .systemBlue
        acceptConfig.baseForegroundColor = .white
        let acceptBtn = UIButton(configuration: acceptConfig)
        acceptBtn.addTarget(self, action: #selector(acceptTapped), for: .touchUpInside)

        let btnStack = UIStackView(arrangedSubviews: [declineBtn, acceptBtn])
        btnStack.axis         = .horizontal
        btnStack.distribution = .fillEqually
        btnStack.spacing      = 12
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(btnStack)

        // Table
        tableView.dataSource = self
        tableView.isScrollEnabled = false
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            btnStack.topAnchor.constraint(equalTo: tableView.bottomAnchor, constant: 12),
            btnStack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            btnStack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            btnStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            btnStack.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    // MARK: - Rows

    private struct Row {
        let title:    String
        let detail:   String
        let subtitle: String?
    }

    private lazy var rows: [Row] = {
        let m = config.match
        let host = (m.hostName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Host"
        let hostCourse = (m.courseA ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? "Unknown course"
        let joinerCourse = config.joinerCourse.trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? "Unknown course"

        var result: [Row] = [
            Row(title: host, detail: hostCourse, subtitle: "Host"),
            Row(title: config.joinerName.nilIfEmpty ?? "You", detail: joinerCourse, subtitle: "You"),
        ]

        // HC differential row — only when both are known
        let hostHc   = m.hostHc   ?? 0
        let joinerHc = config.joinerHc
        if hostHc > 0 && joinerHc > 0 {
            let diff = abs(hostHc - joinerHc)
            let lowerName = hostHc < joinerHc ? host : (config.joinerName.nilIfEmpty ?? "You")
            let detail = diff > 0 ? "\(diff) stroke\(diff == 1 ? "" : "s") to \(lowerName)" : "No strokes"
            result.append(Row(title: "Handicap", detail: detail, subtitle: nil))
        }

        // Rules row
        let stake     = m.stake ?? 1.0
        let pressMode = m.pressMode.flatMap(NassauPressMode.init(rawValue:)) ?? .auto
        let trigger   = m.trigger ?? 2
        let isV2      = m.games?.contains("press_v2") == true
        let rules = WolfActions.rulesDescription(stake: stake, pressMode: pressMode,
                                                  trigger: trigger, isV2: isV2)
        result.append(Row(title: "Rules", detail: rules, subtitle: "Set by host — locked"))
        return result
    }()

    // MARK: - Actions

    @objc private func acceptTapped() {
        dismiss(animated: true) { [weak self] in self?.onAccept?() }
    }

    @objc private func declineTapped() {
        dismiss(animated: true) { [weak self] in self?.onDecline?() }
    }
}

// MARK: - UITableViewDataSource

extension NassauJoinAcceptViewController: UITableViewDataSource {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row  = rows[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.selectionStyle = .none
        var content = cell.defaultContentConfiguration()
        content.text          = row.title
        content.textProperties.font = .systemFont(ofSize: 15, weight: .medium)
        content.secondaryText = row.detail
        content.secondaryTextProperties.font  = .systemFont(ofSize: 13)
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        if let sub = row.subtitle {
            cell.detailTextLabel?.text = sub
        }
        return cell
    }
}
