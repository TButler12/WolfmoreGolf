import UIKit

/// Hole-by-hole breakdown for one or two rounds (combined "both" mode shows two rounds).
final class PickAProLeaderboardDetailViewController: UITableViewController {

    // MARK: - Sections

    private struct EntrySection {
        let entry: PickAProLeaderboardEntry
        let label: String
        let isBack: Bool
    }

    // MARK: - State

    private let entries: [PickAProLeaderboardEntry]
    private let event: ClubEventRecord
    private var sections: [EntrySection] = []

    // MARK: - Init

    init(entries: [PickAProLeaderboardEntry], event: ClubEventRecord) {
        self.entries = entries
        self.event   = event
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let firstName = entries.first?.player.playerName ?? "Player"
        let proName   = entries.first?.pro?.name
        title = proName != nil ? "\(firstName) & \(proName!)" : firstName
        tableView.register(HoleDetailCell.self,  forCellReuseIdentifier: HoleDetailCell.reuseID)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "total")
        buildSections()
    }

    // MARK: - Build sections

    private func buildSections() {
        let multiRound = entries.count > 1
        sections = entries.flatMap { entry -> [EntrySection] in
            let prefix = multiRound ? "Round \(entry.day) — " : ""
            return [
                EntrySection(entry: entry, label: "\(prefix)Front Nine", isBack: false),
                EntrySection(entry: entry, label: "\(prefix)Back Nine",  isBack: true),
            ]
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        // Front nine: 9 holes + nine total = 10
        // Back nine:  9 holes + nine total + round total = 11
        sections[section].isBack ? 11 : 10
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].label
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let sec      = sections[indexPath.section]
        let entry    = sec.entry
        let tourPars = event.tourPars ?? Array(repeating: 4, count: 18)
        let homePars = entry.player.homeCoursePars ?? Array(repeating: 4, count: 18)
        let homeHcs  = entry.player.homeCourseHcs  ?? Array(1...18)

        // Hole rows 0–8
        if indexPath.row < 9 {
            let cell    = tableView.dequeueReusableCell(withIdentifier: HoleDetailCell.reuseID, for: indexPath) as! HoleDetailCell
            let i       = sec.isBack ? indexPath.row + 9 : indexPath.row
            let holeNum = i + 1
            let isWD    = (entry.pro?.withdrewAfterHole).map { holeNum > $0 } ?? false
            cell.configure(
                holeNum: holeNum,
                hcp:     homeHcs[i],
                homePar: homePars[i],
                tourPar: tourPars[i],
                mGross:  entry.memberGross[i],
                mNet:    entry.memberNet[i],
                mPts:    entry.memberHolePoints[i],
                isWD:    isWD,
                pGross:  entry.proGross[i],
                pPts:    entry.proHolePoints[i],
                teamPts: entry.teamHolePoints[i]
            )
            return cell
        }

        // Nine total (row 9)
        if indexPath.row == 9 {
            return nineTotalCell(for: sec, entry: entry, at: indexPath)
        }

        // Round total (row 10, back nine only)
        return roundTotalCell(entry: entry, at: indexPath)
    }

    // MARK: - Total rows

    private func nineTotalCell(for sec: EntrySection, entry: PickAProLeaderboardEntry, at indexPath: IndexPath) -> UITableViewCell {
        let range  = sec.isBack ? 9..<18 : 0..<9
        let mPts   = entry.memberHolePoints[range].compactMap { $0 }.reduce(0, +)
        let pPts   = entry.proHolePoints[range].compactMap    { $0 }.reduce(0, +)
        let tPts   = mPts + pPts
        let name   = sec.isBack ? "Back nine" : "Front nine"
        let allIn  = entry.memberHolePoints[range].allSatisfy { $0 != nil }
                  && entry.proHolePoints[range].allSatisfy    { $0 != nil }
        let note   = allIn ? "" : " (partial)"

        return boldTotalCell(
            left: "\(name)  ·  Member \(mPts) · Pro \(pPts)\(note)",
            right: "\(tPts) pt",
            at: indexPath
        )
    }

    private func roundTotalCell(entry: PickAProLeaderboardEntry, at indexPath: IndexPath) -> UITableViewCell {
        let mStr = entry.memberTotal.map { "\($0)" } ?? "—"
        let pStr = entry.proTotal.map    { "\($0)" } ?? "—"
        let tStr = entry.teamTotal.map   { "\($0) pt" } ?? "— pt"
        let note = entry.status == .complete ? "" : " (partial)"

        return boldTotalCell(
            left: "Round total  ·  Member \(mStr) · Pro \(pStr)\(note)",
            right: tStr,
            at: indexPath
        )
    }

    private func boldTotalCell(left: String, right: String, at indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "total", for: indexPath)
        var cfg  = UIListContentConfiguration.valueCell()
        cfg.text                              = left
        cfg.secondaryText                     = right
        cfg.textProperties.font               = .systemFont(ofSize: 14, weight: .semibold)
        cfg.secondaryTextProperties.font      = .systemFont(ofSize: 14, weight: .semibold)
        cell.contentConfiguration = cfg
        cell.selectionStyle = .none
        return cell
    }
}

// MARK: - HoleDetailCell

private final class HoleDetailCell: UITableViewCell {
    static let reuseID = "HoleDetail"

    private let holeHcpLabel = UILabel()
    private let bodyLabel    = UILabel()
    private let teamLabel    = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        holeHcpLabel.font = .systemFont(ofSize: 14, weight: .medium)
        holeHcpLabel.translatesAutoresizingMaskIntoConstraints = false

        bodyLabel.font = .systemFont(ofSize: 12)
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.numberOfLines = 1
        bodyLabel.adjustsFontSizeToFitWidth = true
        bodyLabel.minimumScaleFactor = 0.75
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        teamLabel.font = .systemFont(ofSize: 20, weight: .bold)
        teamLabel.textAlignment = .right
        teamLabel.setContentHuggingPriority(.required, for: .horizontal)
        teamLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        teamLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(holeHcpLabel)
        contentView.addSubview(bodyLabel)
        contentView.addSubview(teamLabel)

        NSLayoutConstraint.activate([
            teamLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            teamLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            teamLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 28),

            holeHcpLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            holeHcpLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            holeHcpLabel.trailingAnchor.constraint(equalTo: teamLabel.leadingAnchor, constant: -8),

            bodyLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            bodyLabel.topAnchor.constraint(equalTo: holeHcpLabel.bottomAnchor, constant: 2),
            bodyLabel.trailingAnchor.constraint(equalTo: teamLabel.leadingAnchor, constant: -8),
            bodyLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(holeNum: Int, hcp: Int, homePar: Int, tourPar: Int,
                   mGross: Int?, mNet: Int?, mPts: Int?,
                   isWD: Bool, pGross: Int?, pPts: Int?,
                   teamPts: Int?) {
        holeHcpLabel.text = "Hole \(holeNum)  ·  Hcp \(hcp)"

        // Member
        let isPickUp = (mGross == nil && mNet == nil && mPts == 0)
        let memberStr: String
        if isPickUp {
            memberStr = "P/U  0 pt"
        } else if let g = mGross, let n = mNet, let p = mPts {
            memberStr = "\(g)  net \(n)  \(p) pt"
        } else {
            memberStr = "—"
        }

        // Pro
        let proStr: String
        if isWD {
            proStr = "WD (par)  \(pPts ?? 0) pt"
        } else if let g = pGross, let p = pPts {
            proStr = "\(g)  \(p) pt"
        } else {
            proStr = "—"
        }

        bodyLabel.text = "Par \(homePar)  \(memberStr)   ·   Par \(tourPar)  \(proStr)"

        if let t = teamPts {
            teamLabel.text      = "\(t)"
            teamLabel.textColor = .label
        } else {
            teamLabel.text      = "—"
            teamLabel.textColor = .tertiaryLabel
        }
    }
}
