import UIKit

// MARK: - View model

struct NassauResultCardViewModel {
    let title:       String
    let thruText:    String?   // "thru 7"; nil when complete, pending, or no holes played
    let statusLine:  String    // "Tom 3 UP" / "All Square" / "Pending"
    let moneyLine:   String?   // secondary line; nil when unused (e.g. Total rows)
    let waitingNote: String?   // "Score your hole 8" / "Waiting on Sam's hole 8" / nil
    let isComplete:  Bool
    let isPending:   Bool
}

// MARK: - Reusable card view

final class NassauResultCardView: UIView {

    private let titleLabel   = UILabel()
    private let thruLabel    = UILabel()
    private let statusLabel  = UILabel()
    private let moneyLabel   = UILabel()
    private let waitingLabel = UILabel()

    override init(frame: CGRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        titleLabel.font      = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .secondaryLabel
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)

        thruLabel.font          = .systemFont(ofSize: 11, weight: .regular)
        thruLabel.textColor     = .tertiaryLabel
        thruLabel.textAlignment = .right

        statusLabel.font          = .systemFont(ofSize: 17, weight: .semibold)
        statusLabel.numberOfLines = 0

        moneyLabel.font          = .systemFont(ofSize: 14, weight: .regular)
        moneyLabel.textColor     = .secondaryLabel
        moneyLabel.numberOfLines = 0

        waitingLabel.font          = .systemFont(ofSize: 12, weight: .regular)
        waitingLabel.textColor     = .tertiaryLabel
        waitingLabel.numberOfLines = 0

        let headerRow = UIStackView(arrangedSubviews: [titleLabel, thruLabel])
        headerRow.axis         = .horizontal
        headerRow.distribution = .fill
        headerRow.alignment    = .center

        let stack = UIStackView(arrangedSubviews: [headerRow, statusLabel, moneyLabel, waitingLabel])
        stack.axis    = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }

    func configure(with vm: NassauResultCardViewModel) {
        titleLabel.text = vm.title

        thruLabel.text     = vm.thruText
        thruLabel.isHidden = vm.thruText == nil

        statusLabel.text      = vm.statusLine
        statusLabel.textColor = vm.isPending ? .tertiaryLabel : .label

        moneyLabel.text     = vm.moneyLine
        moneyLabel.isHidden = (vm.moneyLine ?? "").isEmpty

        waitingLabel.text     = vm.waitingNote
        waitingLabel.isHidden = vm.waitingNote == nil
    }
}

// MARK: - Table view cell wrapper

final class NassauResultCardCell: UITableViewCell {
    static let reuseID = "NassauResultCardCell"

    private let cardView = NassauResultCardView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)
        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            cardView.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            cardView.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(with vm: NassauResultCardViewModel) {
        cardView.configure(with: vm)
    }
}
