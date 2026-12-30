import UIKit

final class PickAProCreateViewController: UITableViewController {

    // MARK: - State

    private var eventName       = ""
    private var tourEventName   = ""
    private var tourCourseName  = ""
    private var tourPars        = Array(repeating: 4, count: 18)
    private var countingRounds  = "sat"
    private var pointsScale     = PickAProPointsScale.standard
    private var maxEntries      = 60
    private var playWindowStart = Date()
    private var playWindowEnd   = Date()

    // MARK: - Sections

    private enum Section: Int, CaseIterable {
        case details, tourPars, settings, scale, createBtn
    }

    private var isAccessibilityTextSize: Bool {
        traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    private let detailsLabels  = ["Event name", "Tour event", "Tour course"]
    private let scaleRows      = ["Bogey or Worse", "Par", "Birdie", "Eagle", "Albatross"]
    private let settingsRowCounting    = 0
    private let settingsRowWindowStart = 1
    private let settingsRowWindowEnd   = 2
    private let settingsRowMaxEntries  = 3

    // MARK: - Callback (set when embedded as a child VC; nil when pushed standalone)

    var onCreated: ((ClubEventRecord) -> Void)?

    // MARK: - Init

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "New Pro Tournament"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        tableView.register(UITableViewCell.self,  forCellReuseIdentifier: "cell")
        tableView.register(TextFieldCell.self,    forCellReuseIdentifier: TextFieldCell.reuseID)
        tableView.register(ParGridCell.self,      forCellReuseIdentifier: ParGridCell.reuseID)
        tableView.register(HoleParRowCell.self,   forCellReuseIdentifier: HoleParRowCell.reuseID)
        tableView.register(StepperCell.self,      forCellReuseIdentifier: StepperCell.reuseID)
        tableView.register(DatePickerCell.self,   forCellReuseIdentifier: DatePickerCell.reuseID)
        tableView.keyboardDismissMode = .onDrag
        let (s, e) = PickAProValidator.defaultPlayWindow(countingRounds: countingRounds)
        playWindowStart = s
        playWindowEnd   = e
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            tableView.reloadSections(IndexSet(integer: Section.tourPars.rawValue), with: .automatic)
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .details:   return 3
        case .tourPars:  return isAccessibilityTextSize ? 19 : 2  // row 0 = fill from library
        case .settings:  return 4
        case .scale:     return 5
        case .createBtn: return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .details:   return "Event Details"
        case .tourPars:  return "Tour Course Pars"
        case .settings:  return "Tournament"
        case .scale:     return "Points Scale"
        case .createBtn: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .tourPars:  return isAccessibilityTextSize ? nil : "Tap a hole to change its par."
        case .scale:     return "Par = 1 point. Each stroke better = +1. Bogey or worse = 0."
        default:         return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {
        case .details:
            let cell = tableView.dequeueReusableCell(withIdentifier: TextFieldCell.reuseID, for: indexPath) as! TextFieldCell
            cell.configure(label: detailsLabels[indexPath.row]) { [weak self] text in
                guard let self else { return }
                switch indexPath.row {
                case 0: self.eventName      = text
                case 1: self.tourEventName  = text
                case 2: self.tourCourseName = text
                default: break
                }
            }
            return cell

        case .tourPars:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
                cell.textLabel?.text = "Fill from course library"
                cell.accessoryType   = .disclosureIndicator
                cell.selectionStyle  = .default
                return cell
            }
            if isAccessibilityTextSize {
                let holeIndex = indexPath.row - 1  // rows 1–18 → holes 0–17
                let cell = tableView.dequeueReusableCell(withIdentifier: HoleParRowCell.reuseID, for: indexPath) as! HoleParRowCell
                cell.configure(holeNumber: holeIndex + 1, par: tourPars[holeIndex]) { [weak self] par in
                    self?.tourPars[holeIndex] = par
                }
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: ParGridCell.reuseID, for: indexPath) as! ParGridCell
                cell.configure(pars: tourPars) { [weak self] updated in
                    self?.tourPars = updated
                }
                return cell
            }

        case .settings:
            switch indexPath.row {
            case settingsRowCounting:
                let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
                cell.textLabel?.text = "Counts"
                let sc = UISegmentedControl(items: ["Saturday", "Sunday", "Both"])
                sc.selectedSegmentIndex = ["sat","sun","both"].firstIndex(of: countingRounds) ?? 0
                sc.addTarget(self, action: #selector(countingChanged(_:)), for: .valueChanged)
                cell.accessoryView = sc
                cell.selectionStyle = .none
                return cell
            case settingsRowWindowStart:
                let cell = tableView.dequeueReusableCell(withIdentifier: DatePickerCell.reuseID, for: indexPath) as! DatePickerCell
                cell.configure(title: "Window opens", date: playWindowStart) { [weak self] d in
                    guard let self else { return }
                    self.playWindowStart = d
                    if d > self.playWindowEnd { self.playWindowEnd = d }
                }
                return cell
            case settingsRowWindowEnd:
                let cell = tableView.dequeueReusableCell(withIdentifier: DatePickerCell.reuseID, for: indexPath) as! DatePickerCell
                cell.configure(title: "Window closes", date: playWindowEnd, minimumDate: playWindowStart) { [weak self] d in
                    self?.playWindowEnd = d
                }
                return cell
            default:
                let cell = tableView.dequeueReusableCell(withIdentifier: StepperCell.reuseID, for: indexPath) as! StepperCell
                cell.configure(title: "Max Entries", value: Double(maxEntries), min: 2, max: 200, step: 1) { [weak self] v in
                    self?.maxEntries = Int(v)
                }
                return cell
            }

        case .scale:
            let cell = tableView.dequeueReusableCell(withIdentifier: StepperCell.reuseID, for: indexPath) as! StepperCell
            let scaleValues = [pointsScale.bogeyOrWorse, pointsScale.par, pointsScale.birdie,
                               pointsScale.eagle, pointsScale.albatross]
            cell.configure(title: scaleRows[indexPath.row], value: Double(scaleValues[indexPath.row]), min: 0, max: 10, step: 1) { [weak self] v in
                guard let self else { return }
                let iv = Int(v)
                switch indexPath.row {
                case 0: self.pointsScale.bogeyOrWorse = iv
                case 1: self.pointsScale.par          = iv
                case 2: self.pointsScale.birdie       = iv
                case 3: self.pointsScale.eagle        = iv
                case 4: self.pointsScale.albatross    = iv
                default: break
                }
            }
            return cell

        case .createBtn:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Create Tournament & Share Code"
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
        if indexPath.section == Section.createBtn.rawValue {
            createTapped(); return
        }
        if indexPath.section == Section.tourPars.rawValue && indexPath.row == 0 {
            fillFromLibraryTapped(); return
        }
    }

    // MARK: - Actions

    @objc private func cancelTapped() {
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func countingChanged(_ sc: UISegmentedControl) {
        countingRounds = ["sat","sun","both"][sc.selectedSegmentIndex]
        let (s, e) = PickAProValidator.defaultPlayWindow(countingRounds: countingRounds)
        playWindowStart = s; playWindowEnd = e
        tableView.reloadRows(at: [
            IndexPath(row: settingsRowWindowStart, section: Section.settings.rawValue),
            IndexPath(row: settingsRowWindowEnd,   section: Section.settings.rawValue),
        ], with: .none)
    }

    private func fillFromLibraryTapped() {
        view.endEditing(true)
        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let picker = sb.instantiateViewController(withIdentifier: "CoursePickerVC")
                as? CoursePickerViewController else { return }
        picker.hidesCreateCustomCourse = false
        picker.onPickCourse = { [weak self] id in
            guard let self, let course = CourseLibrary.shared.get(id: id) else { return }
            self.tourPars = course.pars
            self.tableView.reloadSections(IndexSet(integer: Section.tourPars.rawValue), with: .none)
            self.navigationController?.popViewController(animated: true)
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    private func createTapped() {
        view.endEditing(true)
        if let error = PickAProValidator.validateCreate(
            name: eventName,
            tourCourseName: tourCourseName,
            tourPars: tourPars
        ) {
            showAlert(error); return
        }
        let spinner = UIAlertController(title: nil, message: "Creating tournament…", preferredStyle: .alert)
        present(spinner, animated: true)
        Task {
            do {
                let record = try await SupabaseService.shared.createPickAProTournament(
                    name: eventName.trimmingCharacters(in: .whitespaces),
                    tourEventName: tourEventName.trimmingCharacters(in: .whitespaces),
                    tourCourseName: tourCourseName.trimmingCharacters(in: .whitespaces),
                    tourPars: tourPars,
                    countingRounds: countingRounds,
                    pointsScale: pointsScale,
                    maxEntries: maxEntries,
                    playWindowStart: PickAProValidator.formatDate(self.playWindowStart),
                    playWindowEnd:   PickAProValidator.formatDate(self.playWindowEnd)
                )
                await MainActor.run {
                    spinner.dismiss(animated: false) {
                        if let onCreated = self.onCreated {
                            onCreated(record)
                        } else {
                            let fieldVC = PickAProFieldViewController(event: record)
                            guard let nav = self.navigationController else { return }
                            var stack = nav.viewControllers
                            stack[stack.count - 1] = fieldVC
                            nav.setViewControllers(stack, animated: true)
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    spinner.dismiss(animated: false) {
                        self.showAlert(error.localizedDescription)
                    }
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

// MARK: - ParHoleButton

private final class ParHoleButton: UIControl {
    private let holeLabel = UILabel()
    private let parLabel  = UILabel()

    init(holeNumber: Int) {
        super.init(frame: .zero)

        holeLabel.text          = "\(holeNumber)"
        holeLabel.font          = .preferredFont(forTextStyle: .caption2)
        holeLabel.adjustsFontForContentSizeCategory = true
        holeLabel.adjustsFontSizeToFitWidth = true
        holeLabel.minimumScaleFactor        = 0.6
        holeLabel.textAlignment             = .center
        holeLabel.textColor                 = .secondaryLabel
        holeLabel.isUserInteractionEnabled  = false

        parLabel.font          = UIFont.preferredFont(forTextStyle: .headline)
        parLabel.adjustsFontForContentSizeCategory = true
        parLabel.textAlignment = .center
        parLabel.isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [holeLabel, parLabel])
        stack.axis      = .vertical
        stack.alignment = .center
        stack.spacing   = 1
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
        ])

        layer.cornerRadius  = 7
        layer.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.55 : 1.0 } }

    func setPar(_ par: Int) {
        parLabel.text   = "\(par)"
        backgroundColor = par == 3 ? UIColor.systemGreen.withAlphaComponent(0.25)
                        : par == 5 ? UIColor.systemBlue.withAlphaComponent(0.20)
                        : UIColor.systemFill
    }
}

// MARK: - ParGridCell

final class ParGridCell: UITableViewCell {
    static let reuseID = "ParGridCell"

    private var pars: [Int] = Array(repeating: 4, count: 18)
    private var holeButtons: [ParHoleButton] = []
    private var onChange: (([Int]) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        buildGrid()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func buildGrid() {
        let outerStack = UIStackView()
        outerStack.axis    = .vertical
        outerStack.spacing = 8
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(outerStack)
        NSLayoutConstraint.activate([
            outerStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            outerStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            outerStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            outerStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
        ])

        for nine in 0..<2 {
            let groupStack = UIStackView()
            groupStack.axis    = .vertical
            groupStack.spacing = 4

            let nineLabel = UILabel()
            nineLabel.text          = nine == 0 ? "Front 9" : "Back 9"
            nineLabel.font          = .preferredFont(forTextStyle: .caption1)
            nineLabel.adjustsFontForContentSizeCategory = true
            nineLabel.textColor     = .secondaryLabel
            groupStack.addArrangedSubview(nineLabel)

            let rowStack = UIStackView()
            rowStack.axis         = .horizontal
            rowStack.spacing      = 4
            rowStack.distribution = .fillEqually

            for col in 0..<9 {
                let hole = nine * 9 + col
                let btn  = ParHoleButton(holeNumber: hole + 1)
                btn.tag  = hole
                btn.addTarget(self, action: #selector(holeTapped(_:)), for: .touchUpInside)
                holeButtons.append(btn)
                rowStack.addArrangedSubview(btn)
            }
            groupStack.addArrangedSubview(rowStack)
            outerStack.addArrangedSubview(groupStack)
        }
    }

    func configure(pars: [Int], onChange: @escaping ([Int]) -> Void) {
        self.pars     = pars
        self.onChange = onChange
        refreshButtons()
    }

    private func refreshButtons() {
        for btn in holeButtons { btn.setPar(pars[btn.tag]) }
    }

    @objc private func holeTapped(_ sender: ParHoleButton) {
        let h    = sender.tag
        pars[h]  = PickAProValidator.cycleMemberPar(pars[h])
        sender.setPar(pars[h])
        onChange?(pars)
    }
}

// MARK: - HoleParRowCell  (accessibility text size fallback)

private final class HoleParRowCell: UITableViewCell {
    static let reuseID = "HoleParRowCell"
    private let holeLabel  = UILabel()
    private let parControl = UISegmentedControl(items: ["3", "4", "5"])
    private var onChange: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        holeLabel.font = .preferredFont(forTextStyle: .body)
        holeLabel.adjustsFontForContentSizeCategory = true
        holeLabel.setContentHuggingPriority(.required, for: .horizontal)
        holeLabel.translatesAutoresizingMaskIntoConstraints = false

        parControl.translatesAutoresizingMaskIntoConstraints = false
        parControl.addTarget(self, action: #selector(parChanged), for: .valueChanged)

        contentView.addSubview(holeLabel)
        contentView.addSubview(parControl)
        NSLayoutConstraint.activate([
            holeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            holeLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            parControl.leadingAnchor.constraint(equalTo: holeLabel.trailingAnchor, constant: 16),
            parControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            parControl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            parControl.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(holeNumber: Int, par: Int, onChange: @escaping (Int) -> Void) {
        holeLabel.text               = "Hole \(holeNumber)"
        parControl.selectedSegmentIndex = par - 3  // 3→0, 4→1, 5→2
        self.onChange                = onChange
    }

    @objc private func parChanged() { onChange?(parControl.selectedSegmentIndex + 3) }
}

// MARK: - TextFieldCell

private final class TextFieldCell: UITableViewCell {
    static let reuseID = "TextFieldCell"
    private let titleLabel = UILabel()
    private let field      = UITextField()
    private var onChange: ((String) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        titleLabel.font = .systemFont(ofSize: 17)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        field.clearButtonMode = .whileEditing
        field.textAlignment   = .right
        field.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        field.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(titleLabel)
        contentView.addSubview(field)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            field.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            field.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            field.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(label: String, placeholder: String = "", onChange: @escaping (String) -> Void) {
        titleLabel.text   = label
        field.placeholder = placeholder.isEmpty ? label : placeholder
        self.onChange     = onChange
        field.text        = ""
    }

    @objc private func textChanged() { onChange?(field.text ?? "") }
}

// MARK: - StepperCell

private final class StepperCell: UITableViewCell {
    static let reuseID = "StepperCell"
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let stepper    = UIStepper()
    private var onChange: ((Double) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .medium)
        valueLabel.textColor = .secondaryLabel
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

    func configure(title: String, value: Double, min: Double, max: Double, step: Double, onChange: @escaping (Double) -> Void) {
        titleLabel.text = title
        stepper.minimumValue = min
        stepper.maximumValue = max
        stepper.stepValue = step
        stepper.value = value
        valueLabel.text = Int(value) == Int(value) ? "\(Int(value))" : "\(value)"
        self.onChange = onChange
    }

    @objc private func stepperChanged() {
        let v = stepper.value
        valueLabel.text = Int(v) == Int(v) ? "\(Int(v))" : "\(v)"
        onChange?(v)
    }
}

// MARK: - DatePickerCell

private final class DatePickerCell: UITableViewCell {
    static let reuseID = "DatePickerCell"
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

    func configure(title: String, date: Date, minimumDate: Date? = nil, onChange: @escaping (Date) -> Void) {
        titleLabel.text = title
        picker.date = date
        picker.minimumDate = minimumDate
        self.onChange = onChange
    }

    @objc private func pickerChanged() { onChange?(picker.date) }
}
