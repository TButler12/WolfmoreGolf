import UIKit

final class PlayerSetupViewController: UIViewController, UITextFieldDelegate {

    // MARK: - Outlets (row orders must align by TAG: 0..4)
    @IBOutlet private weak var courseLabel: UILabel!

    @IBOutlet private var nameFields: [UITextField]!
    @IBOutlet private var handicapFields: [UITextField]!
    @IBOutlet private var activeSwitches: [UISwitch]!
    @IBOutlet private var strokeLabels: [UILabel]!

    @IBOutlet private weak var randomizeButton: UIButton!
    @IBOutlet private weak var goToGameButton: UIButton!
   
  
    var isInRoundEdit: Bool = false   // ✅ NEW

    
    var gameData: GameData!

    // Optional
    @IBOutlet private weak var plusPointDollars: UIButton?
    @IBOutlet private weak var minusPointDollars: UIButton?

    // MARK: - Constants
    private let capacity = WOLF_MAX_PLAYERS
    private var maxActive: Int { GameManager.shared.currentGame?.activePlayerLimit ?? MAX_PLAYERS }
    private weak var editStakeLinkButton: UIButton?
    private weak var stablefordToggleSwitch: UISwitch?
    private weak var stablefordSubRow: UIView?
    private weak var stablefordBaselineControl: UISegmentedControl?
    private weak var stablefordCountingControl: UISegmentedControl?
    private weak var gameInfoLabel: UILabel?
    private weak var stakeInfoLabel: UILabel?
    private weak var headerCourseChipLabel: UILabel?
    private weak var headerCourseChipView: UIView?
    private weak var headerGamePillsStack: UIStackView?
    private var editStakeBlinkTimer: Timer?
    private var editStakeBlinkIsGold = false
    private var teeSetButtons: [UIButton] = []
    private var playerRowCards: [UIView] = []
    private weak var teeHdrLabel: UILabel?
    private weak var scrollView: UIScrollView?
    private weak var eventCodeField: UITextField?

    override func viewDidLoad() {
        super.viewDidLoad()

        if GameManager.shared.currentGame == nil {
            if !GameManager.shared.loadLastOpened() { GameManager.shared.startNewGame() }
        }
        GameManager.shared.update { g in self.ensureModelHasCapacity(&g) }
        CourseLibrary.shared.seedIfNeeded()

        // Always sync teeSets from the library — prevents stale tee data from a previous course
        // (e.g., Biltmore Red) bleeding into a game where a different course is active.
        GameManager.shared.update { g in
            if let profile = CourseLibrary.shared.get(id: g.course.id) {
                g.course.teeSets = profile.teeSets ?? []
            } else {
                // Custom course — no library entry; clear any stale tee data.
                g.course.teeSets = []
            }
            // Reset any playerTeeSetIndex that is now out of bounds.
            // Index 0 = Default, 1..setCount = teeSets[0]..teeSets[setCount-1]; > setCount is invalid.
            let setCount = g.course.teeSets.count
            for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                g.playerTeeSetIndex[i] = 0
            }
        }

        // Replace fixed-frame storyboard layout with Dynamic Type–aware layout
        buildDynamicUI()

        normalizeAndTagRows()
        hideExtraRowsBeyondCapacity()
        wireNameFields()
        wireHCFields()
        wireActiveSwitches()

        NotificationCenter.default.addObserver(
            self, selector: #selector(reloadFromModel), name: .reloadUI, object: nil)

        navigationItem.rightBarButtonItem = nil

        updateCourseLabel()
        populateFromModel()
        recalcStrokesFromModel()
        enforceActivationCap()
        updateGoButtonEnabled()
        refreshRandomizeEnabled()
    }

    // MARK: - Dynamic Layout

    private func buildDynamicUI() {
        // Hide every storyboard-placed subview; we take over completely
        view.subviews.forEach { $0.isHidden = true }

        // ── Create new outlet-backed views ────────────────────────────
        var nfs = [UITextField](), hfs = [UITextField]()
        var sws = [UISwitch](),    sls = [UILabel]()

        for i in 0..<capacity {
            let nf = makeEntryField(tag: i)
            nf.returnKeyType = .done
            nf.autocapitalizationType = .words
            nfs.append(nf)

            let hf = makeEntryField(tag: i)
            hf.keyboardType = .numberPad
            hf.textAlignment = .center
            hfs.append(hf)

            let sw = UISwitch()
            sw.tag = i
            sw.onTintColor = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
            sws.append(sw)

            let sl = UILabel()
            sl.tag = i
            sl.font = UIFontMetrics(forTextStyle: .body).scaledFont(
                for: UIFont.systemFont(ofSize: 17),
                maximumPointSize: 24,
                compatibleWith: traitCollection)
            sl.adjustsFontSizeToFitWidth = true
            sl.minimumScaleFactor = 0.6
            sl.textAlignment = .right
            sl.setContentHuggingPriority(.required, for: .horizontal)
            sl.setContentCompressionResistancePriority(.required, for: .horizontal)
            sls.append(sl)
        }

        nameFields     = nfs
        handicapFields = hfs
        activeSwitches = sws
        strokeLabels   = sls

        let goBtn = makeFilledButton(title: "Go To Game", bg: .wolfMoreGreen, fg: .white)
        goBtn.addTarget(self, action: #selector(goToGameTapped(_:)), for: .touchUpInside)
        goToGameButton = goBtn

        let resetBtn = makeOutlinedButton(title: "Reset for New Game")
        resetBtn.addTarget(self, action: #selector(resetGameTapped(_:)), for: .touchUpInside)

        var randCfg = UIButton.Configuration.filled()
        randCfg.image = UIImage(systemName: "shuffle")?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        randCfg.baseBackgroundColor = .systemBackground
        randCfg.baseForegroundColor = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        randCfg.cornerStyle = .large
        randCfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
        randCfg.background.strokeWidth = 1
        randCfg.background.strokeColor = .systemGray3
        let randBtn = UIButton(type: .custom)
        randBtn.translatesAutoresizingMaskIntoConstraints = false
        randBtn.configuration = randCfg
        randBtn.addTarget(self, action: #selector(randomizePlayersTapped(_:)), for: .touchUpInside)
        randBtn.widthAnchor.constraint(equalToConstant: 50).isActive = true
        randomizeButton = randBtn

        // courseLabel is an @IBOutlet wired in the storyboard; it stays retained by the
        // view hierarchy (hidden) — do not reassign it to a local label that has no owner.

        let newGameLabel = UILabel()
        newGameLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        newGameLabel.adjustsFontForContentSizeCategory = true
        newGameLabel.numberOfLines = 0
        newGameLabel.textColor = .secondaryLabel
        gameInfoLabel = newGameLabel

        let newStakeLabel = UILabel()
        newStakeLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        newStakeLabel.adjustsFontForContentSizeCategory = true
        newStakeLabel.numberOfLines = 0
        newStakeLabel.textColor = .secondaryLabel
        stakeInfoLabel = newStakeLabel

        // ── Dark green fixed header ────────────────────────────────────
        let headerView = buildSetupHeader()
        view.addSubview(headerView)
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // ── Scroll + content stack ─────────────────────────────────────
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scrollView = scroll
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let content = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])

        let main = UIStackView()
        main.axis = .vertical
        main.spacing = 10
        main.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(main)
        NSLayoutConstraint.activate([
            main.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            main.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            main.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            main.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -30),
        ])

        // Fixed column widths — wide enough for content, narrow enough to give name room
        let switchColW: CGFloat = 60
        let hcColW: CGFloat     = 50
        let strokeColW: CGFloat = 34
        let teeColW: CGFloat    = 58

        // Header row
        let hdrRow = hRow()
        hdrRow.addArrangedSubview(fixedSpacer(switchColW))
        hdrRow.addArrangedSubview(hdrLabel("Player"))
        let hcH = hdrLabel("HC"); hcH.textAlignment = .center
        hcH.widthAnchor.constraint(equalToConstant: hcColW).isActive = true
        hdrRow.addArrangedSubview(hcH)
        let sH = hdrLabel("S"); sH.textAlignment = .right
        sH.widthAnchor.constraint(equalToConstant: strokeColW).isActive = true
        hdrRow.addArrangedSubview(sH)
        let tHdr = hdrLabel("Tee")
        tHdr.textAlignment = .right
        tHdr.widthAnchor.constraint(equalToConstant: teeColW).isActive = true
        tHdr.isHidden = true
        teeHdrLabel = tHdr
        hdrRow.addArrangedSubview(tHdr)
        main.addArrangedSubview(hdrRow)
        main.addArrangedSubview(hairline())

        // Player rows as white cards
        var tsbs = [UIButton]()
        for i in 0..<capacity {
            let row = hRow()

            let swWrap = UIView()
            swWrap.translatesAutoresizingMaskIntoConstraints = false
            swWrap.widthAnchor.constraint(equalToConstant: switchColW).isActive = true
            let sw = sws[i]
            sw.translatesAutoresizingMaskIntoConstraints = false
            swWrap.addSubview(sw)
            NSLayoutConstraint.activate([
                sw.centerXAnchor.constraint(equalTo: swWrap.centerXAnchor),
                sw.centerYAnchor.constraint(equalTo: swWrap.centerYAnchor),
                swWrap.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            ])

            nfs[i].translatesAutoresizingMaskIntoConstraints = false

            hfs[i].translatesAutoresizingMaskIntoConstraints = false
            hfs[i].widthAnchor.constraint(equalToConstant: hcColW).isActive = true

            sls[i].translatesAutoresizingMaskIntoConstraints = false
            sls[i].widthAnchor.constraint(equalToConstant: strokeColW).isActive = true

            var tCfg = UIButton.Configuration.plain()
            tCfg.baseForegroundColor = .systemBlue
            tCfg.contentInsets = .zero
            tCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
                var a = attrs; a.font = UIFont.systemFont(ofSize: 12, weight: .medium); return a
            }
            let tsBtn = UIButton(configuration: tCfg)
            tsBtn.tag = i
            tsBtn.isHidden = true
            tsBtn.translatesAutoresizingMaskIntoConstraints = false
            tsBtn.widthAnchor.constraint(equalToConstant: teeColW).isActive = true
            tsBtn.addTarget(self, action: #selector(teeSetButtonTapped(_:)), for: .touchUpInside)
            tsbs.append(tsBtn)

            [swWrap, nfs[i], hfs[i], sls[i], tsBtn].forEach { row.addArrangedSubview($0) }

            let card = UIView()
            card.backgroundColor = .systemBackground
            card.layer.cornerRadius = 10
            card.layer.borderWidth = 1
            card.layer.borderColor = UIColor.systemGray4.cgColor
            card.layer.masksToBounds = true
            card.translatesAutoresizingMaskIntoConstraints = false
            row.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(row)
            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
                row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            ])
            main.addArrangedSubview(card)
            playerRowCards.append(card)
        }
        teeSetButtons = tsbs

        main.addArrangedSubview(hairline())

        // Stableford points toggle — hidden for pure Stableford games (they use the dedicated flow)
        let isPureStableford = GameManager.shared.currentGame?.resolvedGameType == .tournament
        if !isPureStableford {
            let sfRow = buildStablefordToggleRow()
            main.addArrangedSubview(sfRow)
            main.setCustomSpacing(2, after: sfRow)
        }

        let editLink = makeEditStakeLink()
        editStakeLinkButton = editLink
        editLink.isHidden = true
        let nassauLink = makeLiveNassauLink()
        let linkRow = UIStackView(arrangedSubviews: [editLink, nassauLink])
        linkRow.axis = .horizontal
        linkRow.distribution = .fillEqually
        linkRow.spacing = 8
        main.addArrangedSubview(linkRow)
        main.setCustomSpacing(4, after: linkRow)

        let codeRow = buildEventCodeRow()
        main.addArrangedSubview(codeRow)
        main.setCustomSpacing(6, after: codeRow)

        main.addArrangedSubview(goBtn)
        main.setCustomSpacing(10, after: goBtn)

        let resetRandRow = UIStackView(arrangedSubviews: [resetBtn, randBtn])
        resetRandRow.axis = .horizontal
        resetRandRow.spacing = 10
        resetRandRow.alignment = .fill
        resetRandRow.distribution = .fill
        resetBtn.setContentHuggingPriority(.defaultLow, for: .horizontal)
        main.addArrangedSubview(resetRandRow)
    }

    // MARK: - Layout helpers

    private func buildEventCodeRow() -> UIView {
        let label = UILabel()
        label.text = "Event code"
        label.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        label.textColor = .secondaryLabel
        label.setContentHuggingPriority(.required, for: .horizontal)

        let tf = UITextField()
        tf.placeholder = "Optional — e.g. EABC123"
        tf.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        tf.autocapitalizationType = .allCharacters
        tf.autocorrectionType = .no
        tf.returnKeyType = .done
        tf.delegate = self
        tf.clearButtonMode = .whileEditing
        tf.addTarget(self, action: #selector(eventCodeChanged(_:)), for: .editingChanged)
        eventCodeField = tf

        let stack = UIStackView(arrangedSubviews: [label, tf])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
        ])
        return container
    }

    @objc private func eventCodeChanged(_ sender: UITextField) {
        if let t = sender.text { sender.text = String(t.prefix(7)).uppercased() }
    }

    private func makeEntryField(tag: Int) -> UITextField {
        let tf = UITextField()
        tf.tag = tag
        tf.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: 17),
            maximumPointSize: 24,
            compatibleWith: traitCollection)
        tf.adjustsFontSizeToFitWidth = true
        tf.minimumFontSize = 12
        tf.backgroundColor = .systemBackground
        tf.borderStyle = .none
        tf.layer.borderColor = UIColor.systemGray4.cgColor
        tf.layer.borderWidth = 1
        tf.layer.cornerRadius = 7
        tf.layer.masksToBounds = true
        return tf
    }

    private func makeFilledButton(title: String, bg: UIColor, fg: UIColor) -> UIButton {
        let btn = UIButton(type: .custom)
        btn.translatesAutoresizingMaskIntoConstraints = false
        var cfg = UIButton.Configuration.filled()
        cfg.title = title
        cfg.baseBackgroundColor = bg
        cfg.baseForegroundColor = fg
        cfg.cornerStyle = .large
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
        cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var a = attrs
            a.font = UIFont.preferredFont(forTextStyle: .callout)
            return a
        }
        btn.configuration = cfg
        return btn
    }

    private func hRow() -> UIStackView {
        let s = UIStackView()
        s.axis = .horizontal
        s.spacing = 8
        s.alignment = .center
        s.distribution = .fill
        return s
    }

    private func hdrLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: UIFont.systemFont(ofSize: 12),
            maximumPointSize: 16,
            compatibleWith: traitCollection)
        l.textColor = .secondaryLabel
        return l
    }

    private func buildStablefordToggleRow() -> UIView {
        let wolfGreen = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        let g = GameManager.shared.currentGame
        let isOn = g?.tournamentStablefordEnabled == true

        // Toggle row
        let toggleRow = UIStackView()
        toggleRow.axis = .horizontal
        toggleRow.alignment = .center
        toggleRow.spacing = 12
        toggleRow.translatesAutoresizingMaskIntoConstraints = false
        toggleRow.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let label = UILabel()
        label.text = "Track Stableford Points"
        label.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        label.textColor = .label
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let sw = UISwitch()
        sw.onTintColor = wolfGreen
        sw.isOn = isOn
        sw.addTarget(self, action: #selector(stablefordSwitchChanged(_:)), for: .valueChanged)
        stablefordToggleSwitch = sw

        toggleRow.addArrangedSubview(label)
        toggleRow.addArrangedSubview(sw)

        // Sub-row: baseline + counting players (visible only when toggle is on)
        let subStack = UIStackView()
        subStack.axis = .vertical
        subStack.spacing = 10
        subStack.isHidden = !isOn
        subStack.translatesAutoresizingMaskIntoConstraints = false
        stablefordSubRow = subStack

        func makeSubRow(_ title: String, control: UISegmentedControl) -> UIStackView {
            let lbl = UILabel()
            lbl.text = title
            lbl.font = UIFont.systemFont(ofSize: 13)
            lbl.textColor = .secondaryLabel
            lbl.setContentHuggingPriority(.required, for: .horizontal)
            let row = UIStackView(arrangedSubviews: [lbl, control])
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 10
            return row
        }

        let baselineSeg = UISegmentedControl(items: ["Par", "Bogey"])
        let currentBaseline = g?.stablefordBaselineOpt ?? .par
        baselineSeg.selectedSegmentIndex = currentBaseline == .par ? 0 : 1
        stablefordBaselineControl = baselineSeg

        let countingSeg = UISegmentedControl(items: ["Best 2", "Best 3", "Best 4"])
        let currentCounting = g?.stablefordCountingPlayersOpt ?? 3
        countingSeg.selectedSegmentIndex = max(0, min(2, currentCounting - 2))
        stablefordCountingControl = countingSeg

        subStack.addArrangedSubview(makeSubRow("Baseline", control: baselineSeg))
        subStack.addArrangedSubview(makeSubRow("Count", control: countingSeg))

        let spacer = UIView()
        spacer.heightAnchor.constraint(equalToConstant: 4).isActive = true
        subStack.addArrangedSubview(spacer)

        let container = UIStackView(arrangedSubviews: [toggleRow, subStack])
        container.axis = .vertical
        container.spacing = 0
        container.translatesAutoresizingMaskIntoConstraints = false
        return container
    }

    @objc private func stablefordSwitchChanged(_ sender: UISwitch) {
        UIView.animate(withDuration: 0.22) {
            self.stablefordSubRow?.isHidden = !sender.isOn
        }
    }

    private func hairline() -> UIView {
        let v = UIView()
        v.backgroundColor = .separator
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return v
    }

    private func fixedSpacer(_ width: CGFloat) -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: width).isActive = true
        return v
    }

    private func makeOutlinedButton(title: String) -> UIButton {
        let btn = UIButton(type: .custom)
        btn.translatesAutoresizingMaskIntoConstraints = false
        var cfg = UIButton.Configuration.filled()
        cfg.title = title
        cfg.baseBackgroundColor = .systemBackground
        cfg.baseForegroundColor = .label
        cfg.cornerStyle = .large
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
        cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var a = attrs
            a.font = UIFont.preferredFont(forTextStyle: .callout)
            return a
        }
        cfg.background.strokeWidth = 1
        cfg.background.strokeColor = .systemGray3
        btn.configuration = cfg
        return btn
    }

    private func buildSetupHeader() -> UIView {
        let headerBg = UIColor(red: 0.118, green: 0.227, blue: 0.165, alpha: 1.0)

        let hv = UIView()
        hv.backgroundColor = headerBg
        hv.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = UIButton(type: .system)
        closeBtn.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.widthAnchor.constraint(equalToConstant: 36).isActive = true
        closeBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let titleLbl = UILabel()
        titleLbl.text = "Edit game type and settings"
        titleLbl.textColor = .white
        titleLbl.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        titleLbl.textAlignment = .center
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        let coursePillContainer = UIView()
        coursePillContainer.backgroundColor = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.82, green: 0.40, blue: 0.02, alpha: 1.0)
                : UIColor(red: 0.88, green: 0.44, blue: 0.00, alpha: 1.0)
        }
        coursePillContainer.layer.cornerRadius = 12
        coursePillContainer.layer.masksToBounds = true
        coursePillContainer.translatesAutoresizingMaskIntoConstraints = false

        let courseLbl = UILabel()
        courseLbl.text = ""
        courseLbl.textColor = .white
        courseLbl.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        courseLbl.textAlignment = .center
        courseLbl.translatesAutoresizingMaskIntoConstraints = false
        coursePillContainer.addSubview(courseLbl)
        NSLayoutConstraint.activate([
            courseLbl.topAnchor.constraint(equalTo: coursePillContainer.topAnchor, constant: 5),
            courseLbl.bottomAnchor.constraint(equalTo: coursePillContainer.bottomAnchor, constant: -5),
            courseLbl.leadingAnchor.constraint(equalTo: coursePillContainer.leadingAnchor, constant: 12),
            courseLbl.trailingAnchor.constraint(equalTo: coursePillContainer.trailingAnchor, constant: -12),
        ])
        headerCourseChipLabel = courseLbl
        headerCourseChipView = coursePillContainer

        let courseTap = UITapGestureRecognizer(target: self, action: #selector(courseChipTapped))
        coursePillContainer.addGestureRecognizer(courseTap)
        coursePillContainer.isUserInteractionEnabled = true

        let pillsStack = UIStackView()
        pillsStack.axis = .horizontal
        pillsStack.spacing = 8
        pillsStack.alignment = .center
        pillsStack.translatesAutoresizingMaskIntoConstraints = false
        headerGamePillsStack = pillsStack

        let divider = UIView()
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        divider.translatesAutoresizingMaskIntoConstraints = false

        let infoBtn = UIButton(type: .system)
        infoBtn.setImage(UIImage(systemName: "info.circle"), for: .normal)
        infoBtn.tintColor = UIColor.white.withAlphaComponent(0.70)
        infoBtn.translatesAutoresizingMaskIntoConstraints = false
        infoBtn.addTarget(self, action: #selector(gameTypesInfoTapped), for: .touchUpInside)

        let chipsAndInfoStack = UIStackView(arrangedSubviews: [pillsStack, infoBtn])
        chipsAndInfoStack.axis = .horizontal
        chipsAndInfoStack.spacing = 6
        chipsAndInfoStack.alignment = .center
        chipsAndInfoStack.translatesAutoresizingMaskIntoConstraints = false

        [closeBtn, titleLbl, coursePillContainer, divider, chipsAndInfoStack].forEach { hv.addSubview($0) }

        NSLayoutConstraint.activate([
            titleLbl.topAnchor.constraint(equalTo: hv.topAnchor, constant: 14),
            titleLbl.centerXAnchor.constraint(equalTo: hv.centerXAnchor),

            closeBtn.centerYAnchor.constraint(equalTo: titleLbl.centerYAnchor),
            closeBtn.leadingAnchor.constraint(equalTo: hv.leadingAnchor, constant: 16),

            coursePillContainer.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 10),
            coursePillContainer.centerXAnchor.constraint(equalTo: hv.centerXAnchor),

            divider.topAnchor.constraint(equalTo: coursePillContainer.bottomAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: hv.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: hv.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 0.5),

            chipsAndInfoStack.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8),
            chipsAndInfoStack.centerXAnchor.constraint(equalTo: hv.centerXAnchor),
            chipsAndInfoStack.bottomAnchor.constraint(equalTo: hv.bottomAnchor, constant: -10),
        ])

        return hv
    }

    @objc private func gameTypesInfoTapped() {
        let msg = """
        GAME TYPES (tap the game chip to change)

        6-Point Scotch — Two teams of 2. Each hole is worth 6 points divided by result. Teams rotate each hole based on Wolf-style selection.

        Wolf 2-Point — One player is Wolf each hole. After seeing tee shots, Wolf picks a partner or goes alone. Winning team earns 2 pts (4 if alone).

        Wolf LowBall — Like Wolf, but the team with the lowest net ball wins the hole rather than head-to-head match.

        Matchplay Singles — Head-to-head match play. Net strokes per hole; most holes won takes the stake.

        Matchplay Fourball — Two fixed teams of 2. Each team plays their best net ball per hole; best ball wins.

        Team Stroke Play — Two fixed teams accumulate net strokes over 18; lowest total wins.

        Tournament — Individual Stableford scoring with a shared leaderboard and optional skins.

        ────────────────────────
        SIDE BETS (tap to adjust stake)

        Nassau — Three separate bets on the same round: front 9, back 9, and overall 18. Each can be pressed.

        Skins — Each hole is worth one skin. Ties carry the pot to the next hole until someone wins outright.
        """
        let ac = UIAlertController(title: "Game Types & Side Bets", message: msg, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Got it", style: .default))
        present(ac, animated: true)
    }

    private func refreshHeaderChips() {
        guard let g = GameManager.shared.currentGame else { return }

        let stored = g.course.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = stored.isEmpty ? "Custom" : stored
        let matchedCourse = stored.isEmpty ? nil : CourseLibrary.shared.courses.first { $0.name == stored }
        let hid = ProfileStore.homeCourseID
        let isHome = !hid.isEmpty && matchedCourse?.id.uuidString == hid
        headerCourseChipLabel?.text = isHome ? "⭐ \(name)" : name

        guard let pillsStack = headerGamePillsStack else { return }
        pillsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let pillFg = UIColor.white
        let orangeBg = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.82, green: 0.40, blue: 0.02, alpha: 1.0)
                : UIColor(red: 0.88, green: 0.44, blue: 0.00, alpha: 1.0)
        }
        let greenBg = UIColor { tc in
            tc.userInterfaceStyle == .dark
                ? UIColor(red: 0.10, green: 0.38, blue: 0.18, alpha: 1.0)
                : UIColor(red: 0.08, green: 0.33, blue: 0.15, alpha: 1.0)
        }

        let gameType = g.gameType?.displayName ?? "Casual"
        pillsStack.addArrangedSubview(makeSmallPill("\(gameType) $\(g.baseGameStake)", bg: orangeBg, fg: pillFg,
            action: { [weak self] in self?.openGameSettings() }))

        // Orange = active (≤5 players, will score); green = inactive (6-7 players, set up but blocked)
        let activeNamedCount = (0..<g.activePlayerLimit).filter {
            (g.playerActivated[safe: $0] ?? false) &&
            !(g.playerNames[safe: $0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        let sideWillScore = activeNamedCount <= MAX_PLAYERS
        let sideBg = sideWillScore ? orangeBg : greenBg

        if let ns = g.nassauState {
            let s = ns.settings.baseStake
            let stakeStr = s.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(s))" : String(format: "%.2f", s)
            pillsStack.addArrangedSubview(makeSmallPill("Nassau $\(stakeStr)", bg: sideBg, fg: pillFg,
                action: { [weak self] in self?.openNassauSettings() }))
        }

        let v = g.skinsState?.settings.skinValue ?? 1.0
        let stakeStr = v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : String(format: "%.2f", v)
        pillsStack.addArrangedSubview(makeSmallPill("Skins $\(stakeStr)", bg: sideBg, fg: pillFg,
            action: { [weak self] in self?.openSkinsSettings() }))
    }

    private func makeSmallPill(_ text: String, bg: UIColor, fg: UIColor, action: (() -> Void)? = nil) -> UIView {
        if let action {
            let btn = UIButton(type: .custom)
            btn.backgroundColor = bg
            btn.layer.cornerRadius = 11
            btn.layer.masksToBounds = true
            btn.layer.borderWidth = 1
            btn.layer.borderColor = UIColor.white.withAlphaComponent(0.6).cgColor
            btn.setTitle(text, for: .normal)
            btn.setTitleColor(fg, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return btn
        }

        let lbl = UILabel()
        lbl.text = text
        lbl.textColor = fg
        lbl.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        lbl.translatesAutoresizingMaskIntoConstraints = false

        let v = UIView()
        v.backgroundColor = bg
        v.layer.cornerRadius = 11
        v.layer.masksToBounds = true
        v.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: v.topAnchor, constant: 4),
            lbl.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -4),
            lbl.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10),
            lbl.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10),
        ])
        return v
    }

    // MARK: - Edit stake blink

    private static let editStakeGreen = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
    private static let editStakeGold  = UIColor(red: 0.780, green: 0.635, blue: 0.188, alpha: 1.0)

    private func startEditStakeBlink() {
        stopEditStakeBlink()
        editStakeBlinkIsGold = false
        editStakeBlinkTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            self?.tickEditStakeBlink()
        }
    }

    private func stopEditStakeBlink() {
        editStakeBlinkTimer?.invalidate()
        editStakeBlinkTimer = nil
        applyEditStakeColor(PlayerSetupViewController.editStakeGreen)
    }

    private func tickEditStakeBlink() {
        editStakeBlinkIsGold.toggle()
        let color = editStakeBlinkIsGold
            ? PlayerSetupViewController.editStakeGold
            : PlayerSetupViewController.editStakeGreen
        guard let btn = editStakeLinkButton else { return }
        UIView.transition(with: btn, duration: 0.40, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.applyEditStakeColor(color)
        }
    }

    private func applyEditStakeColor(_ color: UIColor) {
        guard let btn = editStakeLinkButton else { return }
        var cfg = btn.configuration ?? UIButton.Configuration.plain()
        cfg.baseForegroundColor = color
        cfg.attributedTitle = AttributedString("Edit stake & format", attributes: AttributeContainer([
            .font: UIFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: color
        ]))
        btn.configuration = cfg
    }

    private func makeEditStakeLink() -> UIButton {
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: "pencil")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        cfg.imagePadding = 6
        cfg.imagePlacement = .leading
        cfg.baseForegroundColor = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        cfg.attributedTitle = AttributedString("Edit stake & format", attributes: AttributeContainer([
            .font: UIFont.systemFont(ofSize: 17, weight: .medium),
            .foregroundColor: UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        ]))
        cfg.contentInsets = .zero
        let btn = UIButton(configuration: cfg)
        btn.contentHorizontalAlignment = .center
        btn.addTarget(self, action: #selector(settingsTapped), for: .touchUpInside)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return btn
    }
    
    private func makeLiveNassauLink() -> UIButton {
        let green = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: "dot.radiowaves.left.and.right")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        cfg.imagePadding = 6
        cfg.imagePlacement = .leading
        cfg.baseForegroundColor = green
        cfg.attributedTitle = AttributedString("Remote Match", attributes: AttributeContainer([
            .font: UIFont.systemFont(ofSize: 17, weight: .medium),
            .foregroundColor: green
        ]))
        cfg.contentInsets = .zero
        let btn = UIButton(configuration: cfg)
        btn.contentHorizontalAlignment = .center
        btn.addTarget(self, action: #selector(liveNassauLinkTapped), for: .touchUpInside)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return btn
    }

    @objc private func liveNassauLinkTapped() {
        WolfActions.presentRemoteNassau(from: self)
    }

    @IBAction func gameSettingsTapped(_ sender: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }

        let sb = UIStoryboard(name: "Main", bundle: nil)
        let vc = sb.instantiateViewController(withIdentifier: "GameSettingsViewController") as! GameSettingsViewController
        vc.gameData = g
        navigationController?.pushViewController(vc, animated: true)
    }
    @objc private func settingsTapped() {
        let ac = UIAlertController(title: "Settings", message: "Choose settings to edit", preferredStyle: .actionSheet)

        ac.addAction(UIAlertAction(title: "Wolf / Match Play Settings", style: .default) { _ in
            self.openGameSettings()
        })

        ac.addAction(UIAlertAction(title: "Nassau Settings", style: .default) { _ in
            self.openNassauSettings()
        })

        ac.addAction(UIAlertAction(title: "Skins Settings", style: .default) { _ in
            self.openSkinsSettings()
        })

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = ac.popoverPresentationController {
            let anchor: UIView = editStakeLinkButton ?? view
            pop.sourceView = anchor
            pop.sourceRect = anchor.bounds
        }

        present(ac, animated: true)
    }
    @objc private func courseChipTapped() {
        openCoursePicker()
    }

    private func openCoursePicker() {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let picker = sb.instantiateViewController(withIdentifier: "CoursePickerVC") as? CoursePickerViewController else { return }

        picker.onPickCourse = { [weak self] courseID in
            guard let self,
                  let picked = CourseLibrary.shared.get(id: courseID) else { return }

            let holeCount = picked.pars.count
            if holeCount < 9 || (holeCount > 9 && holeCount < 18) {
                let detail = holeCount < 9
                    ? "Only \(holeCount) hole\(holeCount == 1 ? "" : "s") — needs at least 9."
                    : "\(holeCount) holes — must be exactly 9 or 18."
                let ac = UIAlertController(
                    title: "Incomplete Course",
                    message: "\(picked.name) has incomplete data: \(detail) Edit the course in My Courses before starting a round.",
                    preferredStyle: .alert)
                ac.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(ac, animated: true)
                return
            }

            if picked.isNineHole {
                let ac = UIAlertController(
                    title: "9-Hole Course",
                    message: "\(picked.name) is a 9-hole course.",
                    preferredStyle: .alert)
                ac.addAction(UIAlertAction(title: "Play 9", style: .default) { [weak self] _ in
                    self?.applyCourse(picked, playAsEighteen: false)
                })
                ac.addAction(UIAlertAction(title: "Play 18 (twice around)", style: .default) { [weak self] _ in
                    self?.applyCourse(picked, playAsEighteen: true)
                })
                ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                self.present(ac, animated: true)
                return
            }

            self.applyCourse(picked, playAsEighteen: false)
        }

        picker.onTapAddCourse = { [weak self] in
            self?.navigationController?.popViewController(animated: true)
        }

        navigationController?.pushViewController(picker, animated: true)
    }

    private func applyCourse(_ picked: CourseProfile, playAsEighteen: Bool) {
        if picked.isNineHole {
            let nineP = Array(picked.pars.prefix(9))
            let nineH = Array(picked.hcs.prefix(9))
            if playAsEighteen {
                let (pars18, hcs18) = CourseProfile.expandToEighteen(pars: nineP, hcs: nineH)
                GameManager.shared.update { g in
                    g.isNineHoleMatch      = false
                    g.course.pars          = pars18
                    g.course.holeHandicaps = hcs18
                    g.course.name          = picked.name
                    g.course.id            = picked.id
                    g.course.teeSets       = []  // tee sets not expanded for twice-around
                    for i in g.playerTeeSetIndex.indices { g.playerTeeSetIndex[i] = 0 }
                }
            } else {
                GameManager.shared.update { g in
                    g.isNineHoleMatch      = true
                    g.nineHoleStartingHole = 1
                    g.course.pars          = nineP
                    g.course.holeHandicaps = nineH
                    g.course.name          = picked.name
                    g.course.id            = picked.id
                    g.course.teeSets       = picked.teeSets ?? []
                    let setCount = g.course.teeSets.count
                    for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                        g.playerTeeSetIndex[i] = 0
                    }
                }
            }
        } else {
            GameManager.shared.update { g in
                g.isNineHoleMatch      = false
                g.course.pars          = Array(picked.pars.prefix(STANDARD_HOLES))
                g.course.holeHandicaps = Array(picked.hcs.prefix(STANDARD_HOLES))
                g.course.name          = picked.name
                g.course.id            = picked.id
                g.course.teeSets       = picked.teeSets ?? []
                let setCount = g.course.teeSets.count
                for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                    g.playerTeeSetIndex[i] = 0
                }
            }
        }
        CourseLibrary.shared.selectedCourseID = picked.id
        GameManager.shared.saveCurrent()
        updateCourseLabel()
        refreshTeeSetUI()
        navigationController?.popViewController(animated: true)
    }

    private func openGameSettings() {
        guard let g = GameManager.shared.currentGame else { return }

        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let vc = sb.instantiateViewController(withIdentifier: "GameSettingsViewController") as? GameSettingsViewController else {
            return
        }

        vc.gameData = g
        navigationController?.pushViewController(vc, animated: true)
    }

    private func openNassauSettings() {
        guard GameManager.shared.currentGame != nil else { return }

        GameManager.shared.update { g in
            if g.nassauState == nil {
                g.nassauState = NassauState(
                    settings: NassauSettings(),
                    oneVsOneMatches: [],
                    twoVsTwoMatches: []
                )
            }
        }

        guard let updatedGame = GameManager.shared.currentGame else { return }

        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let vc = sb.instantiateViewController(withIdentifier: "NassauSettingsViewController") as? NassauSettingsViewController else {
            return
        }

        vc.gameData = updatedGame
        navigationController?.pushViewController(vc, animated: true)
    }

    private func openSkinsSettings() {
        guard GameManager.shared.currentGame != nil else { return }

        GameManager.shared.update { g in
            if g.skinsState == nil {
                g.skinsState = SkinsEngine.makeDefaultState()
            }
        }

        guard let updatedGame = GameManager.shared.currentGame else { return }

        let vc = SkinsSettingsViewController()
        vc.gameData = updatedGame
        navigationController?.pushViewController(vc, animated: true)
    }
    @objc private func baseStakeChanged() {
        guard let g = GameManager.shared.currentGame else { return }

      
       

       

        GameManager.shared.saveCurrent()
    }
    enum Mode { case preRound, inRound }
       var mode: Mode = .preRound
       var onDone: (() -> Void)?

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        if let pending = UserDefaults.standard.string(forKey: "pendingEventCode") {
            eventCodeField?.text = pending
            UserDefaults.standard.removeObject(forKey: "pendingEventCode")
        }
        refreshTeeSetUI()
        refreshExtraRowVisibility()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(_:)),
                                               name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @objc private func keyboardWillShow(_ note: Notification) {
        guard let sv = scrollView,
              let info = note.userInfo,
              let kbFrame = (info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let kbHeight = kbFrame.height
        let inset = UIEdgeInsets(top: 0, left: 0, bottom: kbHeight, right: 0)
        sv.contentInset = inset
        sv.scrollIndicatorInsets = inset
        // Scroll the active field into view
        if let active = nameFields.first(where: { $0.isFirstResponder })
            ?? handicapFields.first(where: { $0.isFirstResponder }) {
            let rect = active.convert(active.bounds, to: sv)
            sv.scrollRectToVisible(rect.insetBy(dx: 0, dy: -16), animated: true)
        }
    }

    @objc private func keyboardWillHide(_ note: Notification) {
        scrollView?.contentInset = .zero
        scrollView?.scrollIndicatorInsets = .zero
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateCourseLabel()
        startEditStakeBlink()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopEditStakeBlink()
    }

    deinit {
        stopEditStakeBlink()
        NotificationCenter.default.removeObserver(self)
    }
    private func closeToHome(animated: Bool = true) {

        // 1) If we're inside a modally-presented navigation stack, dismiss the whole stack
        if let nav = navigationController, nav.presentingViewController != nil {
            nav.dismiss(animated: animated)
            return
        }

        // 2) If we're presented over something (your sheet case), dismiss self,
        // then pop the underlying nav back to root (Home)
        if let presenter = presentingViewController {
            let presenterNav = presenter.navigationController
            dismiss(animated: animated) {
                presenterNav?.popToRootViewController(animated: animated)
            }
            return
        }

        // 3) Fallback: just pop to root if we're pushed
        navigationController?.popToRootViewController(animated: animated)
    }
   
    private func pushManagePlayers() {
           let sb = UIStoryboard(name: "Main", bundle: nil)
           let mp = sb.instantiateViewController(withIdentifier: "ManagePlayersVC")
           navigationController?.pushViewController(mp, animated: false)
       }

       private func pushGame() {
           let sb = UIStoryboard(name: "Main", bundle: nil)
           let game = sb.instantiateViewController(withIdentifier: "GameViewController")
           navigationController?.pushViewController(game, animated: true)
       }
    // MARK: - Row normalization
    private func normalizeAndTagRows() {
        func sortViews<T: UIView>(_ views: [T]) -> [T] {
            let tags = views.map { $0.tag }
            let hasUsefulTags = Set(tags).count > 1 || tags.contains(where: { $0 != 0 })
            if hasUsefulTags {
                return views.sorted { $0.tag < $1.tag }
            } else {
                return views.sorted { $0.frame.minY < $1.frame.minY }
            }
        }

        nameFields     = sortViews(nameFields)
        handicapFields = sortViews(handicapFields)
        activeSwitches = sortViews(activeSwitches)
        strokeLabels   = sortViews(strokeLabels)

        let n = min(nameFields.count, handicapFields.count, activeSwitches.count, strokeLabels.count)
        for i in 0..<n {
            nameFields[i].tag = i
            handicapFields[i].tag = i
            activeSwitches[i].tag = i
            strokeLabels[i].tag = i
        }
    }

    private var uiCount: Int {
        min(capacity, nameFields.count, handicapFields.count, activeSwitches.count, strokeLabels.count)
    }

    private func hideExtraRowsBeyondCapacity() {
        for i in uiCount..<nameFields.count { nameFields[i].isHidden = true }
        for i in uiCount..<handicapFields.count { handicapFields[i].isHidden = true }
        for i in uiCount..<activeSwitches.count { activeSwitches[i].isHidden = true }
        for i in uiCount..<strokeLabels.count { strokeLabels[i].isHidden = true }
    }

    // MARK: - Model sizing
    private func ensureModelHasCapacity(_ g: inout GameData) {
        func resize<T>(_ arr: inout [T], fill: T) {
            if arr.count < capacity { arr += Array(repeating: fill, count: capacity - arr.count) }
        }
        resize(&g.playerNames, fill: "")
        resize(&g.hcPlayers, fill: 0)
        resize(&g.playerActivated, fill: false)
        resize(&g.playerTeeSetIndex, fill: 0)
    }

    // MARK: - Course label
    private func updateCourseLabel() {
        CourseLibrary.shared.seedIfNeeded()

        guard let g = GameManager.shared.currentGame else {
            courseLabel.text = "Course: (none)"
            return
        }

        let stored = g.course.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = stored.isEmpty ? "Custom" : stored
        let matchedCourse = stored.isEmpty ? nil : CourseLibrary.shared.courses.first { $0.name == stored }
        let hid = ProfileStore.homeCourseID
        let isHome = !hid.isEmpty && matchedCourse?.id.uuidString == hid
        courseLabel.text = isHome ? "Course: ⭐ \(name)" : "Course: \(name)"

        gameInfoLabel?.text  = "Game:   \(g.gameType?.displayName ?? "Casual")"
        stakeInfoLabel?.text = "Stake:  $\(g.baseGameStake)"
        refreshHeaderChips()
    }

    // MARK: - Wiring
    private func wireNameFields() {
        for i in 0..<uiCount {
            let f = nameFields[i]
            f.delegate = self
            f.returnKeyType = .done
            f.autocapitalizationType = .words
            f.addTarget(self, action: #selector(playerNameEdited(_:)), for: .editingDidEnd)
        }
    }

    private func wireHCFields() {
        for i in 0..<uiCount {
            let f = handicapFields[i]
            f.keyboardType = .numberPad
            f.delegate = self
            f.addTarget(self, action: #selector(hcChanged(_:)), for: .editingChanged)
            f.addTarget(self, action: #selector(hcEdited(_:)), for: .editingDidEnd)

            let bar = UIToolbar(); bar.sizeToFit()
            bar.items = [
                .flexibleSpace(),
                UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(dismissKB))
            ]
            f.inputAccessoryView = bar
        }
    }

    private func wireActiveSwitches() {
        for i in 0..<uiCount {
            activeSwitches[i].addTarget(self, action: #selector(activeSwitchChanged(_:)), for: .valueChanged)
        }
    }

    // MARK: - UI Refresh
    @objc private func reloadFromModel() {
        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)
        }
        updateCourseLabel()
        populateFromModel()
        recalcStrokesFromModel()
        enforceActivationCap()
        updateGoButtonEnabled()
        refreshRandomizeEnabled()
    }

    private func populateFromModel() {
        guard let g = GameManager.shared.currentGame else { return }

        for i in 0..<uiCount {
            nameFields[i].text = g.playerNames[safe: i] ?? ""
            handicapFields[i].text = String(g.hcPlayers[safe: i] ?? 0)

            let on = g.playerActivated[safe: i] ?? false
            activeSwitches[i].isOn = on
            activeSwitches[i].isEnabled = true

            setRowEnabled(i, enabled: on)
        }
        refreshTeeSetUI()
    }

    // MARK: - Row enable/disable styling
    private func setRowEnabled(_ i: Int, enabled: Bool) {
        let alpha: CGFloat = enabled ? 1.0 : 0.35

        nameFields[i].alpha = alpha
        handicapFields[i].alpha = alpha
        strokeLabels[i].alpha = alpha

        // Keep the switch readable
        activeSwitches[i].alpha = 1.0

        // Inactive rows can’t be edited (but can be re-enabled)
        nameFields[i].isEnabled = enabled
        handicapFields[i].isEnabled = enabled
    }

    // MARK: - Strokes
    private func recalcStrokesFromModel() {
        guard let g = GameManager.shared.currentGame else { return }

        let active = (0..<uiCount).filter { g.playerActivated[safe: $0] == true }
        guard !active.isEmpty else {
            for i in 0..<uiCount { strokeLabels[i].text = "" }
            return
        }

        let minHC = active.map { g.hcPlayers[safe: $0] ?? 0 }.min() ?? 0

        for i in 0..<uiCount {
            let on = g.playerActivated[safe: i] ?? false
            strokeLabels[i].text = on ? String(max(0, (g.hcPlayers[safe: i] ?? 0) - minHC)) : ""
        }
    }

    private func recalcStrokesFromUI() {
        let active = (0..<uiCount).filter { activeSwitches[$0].isOn }
        guard !active.isEmpty else {
            for i in 0..<uiCount { strokeLabels[i].text = "" }
            return
        }

        let hcs = active.map { Int(handicapFields[$0].text ?? "") ?? 0 }
        let minHC = hcs.min() ?? 0

        for i in 0..<uiCount {
            if activeSwitches[i].isOn {
                let hc = Int(handicapFields[i].text ?? "") ?? 0
                strokeLabels[i].text = String(max(0, hc - minHC))
            } else {
                strokeLabels[i].text = ""
            }
        }
    }

    // MARK: - Tee Set UI

    private func refreshTeeSetUI() {
        guard let g = GameManager.shared.currentGame else { return }
        let hasTees = !g.course.teeSets.isEmpty
        teeHdrLabel?.isHidden = !hasTees
        for i in 0..<uiCount {
            guard i < teeSetButtons.count else { continue }
            let btn = teeSetButtons[i]
            btn.isHidden = !hasTees
            if hasTees {
                var cfg = btn.configuration ?? UIButton.Configuration.plain()
                let teeIdx = g.playerTeeSetIndex[safe: i] ?? 0
                if teeIdx > 0, let ts = g.course.teeSets[safe: teeIdx - 1] {
                    cfg.title = ts.name
                    cfg.baseForegroundColor = .systemOrange
                } else {
                    cfg.title = "Default"
                    cfg.baseForegroundColor = .secondaryLabel
                }
                btn.configuration = cfg
            }
        }
    }

    @objc private func teeSetButtonTapped(_ sender: UIButton) {
        let seat = sender.tag
        // view.endEditing returns true when a first responder was dismissed (keyboard was up).
        // Delay presenting the sheet so the keyboard window finishes its dismiss animation;
        // otherwise the keyboard window sits above the action sheet and eats button taps.
        let hadKeyboard = view.endEditing(true)
        let delay: TimeInterval = hadKeyboard ? 0.35 : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak sender] in
            self?.presentTeeSetPicker(seat: seat, sourceView: sender)
        }
    }

    private func presentTeeSetPicker(seat: Int, sourceView: UIView?) {
        guard let g = GameManager.shared.currentGame, !g.course.teeSets.isEmpty else { return }

        let ac = UIAlertController(title: "Tee Set for \(g.playerNames[safe: seat] ?? "Player \(seat+1)")", message: nil, preferredStyle: .actionSheet)

        ac.addAction(UIAlertAction(title: "Default (Course)", style: .default) { [weak self] _ in
            GameManager.shared.update { g in
                g.playerTeeSetIndex[seat] = 0
                Self.clearUncommittedScores(for: seat, in: &g)
            }
            self?.refreshTeeSetUI()
            self?.recalcStrokesFromModel()
        })

        for (idx, ts) in g.course.teeSets.enumerated() {
            let teeIndex = idx + 1
            ac.addAction(UIAlertAction(title: ts.name, style: .default) { [weak self] _ in
                GameManager.shared.update { g in
                    g.playerTeeSetIndex[seat] = teeIndex
                    Self.clearUncommittedScores(for: seat, in: &g)
                }
                self?.refreshTeeSetUI()
                self?.recalcStrokesFromModel()
            })
        }

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = ac.popoverPresentationController, let sv = sourceView {
            pop.sourceView = sv
            pop.sourceRect = sv.bounds
        }
        present(ac, animated: true)
    }
    private static func clearUncommittedScores(for seat: Int, in g: inout GameData) {
        guard seat < g.scores.count else { return }
        for h in g.scores[seat].indices {
            if g.holeCommitted[safe: h] != true {
                g.scores[seat][h] = nil
            }
        }
    }

    // MARK: - Cap + buttons
    private func refreshExtraRowVisibility() {
        let limit = maxActive
        for i in 0..<playerRowCards.count {
            let hidden = i >= limit
            playerRowCards[i].isHidden = hidden
            if hidden, i < activeSwitches.count { activeSwitches[i].isOn = false }
        }
        enforceActivationCap()
        updateGoButtonEnabled()
    }

    private func enforceActivationCap() {
        let activeCount = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
        let lockOthers = activeCount >= maxActive

        for i in 0..<uiCount {
            let sw = activeSwitches[i]
            // If at cap, you can still turn OFF an ON switch, but can't turn ON more
            sw.isEnabled = sw.isOn || !lockOthers
        }
    }

    private func updateGoButtonEnabled() {
        let active = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
        goToGameButton.isEnabled = active > 0
        goToGameButton.alpha = goToGameButton.isEnabled ? 1 : 0.5
    }

    private func refreshRandomizeEnabled() {
        let activeCount = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
        let canRand = GameManager.shared.canRandomizeTeams && activeCount >= 2
        randomizeButton.isEnabled = canRand
        randomizeButton.alpha = 1.0
    }

    // MARK: - UITextFieldDelegate
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    // MARK: - Actions
    @objc private func trackFriendsTapped() {
        guard let vc = storyboard?.instantiateViewController(withIdentifier: "TrackFriendsVC")
                as? TrackFriendsViewController else { return }
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func activeSwitchChanged(_ sender: UISwitch) {
        view.endEditing(true)

        let i = sender.tag
        guard (0..<uiCount).contains(i) else { return }

        // If trying to turn ON beyond cap, bounce it back OFF.
        if sender.isOn {
            let activeCount = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
            if activeCount > maxActive {
                sender.setOn(false, animated: true)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                shake(sender)
                return
            }
        }

        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)
            g.playerActivated[i] = sender.isOn
        }

        setRowEnabled(i, enabled: sender.isOn)

        enforceActivationCap()
        updateGoButtonEnabled()
        recalcStrokesFromModel()
        refreshRandomizeEnabled()
        persistEntireSetupFromUI()
        refreshHeaderChips()
    }
    @IBAction func nassauSettingsTapped(_ sender: UIButton) {
        guard GameManager.shared.currentGame != nil else { return }

        GameManager.shared.update { g in
            if g.nassauState == nil {
                g.nassauState = NassauState(
                    settings: NassauSettings(),
                    oneVsOneMatches: [],
                    twoVsTwoMatches: []
                )
            }
        }

        guard let updatedGame = GameManager.shared.currentGame else { return }

        let sb = UIStoryboard(name: "Main", bundle: nil)
        let vc = sb.instantiateViewController(withIdentifier: "NassauSettingsViewController") as! NassauSettingsViewController
        vc.gameData = updatedGame
        navigationController?.pushViewController(vc, animated: true)
    }
     @IBAction private func randomizePlayersTapped(_ sender: UIButton) {
        let activeCount = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
        guard GameManager.shared.canRandomizeTeams, activeCount >= 2 else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            shake(sender)
            return
        }

        view.endEditing(true)

        struct Row {
            var name: String
            var hc: Int
            var active: Bool
            var teeSetIndex: Int
        }

        let currentTeeIndices = GameManager.shared.currentGame?.playerTeeSetIndex ?? []
        let rows: [Row] = (0..<uiCount).map { i in
            Row(
                name: (nameFields[i].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                hc: Int(handicapFields[i].text ?? "") ?? 0,
                active: activeSwitches[i].isOn,
                teeSetIndex: currentTeeIndices[safe: i] ?? 0
            )
        }

        var activeRows = rows.filter { $0.active }
        let inactiveRows = rows.filter { !$0.active }
        activeRows.shuffle()

        let reordered = activeRows + inactiveRows
        let newActiveCount = activeRows.count

        for i in 0..<uiCount {
            nameFields[i].text = reordered[i].name
            handicapFields[i].text = String(reordered[i].hc)
        }

        GameManager.shared.update { g in
            for i in 0..<self.uiCount where i < g.playerTeeSetIndex.count {
                g.playerTeeSetIndex[i] = reordered[i].teeSetIndex
            }
        }
        refreshTeeSetUI()

        for i in 0..<uiCount {
            let on = (i < newActiveCount)
            activeSwitches[i].isEnabled = true
            activeSwitches[i].setOn(on, animated: true)
            setRowEnabled(i, enabled: on)
        }

        enforceActivationCap()
        recalcStrokesFromUI()
        updateGoButtonEnabled()
        persistEntireSetupFromUI()
        rebuildNassauAfterRandomize()

        GameManager.shared.canRandomizeTeams = false
        refreshRandomizeEnabled()
    }

    @IBAction private func resetGameTapped(_ sender: UIButton) {
        showResetConfirmation()
    }

    private func showResetConfirmation() {
        let ac = UIAlertController(
            title: "Reset current game?",
            message: "Are you sure? This will clear present game data.",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            self?.performConfirmedReset()
        })
        present(ac, animated: true)
    }

    private func performConfirmedReset() {
        let gameID = GameManager.shared.currentGame?.historyGameID
        let doReset: () -> Void = { [weak self] in
            guard let self else { return }
            ResetSnapshotStore.shared.saveFromCurrentGame()
            GameManager.shared.resetForNewRoundPreservingCourseAndRoster()
            GameManager.shared.canRandomizeTeams = true
            GameManager.shared.update { g in self.ensureModelHasCapacity(&g) }
            self.populateFromModel()
            self.recalcStrokesFromModel()
            self.enforceActivationCap()
            self.updateGoButtonEnabled()
            self.refreshRandomizeEnabled()
            self.updateCourseLabel()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        if !presentSaveRoundDialogIfNeeded(gameID: gameID, onConfirmed: doReset) {
            doReset()
        }
    }

    @IBAction private func goToGameTapped(_ sender: Any) {
        if isInRoundEdit {
            dismiss(animated: true) { [weak self] in
                self?.onDone?()
            }
            return
        }

        let currentTGT = GameManager.shared.currentGame?.tournamentGameType
        if GameManager.shared.currentGame?.resolvedGameType == .tournament
            && currentTGT != "scramble" {
            let activeCount = activeSwitches.prefix(uiCount).filter { $0.isOn }.count
            if activeCount < 4 || activeCount > 5 {
                let ac = UIAlertController(
                    title: "Tournament Requires 4 or 5 Players",
                    message: "Please activate 4 or 5 players to start a tournament round.",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "OK", style: .default))
                present(ac, animated: true)
                return
            }
            // Resuming a round that already has committed holes — go straight to game
            let hasStarted = GameManager.shared.currentGame?.holeCommitted.contains(true) ?? false
            if hasStarted {
                pushGameVC()
                return
            }

            // Ask which nine to start on
            let ac = UIAlertController(title: "Starting Hole", message: nil, preferredStyle: .actionSheet)
            ac.addAction(UIAlertAction(title: "Start on Hole 1 (Front Nine)", style: .default) { [weak self] _ in
                GameManager.shared.update { g in g.hole = 0; g.tournamentStartHole = 0 }
                self?.pushGameVC()
            })
            ac.addAction(UIAlertAction(title: "Start on Hole 10 (Back Nine)", style: .default) { [weak self] _ in
                GameManager.shared.update { g in g.hole = 9; g.tournamentStartHole = 9 }
                self?.pushGameVC()
            })
            ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            if let pop = ac.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY, width: 0, height: 0)
            }
            present(ac, animated: true)
            return
        }

        let sfEnabled = stablefordToggleSwitch?.isOn == true
        let baselineIdx = stablefordBaselineControl?.selectedSegmentIndex ?? 0
        let countIdx = stablefordCountingControl?.selectedSegmentIndex ?? 1
        GameManager.shared.update { g in
            if sfEnabled {
                g.tournamentStablefordEnabled = true
                g.stablefordBaselineOpt = baselineIdx == 0 ? .par : .bogey
                g.stablefordCountingPlayersOpt = countIdx + 2
            } else {
                g.tournamentStablefordEnabled = nil
            }
        }

        pushGameVC()
    }

    private func pushGameVC() {
        if let g = GameManager.shared.currentGame, !g.resolvedGameType.supportsSevenPlayers {
            let activeCount = (0..<WOLF_MAX_PLAYERS).filter { i in
                (g.playerActivated[safe: i] ?? false) &&
                !(g.playerNames[safe: i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count
            if activeCount != 2 && activeCount != 4 {
                let ac = UIAlertController(
                    title: "Player Count Not Supported",
                    message: "Match Play needs 2 or 4 players. You have \(activeCount) active players. Open Game Settings and switch to 6-Point, Wolf 2pt, or LowBall, or adjust players to continue.",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "OK", style: .default))
                present(ac, animated: true)
                return
            }
        }
        let sb = UIStoryboard(name: "Main", bundle: nil)
        let game = sb.instantiateViewController(withIdentifier: "GameViewController")
        navigationController?.pushViewController(game, animated: true)

        let code = (eventCodeField?.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !code.isEmpty {
            WolfActions.startLiveWithEventCode(code, from: game)
        }
    }

    // MARK: - Editing hooks
    @objc private func playerNameEdited(_ sender: UITextField) {
        let i = sender.tag
        guard (0..<uiCount).contains(i) else { return }

        let text = (sender.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)
            g.playerNames[i] = text
        }

        if !text.isEmpty {
            GameManager.shared.addNameToRoster(text)
        }

        refreshRandomizeEnabled()
        updateGoButtonEnabled()
        persistEntireSetupFromUI()
        refreshHeaderChips()
    }

    @objc private func hcChanged(_ sender: UITextField) {
        recalcStrokesFromUI()
    }

    @objc private func hcEdited(_ sender: UITextField) {
        let i = sender.tag
        guard (0..<uiCount).contains(i) else { return }

        let hc = Int(sender.text ?? "") ?? 0

        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)
            g.hcPlayers[i] = hc
        }

        recalcStrokesFromModel()
        persistEntireSetupFromUI()
    }

    // MARK: - Persistence
    private func persistEntireSetupFromUI() {
        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)

            for i in 0..<uiCount {
                g.playerNames[i] = (nameFields[i].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                g.hcPlayers[i] = Int(handicapFields[i].text ?? "") ?? 0
                g.playerActivated[i] = activeSwitches[i].isOn
            }
            // playerTeeSetIndex is mutated directly via teeSetButtonTapped; no UI read-back needed
        }
    }
    private func rebuildNassauAfterRandomize() {
        GameManager.shared.update { g in
            self.ensureModelHasCapacity(&g)

            let existingSettings = g.nassauState?.settings ?? NassauSettings()
            let existingIncluded = g.nassauState?.playerIncluded ?? Array(repeating: true, count: MAX_PLAYERS)

            var newState = NassauEngine.makeDefaultState(
                playerNames: g.playerNames,
                activeFlags: g.playerActivated
            )

            newState.settings = existingSettings
            newState.oneVsOneMatches = NassauEngine.makeAllOneVsOneMatches(
                playerNames: g.playerNames,
                activeFlags: g.playerActivated,
                includedFlags: existingIncluded,
                scoringMode: .net,
                stake: existingSettings.baseStake
            )
            newState.twoVsTwoMatches = NassauEngine.makeDefaultTwoVsTwoMatches(
                playerNames: g.playerNames,
                activeFlags: g.playerActivated,
                includedFlags: existingIncluded,
                scoringMode: .net,
                stake: existingSettings.baseStake
            )

            g.nassauState = newState
        }
    }

    // MARK: - Helpers
    @objc private func closeTapped() { closeToHome() }
    @objc private func dismissKB() { view.endEditing(true) }

    private func showAlert(title: String, message: String) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }

    private func shake(_ view: UIView) {
        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.values = [-6, 6, -5, 5, -3, 3, 0]
        anim.duration = 0.25
        view.layer.add(anim, forKey: "shake")
    }

    // MARK: - Nav
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        guard segue.identifier == "showGame" else { return }

        if let nav = segue.destination as? UINavigationController {
            nav.modalPresentationStyle = .fullScreen
            nav.modalTransitionStyle = .coverVertical
        } else {
            segue.destination.modalPresentationStyle = .fullScreen
            segue.destination.modalTransitionStyle = .coverVertical
        }
    }
    private func showPlayerSetupOnboardingIfNeeded() {
        let key = "onboarding_player_setup_shown"
        let defaults = UserDefaults.standard

        if defaults.bool(forKey: key) { return }

        let ac = UIAlertController(
            title: "Before You Start",
            message: """
    Activate the golfers playing this round.

    Then open Stake and Game Settings to choose your game, stake, and options.
    """,
            preferredStyle: .alert
        )

        ac.addAction(UIAlertAction(title: "Activate Players", style: .default))

        ac.addAction(UIAlertAction(title: "Open Settings", style: .default) { _ in
            self.settingsTapped()
        })

        ac.addAction(UIAlertAction(title: "Later", style: .cancel))

        ac.addAction(UIAlertAction(title: "Don't Show Again", style: .destructive) { _ in
            defaults.set(true, forKey: key)
        })

        present(ac, animated: true)
    }
}

