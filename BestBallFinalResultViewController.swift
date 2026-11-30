import UIKit

final class BestBallFinalResultViewController: UIViewController {

    private static let darkGreen = UIColor(red: 0.118, green: 0.227, blue: 0.165, alpha: 1.0)

    var team1Name:    String = "Team 1"
    var team2Name:    String = "Team 2"
    var stake:        Double = 2.0
    var frontResults: [RemoteBestBallEngine.PairedHoleResult] = []
    var backResults:  [RemoteBestBallEngine.PairedHoleResult] = []
    var team1Players: [String] = []
    var team2Players: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        buildUI()
    }

    private func buildUI() {
        let header = UIView()
        header.backgroundColor = Self.darkGreen
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let titleLabel = UILabel()
        titleLabel.text = "Match Complete"
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            header.bottomAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 20),
        ])

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let content = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])

        let outerStack = UIStackView()
        outerStack.axis = .vertical
        outerStack.spacing = 16
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(outerStack)
        NSLayoutConstraint.activate([
            outerStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            outerStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            outerStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            content.bottomAnchor.constraint(equalTo: outerStack.bottomAnchor, constant: 32),
        ])

        // Money math
        let all = frontResults + backResults
        let frontStatus = RemoteBestBallEngine.runningStatus(from: frontResults)
        let backStatus  = RemoteBestBallEngine.runningStatus(from: backResults)
        let allStatus   = RemoteBestBallEngine.runningStatus(from: all)
        let fm = RemoteBestBallEngine.money(status: frontStatus, complete: !frontResults.isEmpty, stake: stake)
        let bm = RemoteBestBallEngine.money(status: backStatus,  complete: !backResults.isEmpty,  stake: stake)
        let om = RemoteBestBallEngine.money(status: allStatus,   complete: !all.isEmpty, stake: stake)
        let total = fm + bm + om

        // Segment results card
        outerStack.addArrangedSubview(makeSegmentCard(
            frontStatus: frontStatus, backStatus: backStatus, allStatus: allStatus,
            fm: fm, bm: bm, om: om, total: total))

        // Settle-up card
        outerStack.addArrangedSubview(makeSettleCard(total: total))

        // Done button
        let doneBtn = UIButton(type: .system)
        doneBtn.setTitle("Done", for: .normal)
        doneBtn.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        doneBtn.backgroundColor = Self.darkGreen
        doneBtn.setTitleColor(.white, for: .normal)
        doneBtn.layer.cornerRadius = 12
        doneBtn.clipsToBounds = true
        doneBtn.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        doneBtn.heightAnchor.constraint(equalToConstant: 50).isActive = true
        outerStack.addArrangedSubview(doneBtn)
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    // MARK: - Card builders

    private func makeSegmentCard(
        frontStatus: [Int], backStatus: [Int], allStatus: [Int],
        fm: Double, bm: Double, om: Double, total: Double
    ) -> UIView {
        let card = roundedCard()
        let stack = cardStack()
        pin(stack, to: card)

        addRow(to: stack, labelText: "Front 9", status: frontStatus, money: fm, isFirst: true)
        addSeparator(to: stack)
        addRow(to: stack, labelText: "Back 9",  status: backStatus,  money: bm)
        addSeparator(to: stack)
        addRow(to: stack, labelText: "Overall", status: allStatus,   money: om)
        addSeparator(to: stack)
        addTotalRow(to: stack, total: total)

        return card
    }

    private func makeSettleCard(total: Double) -> UIView {
        let card = roundedCard()

        let inner = UIStackView()
        inner.axis = .vertical
        inner.spacing = 8
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])

        let header = UILabel()
        header.text = "SETTLE UP"
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .secondaryLabel
        inner.addArrangedSubview(header)

        if abs(total) < 0.001 {
            inner.addArrangedSubview(makeLabel("No money changes hands", color: .secondaryLabel))
        } else {
            let perPlayer = abs(total) / 2.0
            let perStr = moneyStr(perPlayer)
            let winPlayers  = total > 0 ? team1Players : team2Players
            let losePlayers = total > 0 ? team2Players : team1Players

            for name in winPlayers {
                inner.addArrangedSubview(makeLabel("\(name)   +\(perStr)", color: .label))
            }
            for name in losePlayers {
                inner.addArrangedSubview(makeLabel("\(name)   −\(perStr)", color: .secondaryLabel))
            }
        }

        return card
    }

    // MARK: - Row builders

    private func addRow(
        to stack: UIStackView,
        labelText: String,
        status: [Int],
        money: Double,
        isFirst: Bool = false
    ) {
        let row = UIView()
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let name   = rowLabel(labelText, weight: .regular, color: .secondaryLabel, width: 70)
        let result = rowLabel("", weight: .medium, color: .label, align: .center)
        let mon    = rowLabel("", weight: .medium, color: .label, align: .right, width: 60)

        for lbl in [name, result, mon] { row.addSubview(lbl) }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            result.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 8),
            result.trailingAnchor.constraint(equalTo: mon.leadingAnchor, constant: -8),
            result.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            mon.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            mon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        guard let last = status.last else {
            result.text = "All Square"; result.textColor = .secondaryLabel
            mon.text = "—"; mon.textColor = .secondaryLabel
            stack.addArrangedSubview(row)
            return
        }
        if last > 0 {
            result.text = "\(team1Name) \(last) UP"
            mon.text = "+\(moneyStr(money))"
            mon.textColor = Self.darkGreen
        } else if last < 0 {
            result.text = "\(team2Name) \(-last) UP"
            mon.text = "−\(moneyStr(-money))"
            mon.textColor = .systemRed
        } else {
            result.text = "All Square"; result.textColor = .secondaryLabel
            mon.text = "$0"; mon.textColor = .secondaryLabel
        }
        stack.addArrangedSubview(row)
    }

    private func addTotalRow(to stack: UIStackView, total: Double) {
        let row = UIView()
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let name   = rowLabel("Total", weight: .semibold, color: .label, width: 70)
        let winner = rowLabel("", weight: .semibold, color: .secondaryLabel, align: .center)
        let mon    = rowLabel("", weight: .semibold, color: .secondaryLabel, align: .right, width: 60)

        for lbl in [name, winner, mon] { row.addSubview(lbl) }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            winner.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 8),
            winner.trailingAnchor.constraint(equalTo: mon.leadingAnchor, constant: -8),
            winner.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            mon.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -16),
            mon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        if total > 0 {
            winner.text = team1Name; winner.textColor = .label
            mon.text = "+\(moneyStr(total))"; mon.textColor = Self.darkGreen
        } else if total < 0 {
            winner.text = team2Name; winner.textColor = .label
            mon.text = "−\(moneyStr(-total))"; mon.textColor = .systemRed
        } else {
            winner.text = "Even"
            mon.text = "$0"
        }
        stack.addArrangedSubview(row)
    }

    private func addSeparator(to stack: UIStackView) {
        let sep = UIView()
        sep.backgroundColor = .separator
        sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        stack.addArrangedSubview(sep)
    }

    // MARK: - Layout helpers

    private func roundedCard() -> UIView {
        let v = UIView()
        v.backgroundColor = .secondarySystemGroupedBackground
        v.layer.cornerRadius = 12
        v.clipsToBounds = true
        return v
    }

    private func cardStack() -> UIStackView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 0
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    private func pin(_ stack: UIStackView, to card: UIView) {
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
    }

    private func rowLabel(
        _ text: String,
        weight: UIFont.Weight,
        color: UIColor,
        align: NSTextAlignment = .left,
        width: CGFloat? = nil
    ) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = .systemFont(ofSize: 14, weight: weight)
        lbl.textColor = color
        lbl.textAlignment = align
        lbl.adjustsFontSizeToFitWidth = true
        lbl.minimumScaleFactor = 0.7
        lbl.translatesAutoresizingMaskIntoConstraints = false
        if let w = width { lbl.widthAnchor.constraint(equalToConstant: w).isActive = true }
        return lbl
    }

    private func makeLabel(_ text: String, color: UIColor) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = .systemFont(ofSize: 15, weight: .regular)
        lbl.textColor = color
        return lbl
    }

    private func moneyStr(_ v: Double) -> String {
        v == floor(v) ? "$\(Int(abs(v)))" : String(format: "$%.2f", abs(v))
    }
}
