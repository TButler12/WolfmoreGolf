import UIKit

/// Shows holes for a selected OpenGolfAPI course, validates the data, and lets the user add it.
final class CourseImportViewController: UITableViewController {

    weak var delegate: CourseSearchDelegate?

    private let searchResult: OpenGolfSearchResult
    private var holes: [OpenGolfHoleData] = []
    private var validationError: CourseValidationError?
    private var isLoading = true
    // ZIP-corrected state; set after the detail fetch; falls back to searchResult.state.
    private var correctedState: String?
    // User-entered overrides for par and HC, keyed by holeNumber.
    private var manualPars:      [Int: Int] = [:]
    private var manualHandicaps: [Int: Int] = [:]
    private var validationWarnings: [CourseValidationWarning] = []

    private enum Section: Int, CaseIterable {
        case status, holes
    }

    init(searchResult: OpenGolfSearchResult) {
        self.searchResult = searchResult
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = searchResult.name
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        tableView.estimatedRowHeight = 44
        navigationItem.largeTitleDisplayMode = .never

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Add", style: .done, target: self, action: #selector(addTapped))
        navigationItem.rightBarButtonItem?.isEnabled = false

        tableView.tableFooterView = attributionFooter()

        fetchDetail()
    }

    // MARK: - Fetch

    private func fetchDetail() {
        Task {
            do {
                let detail = try await OpenGolfAPIService.shared.courseDetail(courseId: searchResult.id)
                await MainActor.run { self.applyDetail(detail) }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.tableView.reloadData()
                    self.showAlert("Could not load hole data.\n\n\(error.localizedDescription)")
                }
            }
        }
    }

    private func applyDetail(_ detail: OpenGolfCourseDetail) {
        correctedState = ZipStateCorrector.state(forZip: detail.postalCode, fallback: searchResult.state)

        isLoading = false
        holes = detail.holes
        revalidate()
    }

    private func effectivePar(for hole: OpenGolfHoleData) -> Int {
        manualPars[hole.holeNumber] ?? hole.par
    }

    private func effectiveHandicap(for hole: OpenGolfHoleData) -> Int? {
        manualHandicaps[hole.holeNumber] ?? hole.handicapIndex
    }

    private func revalidate() {
        let pars = holes.map { effectivePar(for: $0) }
        let hcs  = holes.map { effectiveHandicap(for: $0) }
        if hcs.allSatisfy({ $0 != nil }) {
            let filled = hcs.map { $0! }
            if let err = CourseValidator.validate(pars: pars, handicaps: filled) {
                validationError = err
                validationWarnings = []
                navigationItem.rightBarButtonItem?.isEnabled = false
            } else {
                validationError = nil
                validationWarnings = CourseValidator.warnings(pars: pars, handicaps: filled)
                navigationItem.rightBarButtonItem?.isEnabled = true
            }
        } else {
            validationError = .missingHandicaps
            validationWarnings = []
            navigationItem.rightBarButtonItem?.isEnabled = false
        }
        tableView.reloadData()
    }

    // MARK: - Add

    @objc private func addTapped() {
        guard validationError == nil, !holes.isEmpty else { return }

        let stateToUse = correctedState ?? searchResult.state

        // Check whether a built-in already covers this course.
        if let existing = matchingBuiltIn(state: stateToUse) {
            let ac = UIAlertController(
                title: "Already in Wolfmore Courses",
                message: "\(existing.name) is already a built-in course.",
                preferredStyle: .alert
            )
            ac.addAction(UIAlertAction(title: "Use Built-in", style: .default) { [weak self] _ in
                self?.delegate?.courseSearchDidImport(existing)
                self?.navigationController?.popToRootViewController(animated: true)
            })
            ac.addAction(UIAlertAction(title: "Import Anyway", style: .default) { [weak self] _ in
                self?.performImport(state: stateToUse)
            })
            present(ac, animated: true)
            return
        }

        performImport(state: stateToUse)
    }

    private func performImport(state: String?) {
        let pars = holes.map { effectivePar(for: $0) }
        let hcs  = holes.map { effectiveHandicap(for: $0)! }

        let profile = CourseLibrary.shared.importOpenGolfCourse(
            apiId:     searchResult.id,
            name:      searchResult.name,
            city:      searchResult.city,
            state:     state,
            country:   searchResult.country,
            pars:      pars,
            handicaps: hcs
        )

        let ac = UIAlertController(
            title: "Course Added",
            message: "\(searchResult.name) is now in My Courses.",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.delegate?.courseSearchDidImport(profile)
            self?.navigationController?.popToRootViewController(animated: true)
        })
        present(ac, animated: true)
    }

    // Returns a built-in course whose normalised name and state match the import candidate.
    private func matchingBuiltIn(state: String?) -> CourseProfile? {
        let normalised = Self.normaliseName(searchResult.name)
        return CourseLibrary.shared.allSorted().first { course in
            guard CourseLibrary.shared.isBuiltIn(id: course.id) else { return false }
            return Self.normaliseName(course.name) == normalised && course.state == state
        }
    }

    // Strips common golf venue suffixes so "Pebble Beach Golf Links" and
    // "Pebble Beach" compare equal.
    static func normaliseName(_ name: String) -> String {
        var n = name.lowercased()
        for suffix in [" golf & country club", " golf and country club",
                       " country club", " golf club", " golf course",
                       " golf links", " golf resort"] {
            if n.hasSuffix(suffix) {
                n = String(n.dropLast(suffix.count))
                break
            }
        }
        return n.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Attribution

    private func attributionFooter() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 44))
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .caption2)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.text = "Golf course data © OpenStreetMap contributors"
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(attributionTapped))
        container.addGestureRecognizer(tap)
        return container
    }

    @objc private func attributionTapped() {
        UIApplication.shared.open(URL(string: "https://www.openstreetmap.org/copyright")!)
    }

    private func showAlert(_ message: String) {
        let ac = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .status: return 1
        case .holes:  return isLoading ? 0 : holes.count
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard Section(rawValue: section) == .holes, !holes.isEmpty else { return nil }
        return "Holes"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        cell.selectionStyle = .none

        switch Section(rawValue: indexPath.section)! {
        case .status:
            var cfg = cell.defaultContentConfiguration()
            if isLoading {
                cfg.text = "Loading holes…"
                cfg.textProperties.color = .secondaryLabel
            } else if validationError == .missingHandicaps {
                cfg.text = "Handicap indexes missing"
                cfg.secondaryText = "Tap holes marked \"HC ?\" to enter each handicap index (1–\(holes.count), no duplicates)"
                cfg.textProperties.color = .systemOrange
            } else if let err = validationError {
                cfg.text = "Cannot import"
                cfg.secondaryText = err.localizedDescription
                cfg.textProperties.color = .systemRed
            } else {
                cfg.text = "\(holes.count) holes — ready to add"
                cfg.textProperties.color = .systemGreen
                var warningParts: [String] = []
                if validationWarnings.contains(.highPar) {
                    warningParts.append("One or more holes have par 6 or 7 — double-check for typos")
                }
                if validationWarnings.contains(.nonStandardNineHoleHandicaps) {
                    warningParts.append("Handicap indexes are non-standard (not 1–9) — OK for 9-hole courses that publish odd or even HC numbers from their 18-hole layout")
                }
                if !warningParts.isEmpty {
                    cfg.secondaryText = warningParts.joined(separator: "\n")
                    cfg.secondaryTextProperties.color = .systemOrange
                }
            }
            cell.contentConfiguration = cfg

        case .holes:
            let hole = holes[indexPath.row]
            var cfg = cell.defaultContentConfiguration()
            let (text, secondary) = Self.holePreviewStrings(
                for: hole, manualPars: manualPars, manualHandicaps: manualHandicaps)
            cfg.text          = text
            cfg.secondaryText = secondary
            if effectiveHandicap(for: hole) == nil {
                cfg.secondaryTextProperties.color = .systemOrange
            }
            cell.selectionStyle = .default
            cell.contentConfiguration = cfg
        }
        return cell
    }

    // Extracted for unit testing: computes the display strings for a hole preview row.
    static func holePreviewStrings(
        for hole: OpenGolfHoleData,
        manualPars: [Int: Int] = [:],
        manualHandicaps: [Int: Int] = [:]
    ) -> (text: String, secondary: String) {
        let effectivePar = manualPars[hole.holeNumber] ?? hole.par
        let parOverridden = manualPars[hole.holeNumber] != nil
        var parts = ["Par \(effectivePar)\(parOverridden ? " ✎" : "")"]
        if let hc = manualHandicaps[hole.holeNumber] ?? hole.handicapIndex {
            let hcOverridden = manualHandicaps[hole.holeNumber] != nil
            parts.append("HC \(hc)\(hcOverridden ? " ✎" : "")")
        } else {
            parts.append("HC ?")
        }
        return (text: "Hole \(hole.holeNumber)", secondary: parts.joined(separator: "  ·  "))
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard Section(rawValue: indexPath.section) == .holes else { return }
        let hole = holes[indexPath.row]
        let maxHC = holes.count == 9 ? 18 : holes.count

        let ac = UIAlertController(
            title: "Edit Hole \(hole.holeNumber)",
            message: nil,
            preferredStyle: .alert
        )
        ac.addTextField { tf in
            tf.keyboardType = .numberPad
            tf.placeholder  = "Par (3–7)"
            tf.text         = "\(self.effectivePar(for: hole))"
        }
        ac.addTextField { tf in
            tf.keyboardType = .numberPad
            tf.placeholder  = "HC index (1–\(maxHC))"
            if let hc = self.effectiveHandicap(for: hole) { tf.text = "\(hc)" }
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Set", style: .default) { [weak self] _ in
            guard let self else { return }
            let parText = ac.textFields?[0].text?.trimmingCharacters(in: .whitespaces) ?? ""
            let hcText  = ac.textFields?[1].text?.trimmingCharacters(in: .whitespaces) ?? ""

            guard let par = Int(parText), (3...7).contains(par) else {
                showAlert("Par must be a number between 3 and 7.")
                return
            }
            if hcText.isEmpty {
                // clearing HC: revert to API value (or leave missing)
                manualHandicaps.removeValue(forKey: hole.holeNumber)
            } else {
                guard let hc = Int(hcText), (1...maxHC).contains(hc) else {
                    showAlert("Handicap index must be a number between 1 and \(maxHC).")
                    return
                }
                manualHandicaps[hole.holeNumber] = hc
            }
            // Store par override only when it differs from the API value
            if par == hole.par {
                manualPars.removeValue(forKey: hole.holeNumber)
            } else {
                manualPars[hole.holeNumber] = par
            }
            revalidate()
        })
        present(ac, animated: true)
    }
}
