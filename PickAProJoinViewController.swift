import UIKit

/// Member self-registration for a Pick a Pro tournament.
/// Presented from ClubEventJoinViewController after it confirms the event code
/// refers to a pick_a_pro event.
final class PickAProJoinViewController: UITableViewController {

    // MARK: - State

    private let event: ClubEventRecord
    private var playerName      = ""
    private var handicap: Double = 0
    private var selectedCourse: CourseProfile?

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case eventCard   // read-only event summary
        case playerInfo  // name, handicap
        case homeCourse  // course picker row
        case joinBtn
    }

    // MARK: - Init

    init(event: ClubEventRecord) {
        self.event = event
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Join Tournament"
        tableView.register(UITableViewCell.self,   forCellReuseIdentifier: "plain")
        tableView.register(TextFieldCell2.self,    forCellReuseIdentifier: TextFieldCell2.reuseID)
        tableView.register(HandicapCell.self,      forCellReuseIdentifier: HandicapCell.reuseID)
        tableView.keyboardDismissMode = .onDrag
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .eventCard:  return 3
        case .playerInfo: return 2
        case .homeCourse: return 1
        case .joinBtn:    return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .eventCard:  return nil
        case .playerInfo: return "Your Details"
        case .homeCourse: return "Home Course"
        case .joinBtn:    return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {

        case .eventCard:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            cell.selectionStyle = .none
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = event.name
                cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
                cell.textLabel?.numberOfLines = 0
            case 1:
                let detail = [event.tourEventName, event.tourCourseName]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                cell.textLabel?.text = detail.isEmpty ? "Pro Tournament" : detail
                cell.textLabel?.textColor = .secondaryLabel
                cell.textLabel?.font = .preferredFont(forTextStyle: .subheadline)
                cell.textLabel?.numberOfLines = 0
            case 2:
                let counting = PickAProValidator.countingRoundsDisplay(event.countingRounds ?? "sat")
                cell.textLabel?.text = counting
                cell.textLabel?.textColor = .secondaryLabel
                cell.textLabel?.font = .preferredFont(forTextStyle: .subheadline)
            default: break
            }
            return cell

        case .playerInfo:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: TextFieldCell2.reuseID, for: indexPath) as! TextFieldCell2
                cell.configure(placeholder: "Your Name") { [weak self] text in
                    self?.playerName = text
                }
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: HandicapCell.reuseID, for: indexPath) as! HandicapCell
                cell.configure(value: handicap) { [weak self] v in
                    self?.handicap = v
                }
                return cell
            }

        case .homeCourse:
            let cell = tableView.dequeueReusableCell(withIdentifier: "plain", for: indexPath)
            if let c = selectedCourse {
                cell.textLabel?.text = c.name
                cell.textLabel?.textColor = .label
            } else {
                cell.textLabel?.text = "Pick Home Course →"
                cell.textLabel?.textColor = .systemBlue
            }
            cell.accessoryType = .disclosureIndicator
            return cell

        case .joinBtn:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Join Tournament"
            cell.textLabel?.textAlignment = .center
            cell.textLabel?.textColor = .white
            cell.backgroundColor = UIColor(red: 0.10, green: 0.42, blue: 0.42, alpha: 1.0)
            cell.layer.cornerRadius = 10
            cell.clipsToBounds = true
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .homeCourse: pickCourseTapped()
        case .joinBtn:    joinTapped()
        default: break
        }
    }

    // MARK: - Actions

    private func pickCourseTapped() {
        view.endEditing(true)
        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let picker = sb.instantiateViewController(withIdentifier: "CoursePickerVC")
                as? CoursePickerViewController else { return }
        picker.hidesCreateCustomCourse = false
        picker.onPickCourse = { [weak self] id in
            guard let self, let course = CourseLibrary.shared.get(id: id) else { return }
            self.selectedCourse = course
            self.tableView.reloadRows(at: [IndexPath(row: 0, section: Section.homeCourse.rawValue)], with: .none)
            self.navigationController?.popViewController(animated: true)
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    private func joinTapped() {
        view.endEditing(true)
        guard let course = selectedCourse else {
            showAlert("Please pick your home course."); return
        }
        if let error = PickAProValidator.validateJoin(
            playerName: playerName,
            handicap: handicap,
            homeCoursePars: course.pars,
            homeCourseHcs: course.hcs
        ) {
            showAlert(error); return
        }
        let spinner = UIAlertController(title: nil, message: "Joining tournament…", preferredStyle: .alert)
        present(spinner, animated: true)
        Task {
            do {
                _ = try await SupabaseService.shared.joinPickAProTournament(
                    code: event.code,
                    playerName: playerName.trimmingCharacters(in: .whitespaces),
                    handicap: handicap,
                    homeCourseName: course.name,
                    homeCoursePars: course.pars,
                    homeCourseHcs: course.hcs
                )
                await MainActor.run {
                    spinner.dismiss(animated: false) {
                        let ac = UIAlertController(
                            title: "You're in!",
                            message: "You've joined \(self.event.name). The organizer will assign your pro after the tour cut.",
                            preferredStyle: .alert
                        )
                        ac.addAction(UIAlertAction(title: "Done", style: .default) { [weak self] _ in
                            self?.navigationController?.popToRootViewController(animated: true)
                        })
                        self.present(ac, animated: true)
                    }
                }
            } catch {
                await MainActor.run {
                    spinner.dismiss(animated: false) { self.showAlert(error.localizedDescription) }
                }
            }
        }
    }

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
}

// MARK: - TextFieldCell2

private final class TextFieldCell2: UITableViewCell {
    static let reuseID = "TextFieldCell2"
    private let field = UITextField()
    private var onChange: ((String) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.clearButtonMode = .whileEditing
        field.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        contentView.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            field.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            field.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
        ])
        selectionStyle = .none
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(placeholder: String, onChange: @escaping (String) -> Void) {
        field.placeholder = placeholder
        self.onChange = onChange
        field.text = ""
    }

    @objc private func textChanged() { onChange?(field.text ?? "") }
}

// MARK: - HandicapCell

private final class HandicapCell: UITableViewCell {
    static let reuseID = "HandicapCell"
    private let titleLabel  = UILabel()
    private let valueLabel  = UILabel()
    private let stepper     = UIStepper()
    private var onChange: ((Double) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        titleLabel.text = "Handicap"
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .medium)
        valueLabel.textColor = .secondaryLabel
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        stepper.minimumValue = -10
        stepper.maximumValue = 54
        stepper.stepValue    = 0.5
        stepper.translatesAutoresizingMaskIntoConstraints = false
        stepper.addTarget(self, action: #selector(stepperChanged), for: .valueChanged)
        contentView.addSubview(titleLabel)
        contentView.addSubview(valueLabel)
        contentView.addSubview(stepper)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stepper.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stepper.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            valueLabel.trailingAnchor.constraint(equalTo: stepper.leadingAnchor, constant: -12),
            valueLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(value: Double, onChange: @escaping (Double) -> Void) {
        stepper.value = value
        self.onChange = onChange
        updateLabel(value)
    }

    @objc private func stepperChanged() {
        updateLabel(stepper.value)
        onChange?(stepper.value)
    }

    private func updateLabel(_ v: Double) {
        let n = Int(v * 2)
        if n % 2 == 0 {
            let i = n / 2
            if i < 0 { valueLabel.text = "+\(-i)" }
            else if i == 0 { valueLabel.text = "0" }
            else { valueLabel.text = "\(i)" }
        } else {
            valueLabel.text = String(format: "%.1f", v)
        }
    }
}
