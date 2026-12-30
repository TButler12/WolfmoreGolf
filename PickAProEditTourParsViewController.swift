import UIKit

final class PickAProEditTourParsViewController: UITableViewController {

    private let event: ClubEventRecord
    private var pars: [Int]
    private let hasSubmittedCards: Bool
    var onTourParsUpdated: (() -> Void)?

    init(event: ClubEventRecord, currentPars: [Int], hasSubmittedCards: Bool) {
        self.event             = event
        self.pars              = currentPars.count == 18 ? currentPars : Array(repeating: 4, count: 18)
        self.hasSubmittedCards = hasSubmittedCards
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Edit Tour Pars"
        tableView.register(ParStepperCell.self, forCellReuseIdentifier: ParStepperCell.reuseID)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Save", style: .done, target: self, action: #selector(saveTapped))
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 18 }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let total = pars.reduce(0, +)
        let front = pars[0..<9].reduce(0, +)
        let back  = pars[9..<18].reduce(0, +)
        return "Front \(front)  ·  Back \(back)  ·  Total \(total)"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ParStepperCell.reuseID, for: indexPath) as! ParStepperCell
        let hole = indexPath.row + 1
        cell.configure(hole: hole, par: pars[indexPath.row]) { [weak self] newPar in
            guard let self else { return }
            self.pars[indexPath.row] = newPar
            tableView.footerView(forSection: 0).map { _ in
                tableView.reloadSections(IndexSet(integer: 0), with: .none)
            }
        }
        return cell
    }

    // MARK: - Actions

    @objc private func cancelTapped() { dismiss(animated: true) }

    @objc private func saveTapped() {
        if hasSubmittedCards {
            let ac = UIAlertController(
                title: "Member Cards Already Submitted",
                message: "Changing the tour pars will update the leaderboard on next load. Member scores are not changed.",
                preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            ac.addAction(UIAlertAction(title: "Save Anyway", style: .destructive) { [weak self] _ in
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
                try await SupabaseService.shared.updatePickAProTourPars(
                    tournamentId: event.id, tourPars: pars)
                await MainActor.run {
                    self.onTourParsUpdated?()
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

// MARK: - ParStepperCell

private final class ParStepperCell: UITableViewCell {
    static let reuseID = "ParStepperCell"
    private let holeLabel   = UILabel()
    private let parLabel    = UILabel()
    private let stepper     = UIStepper()
    private var onChange: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        holeLabel.font = .systemFont(ofSize: 17)
        holeLabel.translatesAutoresizingMaskIntoConstraints = false

        parLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        parLabel.textAlignment = .center
        parLabel.setContentHuggingPriority(.required, for: .horizontal)
        parLabel.translatesAutoresizingMaskIntoConstraints = false

        stepper.minimumValue = 3
        stepper.maximumValue = 5
        stepper.stepValue    = 1
        stepper.translatesAutoresizingMaskIntoConstraints = false
        stepper.addTarget(self, action: #selector(stepperChanged), for: .valueChanged)

        contentView.addSubview(holeLabel)
        contentView.addSubview(parLabel)
        contentView.addSubview(stepper)
        NSLayoutConstraint.activate([
            holeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            holeLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            stepper.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stepper.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            parLabel.trailingAnchor.constraint(equalTo: stepper.leadingAnchor, constant: -12),
            parLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            parLabel.widthAnchor.constraint(equalToConstant: 28),

            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(hole: Int, par: Int, onChange: @escaping (Int) -> Void) {
        holeLabel.text  = "Hole \(hole)"
        parLabel.text   = "\(par)"
        stepper.value   = Double(par)
        self.onChange   = onChange
    }

    @objc private func stepperChanged() {
        let v = Int(stepper.value)
        parLabel.text = "\(v)"
        onChange?(v)
    }
}
