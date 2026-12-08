import UIKit
import MessageUI

final class CourseSetupViewController: UIViewController, MFMailComposeViewControllerDelegate {

    // MARK: - Outlets

    @IBOutlet private weak var courseLabel: UILabel!
    @IBOutlet private var parFields: [UITextField]!   // tags 0...(STANDARD_HOLES-1)
    @IBOutlet private var hcFields:  [UITextField]!   // tags 0...(STANDARD_HOLES-1)
    @IBOutlet private weak var instructionLabel: UILabel!

    // MARK: - Inputs

    /// If set by CoursePicker (Edit), we load that course.
    var loadCourseID: UUID?

    /// When true, pre-fill holes with Biltmore template data; course name stays blank.
    var prefillTemplate: Bool = false

    // MARK: - State

    private var activeCourseID: UUID?
    // Holds a course loaded via loadCourseID that hasn't been confirmed yet.
    private var pendingCourse: CourseProfile?
    private let playButton = UIButton(type: .system)
    private var isNineHoleMode: Bool = false
    private let nineHoleSwitch = UISwitch()
    private let nineHoleRow = UIView()
    // Programmatic scroll view wrappers (set up in insertScrollView)
    private var scrollContentView: UIView!
    private var gridContainer: UIView!

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        hideKeyboardWhenTappedAround()
        wirePopupOnInstructionLabel()
        // insertScrollView must run before setupPlayButton/setupNineHoleRow so it only
        // captures the storyboard subviews into the scroll content view.
        insertScrollView()
        setupPlayButton()   // pinned to self.view, stays outside the scroll view
        setupNineHoleRow()  // added to scrollContentView, anchored to gridContainer

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Save",
            style: .done,
            target: self,
            action: #selector(saveCourseTapped)
        )
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Tee Sets",
            style: .plain,
            target: self,
            action: #selector(teeSetsTapped)
        )

        CourseLibrary.shared.seedIfNeeded()
        loadInitialCourse()
        updateCourseLabel()
        if prefillTemplate { title = "Boilerplate" }
        startInstructionGlow()
    }

    private func setupPlayButton() {
        var cfg = UIButton.Configuration.filled()
        cfg.title = "Play This Course"
        cfg.cornerStyle = .large
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 24, bottom: 14, trailing: 24)
        playButton.configuration = cfg
        playButton.addTarget(self, action: #selector(playThisCourseTapped), for: .touchUpInside)
        playButton.isHidden = true
        playButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(playButton)
        NSLayoutConstraint.activate([
            playButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            playButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            playButton.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 40),
            playButton.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -40),
        ])
    }

    // Wraps all storyboard content in a scroll view so it doesn't clip at large text sizes.
    // Must be called before setupPlayButton/setupNineHoleRow (captures current subviews only).
    private func insertScrollView() {
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        scrollContentView = UIView()
        scrollContentView.translatesAutoresizingMaskIntoConstraints = false

        // Move all storyboard-placed views (instructionLabel, courseLabel, grid elements)
        // into scrollContentView. Their frames are relative to scrollContentView (which
        // starts at 0,0), so visual positions are unchanged. The autoresizing masks or
        // direct frame values re-anchor to the new parent automatically.
        for sv in view.subviews {
            sv.removeFromSuperview()
            scrollContentView.addSubview(sv)
        }

        scrollView.addSubview(scrollContentView)
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            scrollContentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            scrollContentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            scrollContentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            scrollContentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            scrollContentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            // At least as tall as the visible area (avoids unnecessary scrolling at default size).
            scrollContentView.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor),
        ])

        // Fix instruction label: unlimited lines + Dynamic Type, anchored to top of content.
        instructionLabel.numberOfLines = 0
        instructionLabel.font = .preferredFont(forTextStyle: .callout)
        instructionLabel.adjustsFontForContentSizeCategory = true
        instructionLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            instructionLabel.topAnchor.constraint(equalTo: scrollContentView.topAnchor, constant: 16),
            instructionLabel.leadingAnchor.constraint(equalTo: scrollContentView.leadingAnchor, constant: 16),
            instructionLabel.trailingAnchor.constraint(equalTo: scrollContentView.trailingAnchor, constant: -16),
        ])

        // courseLabel: free from fixed frame; will be re-anchored in setupNineHoleRow.
        courseLabel.translatesAutoresizingMaskIntoConstraints = false
        courseLabel.adjustsFontForContentSizeCategory = true

        buildGridContainer()
    }

    // Collects all fixed-frame grid elements into a single auto-layout container that
    // sits immediately below the instruction label, keeping the grid intact as a unit.
    private func buildGridContainer() {
        // The storyboard grid occupies y = 263…608 (345 pt tall).
        let gridMinY: CGFloat = 263
        let gridHeight: CGFloat = 345   // 608 - 263

        gridContainer = UIView()
        gridContainer.translatesAutoresizingMaskIntoConstraints = false

        // Everything that is neither the instruction label nor the course label is a grid element.
        let gridViews = scrollContentView.subviews.filter { $0 !== instructionLabel && $0 !== courseLabel }
        for gv in gridViews {
            let orig = gv.frame
            gv.removeFromSuperview()
            // Shift y so the grid's top (originally at 263) becomes 0 inside gridContainer.
            gv.frame = CGRect(x: orig.minX, y: orig.minY - gridMinY, width: orig.width, height: orig.height)
            gridContainer.addSubview(gv)
        }

        scrollContentView.addSubview(gridContainer)
        NSLayoutConstraint.activate([
            gridContainer.topAnchor.constraint(equalTo: instructionLabel.bottomAnchor, constant: 16),
            gridContainer.leadingAnchor.constraint(equalTo: scrollContentView.leadingAnchor),
            gridContainer.trailingAnchor.constraint(equalTo: scrollContentView.trailingAnchor),
            gridContainer.heightAnchor.constraint(equalToConstant: gridHeight),
        ])
    }

    private func setupNineHoleRow() {
        let label = UILabel()
        label.text = "9-hole course"
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label

        nineHoleSwitch.addTarget(self, action: #selector(nineHoleSwitchChanged), for: .valueChanged)

        let stack = UIStackView(arrangedSubviews: [label, nineHoleSwitch])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center

        nineHoleRow.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        nineHoleRow.addSubview(stack)
        scrollContentView.addSubview(nineHoleRow)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: nineHoleRow.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: nineHoleRow.trailingAnchor),
            stack.topAnchor.constraint(equalTo: nineHoleRow.topAnchor),
            stack.bottomAnchor.constraint(equalTo: nineHoleRow.bottomAnchor),

            // Pin the row directly below the grid container (never overlaps).
            nineHoleRow.topAnchor.constraint(equalTo: gridContainer.bottomAnchor, constant: 8),
            nineHoleRow.leadingAnchor.constraint(equalTo: scrollContentView.leadingAnchor, constant: 36),
            nineHoleRow.trailingAnchor.constraint(lessThanOrEqualTo: scrollContentView.trailingAnchor, constant: -20),

            // courseLabel sits below the toggle row.
            courseLabel.centerXAnchor.constraint(equalTo: scrollContentView.centerXAnchor),
            courseLabel.leadingAnchor.constraint(greaterThanOrEqualTo: scrollContentView.leadingAnchor, constant: 16),
            courseLabel.topAnchor.constraint(equalTo: nineHoleRow.bottomAnchor, constant: 8),

            // scrollContentView extends past courseLabel so the bottom padding is scrollable.
            scrollContentView.bottomAnchor.constraint(greaterThanOrEqualTo: courseLabel.bottomAnchor, constant: 60),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        CourseLibrary.shared.seedIfNeeded()
        updateCourseLabel()
    }

    // MARK: - Initial Load

    private func loadInitialCourse() {
        if prefillTemplate {
            applyToUIAndModel(pars: Array(BILTMORE_CC_PARS), hcs: Array(BILTMORE_CC_HCS))
            activeCourseID = nil
            GameManager.shared.update { g in g.course.name = "" }
            return
        }

        if let id = loadCourseID, let c = CourseLibrary.shared.get(id: id) {
            if id == CourseLibrary.shared.selectedCourseID {
                // Already the active course — no confirmation needed.
                setActiveCourse(c)
            } else {
                // Different course: show scorecard read-only, let user confirm via play button.
                activeCourseID = c.id
                applyToUIOnly(pars: c.pars, hcs: c.hcs)
                pendingCourse = c
                playButton.isHidden = false
                isNineHoleMode = c.isNineHole
                nineHoleSwitch.isOn = isNineHoleMode
                updateNineHoleModeUI()
            }
            return
        }

        if let id = CourseLibrary.shared.selectedCourseID,
           let c = CourseLibrary.shared.get(id: id) {
            setActiveCourse(c)
            return
        }

        // No prior pick — default to WolfMore
        if let wm = CourseLibrary.shared.wolfMore() {
            setActiveCourse(wm)
        } else {
            applyToUIAndModel(pars: WOLFMORE_PARS, hcs: WOLFMORE_HCS)
            activeCourseID = nil
        }
    }

    private func setActiveCourse(_ c: CourseProfile) {
        activeCourseID = c.id
        applyToUIAndModel(pars: c.pars, hcs: c.hcs)
        GameManager.shared.update { g in
            g.course.name    = c.name
            g.course.id      = c.id
            g.course.teeSets = c.teeSets ?? []
            g.playerTeeSetIndex = Array(repeating: 0, count: WOLF_MAX_PLAYERS)
        }
        CourseLibrary.shared.selectedCourseID = c.id
        isNineHoleMode = c.isNineHole
        nineHoleSwitch.isOn = isNineHoleMode
        updateNineHoleModeUI()
    }

    private func matchCourseToCurrentGame() -> CourseProfile? {
        guard let g = GameManager.shared.currentGame else { return nil }
        let curPars = Array(g.course.pars.prefix(STANDARD_HOLES))
        let curHCs  = Array(g.course.holeHandicaps.prefix(STANDARD_HOLES))

        return CourseLibrary.shared.courses.first(where: {
            Array($0.pars.prefix(STANDARD_HOLES)) == curPars &&
            Array($0.hcs.prefix(STANDARD_HOLES))  == curHCs
        })
    }

    // MARK: - 9-Hole Toggle

    @objc private func nineHoleSwitchChanged() {
        isNineHoleMode = nineHoleSwitch.isOn
        updateNineHoleModeUI()
    }

    private func updateNineHoleModeUI() {
        let parSorted = parFields.sorted { $0.tag < $1.tag }
        let hcSorted  = hcFields.sorted  { $0.tag < $1.tag }
        for i in 9..<STANDARD_HOLES {
            parSorted[safe: i]?.isEnabled = !isNineHoleMode
            parSorted[safe: i]?.alpha     = isNineHoleMode ? 0.3 : 1.0
            hcSorted[safe: i]?.isEnabled  = !isNineHoleMode
            hcSorted[safe: i]?.alpha      = isNineHoleMode ? 0.3 : 1.0
        }
    }

    // MARK: - Play / Save

    @objc private func playThisCourseTapped() {
        guard let c = pendingCourse else { return }
        let roundInProgress = GameManager.shared.currentGame?.holeCommitted.contains(true) == true
        if roundInProgress {
            let alert = UIAlertController(
                title: "Change Course?",
                message: "A round is in progress. Changing the course updates pars and handicaps but does not undo scores already entered.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Change Course", style: .destructive) { [weak self] _ in
                guard let self else { return }
                self.pendingCourse = nil
                self.playButton.isHidden = true
                self.setActiveCourse(c)
                self.updateCourseLabel()
            })
            present(alert, animated: true)
        } else {
            pendingCourse = nil
            playButton.isHidden = true
            setActiveCourse(c)
            updateCourseLabel()
        }
    }

    @objc private func saveCourseTapped() {
        view.endEditing(true)
        promptSaveCurrentAsNew()
    }

    private func promptSaveCurrentAsNew() {
        let (pars, hcs) = readFields()

        // Block invalid pars before showing the save dialog.
        if let err = CourseValidator.validate(pars: pars, handicaps: hcs) {
            if case .invalidPar(let hole, let par) = err {
                let alert = UIAlertController(
                    title: "Invalid Par",
                    message: "Hole \(hole) has par \(par). Par must be between 3 and 7.",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
                return
            }
        }

        let warnings = CourseValidator.warnings(pars: pars, handicaps: hcs)
        let warningNote = warnings.contains(.highPar)
            ? "\n\n⚠︎ One or more holes have par 6 or 7 — double-check for typos."
            : ""

        let ac = UIAlertController(
            title: "Save Course",
            message: "Enter course details\(warningNote)",
            preferredStyle: .alert
        )

        // 1) Name
        ac.addTextField { tf in
            tf.placeholder = "Course name (e.g., Sea Island — Seaside)"
            tf.autocapitalizationType = .words
            tf.clearButtonMode = .whileEditing
        }

        // 2) Country
        ac.addTextField { tf in
            tf.placeholder = "Country (default: USA)"
            tf.autocapitalizationType = .words
            tf.clearButtonMode = .whileEditing
            tf.text = "USA"
        }

        // 3) State / Region
        ac.addTextField { tf in
            tf.placeholder = "State / Region (e.g., IL, GA, County Down)"
            tf.autocapitalizationType = .words
            tf.clearButtonMode = .whileEditing
        }

        // 4) Type
        ac.addTextField { tf in
            tf.placeholder = "Type (Private / Resort / Daily-Fee / Municipal)"
            tf.autocapitalizationType = .words
            tf.clearButtonMode = .whileEditing
        }

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        ac.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let self else { return }

            let tfs = ac.textFields ?? []

            let nameRaw = tfs[safe: 0]?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let countryRaw = tfs[safe: 1]?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let stateRaw = tfs[safe: 2]?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let typeRaw = tfs[safe: 3]?.text?.trimmingCharacters(in: .whitespacesAndNewlines)

            let name = (nameRaw?.isEmpty == false) ? nameRaw! : "Unnamed Course"
            let country = (countryRaw?.isEmpty == false) ? countryRaw! : "USA"
            let state = (stateRaw?.isEmpty == false) ? stateRaw : nil
            let type = (typeRaw?.isEmpty == false) ? typeRaw : nil

            // IMPORTANT: use memberwise init so it always compiles
            let newCourse = CourseProfile(
                id: UUID(),
                name: name,
                pars: pars,
                hcs: hcs,
                tees: nil,
                country: country,
                state: state,
                architect: nil,
                type: type,
                teeSets: GameManager.shared.currentGame?.course.teeSets ?? []
            )

            CourseLibrary.shared.upsert(newCourse)

            self.activeCourseID = newCourse.id
            CourseLibrary.shared.selectedCourseID = newCourse.id

            self.applyToUIAndModel(pars: newCourse.pars, hcs: newCourse.hcs)
            self.updateCourseLabel()

            UINotificationFeedbackGenerator().notificationOccurred(.success)

            self.promptShareCourse(newCourse)
        })

        present(ac, animated: true)
    }

    // MARK: - Course sharing

    private func promptShareCourse(_ course: CourseProfile) {
        let ac = UIAlertController(
            title: "Join the WolfMore Community! 🏌️",
            message: "Help fellow golfers by sharing \(course.name) with the WolfMore community. We'll add it to the app so everyone can play it!",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Maybe later", style: .cancel))
        ac.addAction(UIAlertAction(title: "Yes, I want to help!", style: .default) { [weak self] _ in
            self?.promptShareDetails(course)
        })
        present(ac, animated: true)
    }

    private func promptShareDetails(_ course: CourseProfile) {
        let form = UIAlertController(
            title: "You're a WolfMore Legend! 🏆",
            message: "We'll notify you when \(course.name) goes live for all users.",
            preferredStyle: .alert
        )
        form.addTextField { tf in
            tf.placeholder = "Name (optional)"
            tf.autocapitalizationType = .words
        }
        form.addTextField { tf in
            tf.placeholder = "Email — so we can notify you when your course goes live"
            tf.keyboardType = .emailAddress
            tf.autocapitalizationType = .none
        }
        form.addTextField { tf in
            tf.placeholder = "Notes — private club? recent changes? let us know"
        }
        form.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        form.addAction(UIAlertAction(title: "Submit to WolfMore", style: .default) { [weak self] _ in
            guard let self else { return }
            let tfs = form.textFields ?? []
            let submitterName  = tfs[safe: 0]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let submitterEmail = tfs[safe: 1]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let notes          = tfs[safe: 2]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.sendCourseEmail(course, submitterName: submitterName,
                                 submitterEmail: submitterEmail, notes: notes)
        })
        present(form, animated: true)
    }

    private func sendCourseEmail(_ course: CourseProfile,
                                 submitterName: String,
                                 submitterEmail: String,
                                 notes: String) {
        guard MFMailComposeViewController.canSendMail() else {
            let ac = UIAlertController(
                title: "Mail Unavailable",
                message: "Please email course details to coursemanagement@wolfmore.com",
                preferredStyle: .alert
            )
            ac.addAction(UIAlertAction(title: "OK", style: .default))
            present(ac, animated: true)
            return
        }

        let pars = course.pars.prefix(18).enumerated()
            .map { "H\($0.offset + 1): \($0.element)" }.joined(separator: "  ")
        let hcs = course.hcs.prefix(18).enumerated()
            .map { "H\($0.offset + 1): \($0.element)" }.joined(separator: "  ")

        var body = """
        Course Name: \(course.name)
        Country: \(course.country ?? "USA")
        State / Region: \(course.state ?? "")
        Type: \(course.type ?? "")
        Address: \(course.address ?? "")

        Pars (holes 1–18):
        \(pars)

        Handicap Ratings (holes 1–18):
        \(hcs)
        """

        if !submitterName.isEmpty   { body += "\n\nSubmitted by: \(submitterName)" }
        if !submitterEmail.isEmpty  { body += "\nEmail: \(submitterEmail)" }
        if !notes.isEmpty           { body += "\n\nNotes: \(notes)" }

        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = self
        composer.setToRecipients(["coursemanagement@wolfmore.com"])
        composer.setSubject("New Course Submission: \(course.name)")
        composer.setMessageBody(body, isHTML: false)
        present(composer, animated: true)
    }

    func mailComposeController(_ controller: MFMailComposeViewController,
                               didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
    }

    // MARK: - Label

    private func updateCourseLabel() {
        if prefillTemplate {
            courseLabel.text = "Boilerplate"
            return
        }
        CourseLibrary.shared.seedIfNeeded()

        // prefer the active course id
        if let id = activeCourseID, let c = CourseLibrary.shared.get(id: id) {
            let isHome = (ProfileStore.homeCourseID == id.uuidString)
            courseLabel.text = isHome ? "Course: ⭐ \(c.name)" : "Course: \(c.name)"
            return
        }

        // otherwise infer from current game
        if let inferred = matchCourseToCurrentGame() {
            let isHome = (ProfileStore.homeCourseID == inferred.id.uuidString)
            courseLabel.text = isHome ? "Course: ⭐ \(inferred.name)" : "Course: \(inferred.name)"
            return
        }

        courseLabel.text = "Course: Custom"
    }

    // MARK: - Read / Write UI <-> Model

    private func applyToUIAndModel(pars: [Int], hcs: [Int]) {
        let p = Array(pars.prefix(STANDARD_HOLES))
        let h = Array(hcs.prefix(STANDARD_HOLES))

        let parSorted = parFields.sorted { $0.tag < $1.tag }
        let hcSorted  = hcFields.sorted  { $0.tag < $1.tag }

        for i in 0..<min(p.count, parSorted.count) { parSorted[i].text = "\(p[i])" }
        for i in p.count..<min(STANDARD_HOLES, parSorted.count) { parSorted[i].text = "" }
        for i in 0..<min(h.count, hcSorted.count) { hcSorted[i].text = "\(h[i])" }
        for i in h.count..<min(STANDARD_HOLES, hcSorted.count) { hcSorted[i].text = "" }

        GameManager.shared.update { g in
            g.course.pars = p
            g.course.holeHandicaps = h
            g.hole = min(max(g.hole, 0), 17)
        }
    }

    // Populates the par/HC grid for preview only — does NOT write to GameManager or
    // selectedCourseID. Used when a different course is loaded via loadCourseID before
    // the user confirms they want to play it.
    private func applyToUIOnly(pars: [Int], hcs: [Int]) {
        let p = Array(pars.prefix(STANDARD_HOLES))
        let h = Array(hcs.prefix(STANDARD_HOLES))

        let parSorted = parFields.sorted { $0.tag < $1.tag }
        let hcSorted  = hcFields.sorted  { $0.tag < $1.tag }

        for i in 0..<min(p.count, parSorted.count) { parSorted[i].text = "\(p[i])" }
        for i in p.count..<min(STANDARD_HOLES, parSorted.count) { parSorted[i].text = "" }
        for i in 0..<min(h.count, hcSorted.count) { hcSorted[i].text = "\(h[i])" }
        for i in h.count..<min(STANDARD_HOLES, hcSorted.count) { hcSorted[i].text = "" }
    }

    private func readFields() -> (pars: [Int], hcs: [Int]) {
        let holeCount = isNineHoleMode ? 9 : STANDARD_HOLES
        let parSorted = parFields.sorted { $0.tag < $1.tag }.prefix(holeCount)
        let hcSorted  = hcFields.sorted  { $0.tag < $1.tag }.prefix(holeCount)

        let pars = parSorted.map { max(3, min(9, Int($0.text ?? "") ?? 4)) }
        let hcs  = hcSorted.map  { max(1, min(holeCount, Int($0.text ?? "") ?? 1)) }

        return (pars, hcs)
    }

    // MARK: - Tee Sets

    // Returns tee sets for the course currently displayed (which may be pending/unconfirmed).
    private var displayedCourseTeesSets: [TeeSet] {
        if let id = activeCourseID, let profile = CourseLibrary.shared.get(id: id) {
            return profile.teeSets ?? []
        }
        return GameManager.shared.currentGame?.course.teeSets ?? []
    }

    // Persists tee sets for the displayed course. If the course is pending (not yet activated
    // in the game), only the library is updated; the in-game course is left unchanged.
    private func saveDisplayedCourseTeesSets(_ teeSets: [TeeSet]) {
        if let id = activeCourseID {
            CourseLibrary.shared.updateTeeSets(teeSets, forCourseID: id)
            pendingCourse?.teeSets = teeSets.isEmpty ? nil : teeSets
        }
        // Only mirror into the live game when this course is already the active one.
        guard pendingCourse == nil else { return }
        GameManager.shared.update { g in g.course.teeSets = teeSets }
    }

    @objc private func teeSetsTapped() {
        let teeSets = displayedCourseTeesSets
        let ac = UIAlertController(title: "Tee Sets", message: teeSets.isEmpty ? "No alternate tee sets saved for this course." : nil, preferredStyle: .actionSheet)
        for ts in teeSets {
            let hcSummary = ts.hcs.prefix(6).map { String($0) }.joined(separator: ",") + (ts.hcs.count > 6 ? "…" : "")
            ac.addAction(UIAlertAction(title: "\(ts.name)  (SI: \(hcSummary))", style: .default) { [weak self] _ in
                self?.manageTeeSet(ts)
            })
        }
        ac.addAction(UIAlertAction(title: "+ Add Tee Set", style: .default) { [weak self] _ in
            self?.addTeeSetFlow()
        })
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = ac.popoverPresentationController {
            pop.barButtonItem = navigationItem.leftBarButtonItem
        }
        present(ac, animated: true)
    }

    private func manageTeeSet(_ ts: TeeSet) {
        let ac = UIAlertController(title: ts.name, message: nil, preferredStyle: .actionSheet)
        ac.addAction(UIAlertAction(title: "Edit", style: .default) { [weak self] _ in
            self?.pushTeeSetEditor(editing: ts)
        })
        ac.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            var teeSets = self.displayedCourseTeesSets
            teeSets.removeAll { $0.id == ts.id }
            self.saveDisplayedCourseTeesSets(teeSets)
            // Reset any in-game player assignments that pointed past the new end of the list.
            if self.pendingCourse == nil {
                GameManager.shared.update { g in
                    for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] != 0 {
                        if g.playerTeeSetIndex[i] - 1 >= g.course.teeSets.count {
                            g.playerTeeSetIndex[i] = 0
                        }
                    }
                }
            }
        })
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = ac.popoverPresentationController {
            pop.barButtonItem = navigationItem.leftBarButtonItem
        }
        present(ac, animated: true)
    }

    private func addTeeSetFlow() {
        pushTeeSetEditor(editing: nil)
    }

    private func pushTeeSetEditor(editing existingTS: TeeSet?) {
        // Default pars/HCs come from the displayed course, which may be pending.
        let defaultPars: [Int]
        let defaultHCs: [Int]
        if let pending = pendingCourse {
            defaultPars = Array(pending.pars.prefix(STANDARD_HOLES))
            defaultHCs  = Array(pending.hcs.prefix(STANDARD_HOLES))
        } else if let g = GameManager.shared.currentGame {
            defaultPars = Array(g.courseParToPass.prefix(STANDARD_HOLES))
            defaultHCs  = Array(g.courseHCToPass.prefix(STANDARD_HOLES))
        } else {
            return
        }

        let editor = TeeSetEditorViewController()
        editor.existingTeeSet = existingTS
        editor.defaultPars = defaultPars
        editor.defaultHCs  = defaultHCs
        editor.onSave = { [weak self] ts in
            guard let self else { return }
            var teeSets = self.displayedCourseTeesSets
            if let idx = teeSets.firstIndex(where: { $0.id == ts.id }) {
                let oldPars = teeSets[idx].pars
                teeSets[idx] = ts
                self.saveDisplayedCourseTeesSets(teeSets)
                // Clear scores for active-game players whose par changed on this tee set.
                if self.pendingCourse == nil {
                    let teeSlot = idx + 1
                    GameManager.shared.update { g in
                        for seat in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[seat] == teeSlot {
                            for h in ts.pars.indices {
                                guard h < oldPars.count, ts.pars[h] != oldPars[h] else { continue }
                                guard h < g.scores[safe: seat]?.count ?? 0 else { continue }
                                g.scores[seat][h] = nil
                                if h < g.holeCommitted.count { g.holeCommitted[h] = false }
                            }
                        }
                    }
                }
            } else {
                teeSets.append(ts)
                self.saveDisplayedCourseTeesSets(teeSets)
            }
        }
        navigationController?.pushViewController(editor, animated: true)
    }

    // MARK: - Home button

    @IBAction func homeButtonTapped(_ sender: UIButton) {
        view.endEditing(true)

        // Only flush the UI fields back to the model when editing the active course.
        // When pendingCourse != nil the display shows a different library course for
        // preview; writing readFields() to GameManager here is what corrupts the
        // active game's pars/HCs while leaving its course name unchanged.
        if pendingCourse == nil {
            let (pars, hcs) = readFields()
            applyToUIAndModel(pars: pars, hcs: hcs)
        }

        navigationController?.popToRootViewController(animated: true)
    }

    // MARK: - Instruction popup + glow

    private func wirePopupOnInstructionLabel() {
        instructionLabel.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(instructionLabelTapped))
        instructionLabel.addGestureRecognizer(tap)
    }

    @objc private func instructionLabelTapped() {
        let ac = UIAlertController(
            title: "How to Edit Pars & HC",
            message: """
            • Tap any PAR box to edit
            • Tap any HC box to edit
            • Tap Save to save as a new course
            """,
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    private var isGlowing = false

    private func startInstructionGlow() {
        guard !isGlowing else { return }
        isGlowing = true

        instructionLabel.superview?.clipsToBounds = false
        instructionLabel.clipsToBounds = false

        instructionLabel.layer.masksToBounds = false
        instructionLabel.layer.shadowOffset = .zero
        instructionLabel.layer.shadowRadius = 6
        instructionLabel.layer.shadowOpacity = 0.0
        instructionLabel.layer.shadowColor = instructionLabel.textColor.cgColor

        let pulse = CABasicAnimation(keyPath: "shadowOpacity")
        pulse.fromValue = 0.0
        pulse.toValue = 0.85
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        instructionLabel.layer.add(pulse, forKey: "glowPulse")
    }

    // MARK: - Keyboard helpers

    private func hideKeyboardWhenTappedAround() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(endEditingNow))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    @objc private func endEditingNow() { view.endEditing(true) }
}
private extension Array {
    subscript(safe i: Int) -> Element? {
        indices.contains(i) ? self[i] : nil
    }
}
