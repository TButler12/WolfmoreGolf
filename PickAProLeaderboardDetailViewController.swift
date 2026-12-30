import UIKit

/// Hole-by-hole breakdown for one or two rounds (combined "both" mode shows two rounds).
final class PickAProLeaderboardDetailViewController: UITableViewController {

    // MARK: - Sections

    private struct EntrySection {
        let entry: PickAProLeaderboardEntry
        let label: String  // "Front Nine", "Round 1 — Front Nine", etc.
        let isBack: Bool   // false = holes 1-9, true = holes 10-18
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
        let firstName  = entries.first?.player.playerName ?? "Player"
        let proName    = entries.first?.pro?.name
        title = proName != nil ? "\(firstName) & \(proName!)" : firstName
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "hole")
        buildSections()
    }

    // MARK: - Build sections

    private func buildSections() {
        let multiRound = entries.count > 1
        sections = entries.flatMap { entry -> [EntrySection] in
            let prefix = multiRound ? "Round \(entry.day) — " : ""
            return [
                EntrySection(entry: entry, label: "\(prefix)Front Nine", isBack: false),
                EntrySection(entry: entry, label: "\(prefix)Back Nine",  isBack: true)
            ]
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 9 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].label
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let sec = sections[section]
        let range = sec.isBack ? 9..<18 : 0..<9
        let entry = sec.entry
        let mPts  = entry.memberHolePoints[range].compactMap { $0 }.reduce(0, +)
        let pPts  = entry.proHolePoints[range].compactMap    { $0 }.reduce(0, +)
        let tPts  = mPts + pPts
        let mHoles = entry.memberHolePoints[range].filter { $0 != nil }.count
        let pHoles = entry.proHolePoints[range].filter    { $0 != nil }.count
        let isNineComplete = (mHoles == 9 && pHoles == 9)
        let partialNote = isNineComplete ? "" : " (partial)"
        return "M:\(mPts) + P:\(pPts) = \(tPts) pts\(partialNote)"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell  = tableView.dequeueReusableCell(withIdentifier: "hole", for: indexPath)
        let sec   = sections[indexPath.section]
        let entry = sec.entry
        let i     = sec.isBack ? indexPath.row + 9 : indexPath.row
        let holeNum = i + 1

        let tourPars  = event.tourPars ?? Array(repeating: 4, count: 18)
        let homePars  = entry.player.homeCoursePars ?? Array(repeating: 4, count: 18)
        let homeHcs   = entry.player.homeCourseHcs  ?? Array(1...18)
        let tourPar   = tourPars[i]
        let homePar   = homePars[i]
        let homeHc    = homeHcs[i]

        // Member side
        let mGross = entry.memberGross[i]
        let mNet   = entry.memberNet[i]
        let mPts   = entry.memberHolePoints[i]
        let mLabel: String
        if let g = mGross, let n = mNet, let p = mPts {
            mLabel = "M: \(g)(net\(n > 0 ? "+\(n)" : "\(n)"))→\(p)pt"
        } else if mPts == 0 {
            mLabel = "M: P/U→0pt"  // pickup
        } else {
            mLabel = "M: —"
        }

        // Pro side
        let pGross = entry.proGross[i]
        let pPts   = entry.proHolePoints[i]
        let pLabel: String
        let isWD   = (entry.pro?.withdrewAfterHole).map { holeNum > $0 } ?? false
        if isWD {
            pLabel = "P: WD(par)→\(pPts ?? 0)pt"
        } else if let g = pGross, let p = pPts {
            pLabel = "P: \(g)→\(p)pt"
        } else {
            pLabel = "P: —"
        }

        // Team
        let tPts = (mPts != nil && pPts != nil) ? (mPts! + pPts!) : nil
        let tLabel = tPts.map { "✦\($0)" } ?? "✦—"

        var cfg = UIListContentConfiguration.subtitleCell()
        cfg.text = "Hole \(holeNum)   HC \(homeHc)"
        cfg.textProperties.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        cfg.secondaryText = "Home Par\(homePar): \(mLabel)   Tour Par\(tourPar): \(pLabel)   \(tLabel)"
        cfg.secondaryTextProperties.font = .systemFont(ofSize: 12)
        cfg.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = cfg
        cell.selectionStyle = .none
        return cell
    }
}
