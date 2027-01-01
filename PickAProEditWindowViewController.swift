import UIKit

final class PickAProEditWindowViewController: UITableViewController {

    private let event: ClubEventRecord
    var onWindowUpdated: (() -> Void)?

    private var windowStart: Date
    private var windowEnd:   Date

    private static let ymd: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(event: ClubEventRecord) {
        self.event = event
        let today = Date()
        windowStart = event.playWindowStart.flatMap { Self.ymd.date(from: $0) } ?? today
        windowEnd   = event.playWindowEnd.flatMap   { Self.ymd.date(from: $0) } ?? today
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Edit Play Window"
        tableView.register(DatePickerEditCell.self, forCellReuseIdentifier: DatePickerEditCell.reuseID)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Save", style: .done, target: self, action: #selector(saveTapped))
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Maximum window: 30 days."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: DatePickerEditCell.reuseID, for: indexPath) as! DatePickerEditCell
        if indexPath.row == 0 {
            cell.configure(title: "Window opens", date: windowStart, minimumDate: nil) { [weak self] d in
                guard let self else { return }
                self.windowStart = d
                if self.windowEnd < d {
                    self.windowEnd = d
                    self.tableView.reloadRows(at: [IndexPath(row: 1, section: 0)], with: .none)
                }
            }
        } else {
            cell.configure(title: "Window closes", date: windowEnd, minimumDate: windowStart) { [weak self] d in
                self?.windowEnd = d
            }
        }
        return cell
    }

    // MARK: - Actions

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    @objc private func saveTapped() {
        if let err = PickAProValidator.validatePlayWindow(start: windowStart, end: windowEnd) {
            let ac = UIAlertController(title: nil, message: err, preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "OK", style: .default))
            present(ac, animated: true)
            return
        }
        let scoresNotFinal = !event.proScoresFinalized
        let windowAlreadyOpen = windowStart <= Date()
        if scoresNotFinal && windowAlreadyOpen {
            let ac = UIAlertController(
                title: "Pro Scores Not Finalized",
                message: "The play window starts on or before today, but pro scores are not yet finalized. Members can submit cards while scores are still being entered. Continue?",
                preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            ac.addAction(UIAlertAction(title: "Continue", style: .default) { [weak self] _ in
                self?.performSave()
            })
            present(ac, animated: true)
        } else {
            performSave()
        }
    }

    private func performSave() {
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task {
            do {
                try await SupabaseService.shared.updatePickAProPlayWindow(
                    tournamentId: event.id,
                    start: windowStart,
                    end: windowEnd
                )
                await MainActor.run {
                    self.onWindowUpdated?()
                    self.dismiss(animated: true)
                }
            } catch {
                await MainActor.run {
                    self.navigationItem.rightBarButtonItem?.isEnabled = true
                    let ac = UIAlertController(title: nil, message: error.localizedDescription, preferredStyle: .alert)
                    ac.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(ac, animated: true)
                }
            }
        }
    }
}

// MARK: - DatePickerEditCell

private final class DatePickerEditCell: UITableViewCell {
    static let reuseID = "DatePickerEditCell"
    private let titleLabel = UILabel()
    private let picker     = UIDatePicker()
    private var onChange: ((Date) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        titleLabel.font = .systemFont(ofSize: 17)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.addTarget(self, action: #selector(pickerChanged), for: .valueChanged)

        contentView.addSubview(titleLabel)
        contentView.addSubview(picker)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            picker.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            picker.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, date: Date, minimumDate: Date?, onChange: @escaping (Date) -> Void) {
        titleLabel.text = title
        picker.date = date
        picker.minimumDate = minimumDate
        self.onChange = onChange
    }

    @objc private func pickerChanged() { onChange?(picker.date) }
}
