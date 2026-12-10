//
//  GameViewController.swift
//  Wolfmore-7 Man

import UIKit
import MessageUI
import Supabase

extension UIImage {
    static func pixel(of color: UIColor) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        UIGraphicsBeginImageContextWithOptions(rect.size, false, 0)
        color.setFill(); UIRectFill(rect)
        let img = UIGraphicsGetImageFromCurrentImageContext()!
        UIGraphicsEndImageContext()
        return img.resizableImage(withCapInsets: .zero, resizingMode: .stretch)
    }
}
/// UIScrollView that blocks UIKit's scrollRectToVisible when scrolling is disabled.
/// Without this, focusing a text field calls scrollRectToVisible even with isScrollEnabled = false,
/// setting a non-zero contentOffset that hides the first player row behind the header.
private final class PinnedScrollView: UIScrollView {
    override func scrollRectToVisible(_ rect: CGRect, animated: Bool) {
        guard isScrollEnabled else { return }
        super.scrollRectToVisible(rect, animated: animated)
    }
#if DEBUG
    override var contentOffset: CGPoint {
        didSet {
            guard contentOffset != .zero, !isDragging, !isDecelerating else { return }
            print("⚠️ Player list offset shifted to \(contentOffset)")
            Thread.callStackSymbols.forEach { print("  \($0)") }
        }
    }
#endif
}

final class GameViewController: UIViewController, MFMessageComposeViewControllerDelegate, UIScrollViewDelegate {
    
     var isUmbrella: Bool = false   // true = mute double for ENTIRE game
    @IBAction private func closeTapped(_ sender: Any) {
        // capture the presenter BEFORE dismiss
        let presenter = navigationController?.presentingViewController ?? presentingViewController

        dismiss(animated: true) {
            // if presenter (ManagePlayers) is on a nav stack, pop to Home
            presenter?.navigationController?.popToRootViewController(animated: true)
        }
    }

    // MARK: - Outlets
    
    
    @IBOutlet private weak var umbrellaButton: UIButton!

    @IBOutlet weak var holeStatsTapped: UIView!
    
    @IBOutlet private weak var plusPointDollars: UIButton!
    @IBOutlet private weak var minusPointDollars: UIButton!
    @IBOutlet private weak var updateDollars: UIButton!
    
    @IBOutlet private weak var gameDollarsField: UILabel!
   
    
    @IBOutlet private weak var parOfHole: UILabel!
    
    @IBOutlet private weak var holePlaying: UILabel!
    
    @IBOutlet weak var alonePushed: UIButton!
    @IBOutlet private var scoreFields: [UITextField]!
    @IBOutlet private var playerMoneyFields: [UITextField]!
    
    @IBOutlet private var totalMoneyLabels: [UILabel]!
    
    @IBOutlet private var playerStrokesFields: [UITextField]!
    @IBOutlet private var playerNameLabels: [UILabel]!

    
    @IBOutlet weak var pressedPushed2: UIButton!
    @IBOutlet private weak var gameResultsButton: UIButton!
    @IBOutlet private weak var textHubButton: UIButton!
    // Press stepper (replaces pressedPushed2 visually)
    private var pressStepperContainer: UIView?
    private var pressTitleLabel: UILabel?
    private var pressLevelLabel: UILabel?
    private var pressMinusButton: UIButton?
    private var pressPlusButton: UIButton?
    // Bottom layout container
    private var bottomStackView: UIStackView?
    private var bottomSeparator: UIView?
    private weak var bottomRow1: UIStackView?  // Alone | Re-Roll | Roll | ↺
    private weak var reversePushed: UIButton?
    private weak var bottomRow2: UIStackView?  // Press | Hammer

    private var dollarStepper: UIStepper?
    private weak var liveSummaryWolfLabel: UILabel?
    private weak var liveSummarySkinsLabel: UILabel?
    private weak var liveSummaryNassauLabel: UILabel?
    private weak var liveSummaryPlayerLabel: UILabel?
    private weak var liveSummaryStrip: UIView?

    // Team Tee Game live UI
    private weak var teamTeeSeg: UISegmentedControl?
    private weak var teamTeePeek: UILabel?
    private weak var teamTeeContainer: UIStackView?
    private var teamTeeTabIndex = 0
    
    @IBOutlet weak var rerollPushed: UIButton!
    
    @IBOutlet weak var rollPushed: UIButton!
    @IBOutlet weak var w0: UIButton!
    @IBOutlet weak var w1: UIButton!
    @IBOutlet weak var w2: UIButton!
    @IBOutlet weak var w3: UIButton!
    @IBOutlet weak var w4: UIButton!
    private weak var w5: UIButton?
    private weak var w6: UIButton?

    private var wolfButtons: [UIButton] { [w0, w1, w2, w3, w4] + [w5, w6].compactMap { $0 } }

    @IBOutlet private weak var p0: UIButton!
    @IBOutlet private weak var p1: UIButton!
    @IBOutlet private weak var p2: UIButton!
    @IBOutlet private weak var p3: UIButton!
    @IBOutlet private weak var p4: UIButton!
    private weak var p5: UIButton?
    private weak var p6: UIButton?
    
    @IBOutlet weak var UpdateScores: UIButton!
    
    @IBOutlet weak var hammerButton: UIButton!
    @IBOutlet weak var rejectHammerButton: UIButton!
    // Hammer stepper (replaces hammerButton / rejectHammerButton visually)
    private var hammerStepperContainer: UIView?
    private var hammerTitleLabel: UILabel?
    private var hammerLevelLabel: UILabel?
    private var hammerMinusButton: UIButton?
    private var hammerPlusButton: UIButton?
    private static let hammerGreen = UIColor(displayP3Red: 0.751, green: 0.819, blue: 0.370, alpha: 1)
    
    @IBAction private func hammerTapped(_ sender: UIButton) {
        // Replaced by hammer stepper — button is hidden; action is a no-op
    }

    @IBOutlet private weak var wolfControlsStack: UIStackView!
    @IBOutlet private weak var scotchControlsStack: UIStackView!

    
    @IBAction private func rejectHammerTapped(_ sender: UIButton) {
        // Replaced by hammer stepper — button is hidden; action is a no-op
    }
    private let holeStatsSwitch = UISwitch()
    private var hasPromptedForThisHole = false
    private var hasPromptedFront9Submit = false
    private var proxButtons: [UIButton] { [p0, p1, p2, p3, p4] + [p5, p6].compactMap { $0 } }

    private var currentHole: Int = 0

    // Programmatic header labels replacing the fixed "Hole / Par" storyboard labels
    private weak var holeInfoLabel: UILabel?
    private weak var courseHeaderLabel: UILabel?
    private weak var livePillButton: UIButton?
    private weak var livePillHeightConstraint: NSLayoutConstraint?
    private weak var tournamentBannerView: UIView?
    private weak var tournamentBannerLabel: UILabel?

    var hole = (0)
 
    var playersFallback: [Player]?
    
    private var game: GameData? { GameManager.shared.currentGame }

    
    // MARK: - State
    
    private var isUmbrellaOn = false
    
    @IBAction private func textHubTapped(_ sender: Any) {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        let vc = sb.instantiateViewController(withIdentifier: "TextVC") // your Storyboard ID

        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .pageSheet

        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 18
        }

        present(nav, animated: true)
    }

    @IBAction func nassauTapped(_ sender: UIButton) {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        let vc = sb.instantiateViewController(withIdentifier: "NassauViewController") as! NassauViewController
        vc.gameData = GameManager.shared.currentGame

        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }
    @IBOutlet private weak var gameModeSegment: UISegmentedControl!
    @IBOutlet weak var nassauButton: UIButton?

    // MARK: - Player Sort
    private var isSortedByDollarGame = false
    private weak var sortButton: UIButton?
    private var sortButtonInstalled = false

    // Player row card backgrounds
    private var playerRowCardViews: [UIView] = []
    private var playerRowCardsInstalled = false

    // Extra scoring rows (seats 5–6) created programmatically for Wolf/Scotch 7-player games
    private var extraScoringRowsBuilt = false

    // One-time mute tip tooltip
    private static let muteTipShownKey = "com.wolfmore.muteLongPressTipShown.v2"

    // Storyboard subview upward shift to close gap below dynamic header
    private var ibSubviews: [UIView] = []
    private var storyboardContentShifted = false
    private var lastShiftedHeaderMaxY: CGFloat = 0
    // Original storyboard frames captured once before any shift. Shift is always
    // computed relative to these so the function is idempotent: re-running with
    // the same header height produces the same frame positions regardless of
    // how many times it has already been called.
    private var originalIBFrames: [ObjectIdentifier: CGRect] = [:]
    // Last shift value applied by applyStoryboardShiftIfNeeded.
    // repositionSortButton reads this to compute the sort button Y from the original frame.
    private var currentIBShift: CGFloat = 0
    // Column header labels — not IBOutlet-connected; found by text in viewDidLoad.
    private weak var colHeaderGame: UILabel?
    private weak var colHeaderHole: UILabel?
    private weak var colHeaderWolf: UILabel?
    private weak var colHeaderScore: UILabel?
    private weak var colHeaderProx: UILabel?

    // Scroll container for scoring page — enabled only when 7-player content overflows tab bar
    private var gameContentScrollView: UIScrollView?

    // Hole dot views for the dark green header
    private var holeDotViews: [UIView] = []
    private weak var holeDotContainer: UIView?

    // Dark green header
    private var gameHeaderView: UIView?
    private var gameHeaderInstalled = false
    private weak var scoringInfoButton: UIButton?
    private weak var standingsHeaderButton: UIButton?

    // $ Money / Pts toggle (Stableford mode only)
    private weak var stablefordToggle: UISegmentedControl?
    private var showingStablefordPoints = false

    private weak var liveNassauButton: UIButton?
    private var liveNassauInstalled = false
    private var liveNassauBottomConstraint: NSLayoutConstraint?

    private weak var syncBannerLabel: UILabel?

    private var liveTabBar: UIView?
    private var liveTabBarInstalled = false
    private var activeTabIndex = 0

    // Tournament new-day polling
    private var newDayPollTimer: Timer?
    private var isAdjustingScrollState = false
    private var newDayAlertShown = false
    private var liveTabScoreButton: UIButton?
    private var liveTabLiveButton: UIButton?
    private weak var liveTabLeaderboardButton: UIButton?
    private weak var liveWolfGridButton: UIButton?
    private var liveTabBarHeightConstraint: NSLayoutConstraint?
    private weak var liveContentVC: WolfSpectatorViewController?
    private var liveContentContainer: UIView?

    private var displayOrder: [Int] {
        guard let g = GameManager.shared.currentGame else { return Array(0..<MAX_PLAYERS) }
        let limit = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let all = Array(0..<limit)
        let active = all.filter { i in
            (g.playerActivated[safe: i] ?? false) &&
            !(g.playerNames[safe: i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let inactive = all.filter { !active.contains($0) }
        guard isSortedByDollarGame else {
            // Always put inactive/muted players at the bottom regardless of sort state
            return active + inactive
        }
        let current = max(0, min(g.totalHoles - 1, g.hole))
        let start   = max(0, min(g.totalHoles - 1, g.startHole ?? current))
        let holes: [Int] = start <= current
            ? Array(start...current)
            : Array(start..<g.totalHoles) + Array(0...current)
        let sorted = active.sorted { a, b in
            let ta = holes.reduce(0.0) { acc, h in acc + (g.playerMoney[safe: a]?[safe: h] ?? 0) }
            let tb = holes.reduce(0.0) { acc, h in acc + (g.playerMoney[safe: b]?[safe: h] ?? 0) }
            return ta < tb
        }
        return sorted + inactive
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        ibSubviews = view.subviews

        // Embed all storyboard views in a scroll view so 7-player content can scroll
        // above the tab bar on smaller screens. Disabled (acts as plain container) until
        // content overflows or the offset drifts; PinnedScrollView blocks scrollRectToVisible
        // while disabled so text-field focus can't shift the view unexpectedly.
        let gameScroll = PinnedScrollView()
        gameScroll.translatesAutoresizingMaskIntoConstraints = false
        gameScroll.showsVerticalScrollIndicator = true
        gameScroll.showsHorizontalScrollIndicator = false
        gameScroll.isScrollEnabled = false
        gameScroll.alwaysBounceVertical = false
        gameScroll.contentInsetAdjustmentBehavior = .never
        gameScroll.delegate = self
        view.addSubview(gameScroll)
        NSLayoutConstraint.activate([
            gameScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gameScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gameScroll.topAnchor.constraint(equalTo: view.topAnchor),
            gameScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        for sv in ibSubviews { gameScroll.addSubview(sv) }
        gameContentScrollView = gameScroll

        installUmbieHelp()
        
        installLongPressHelp()
        
        // ✅ Ensure we have a game loaded, then normalize (one time)
        if GameManager.shared.currentGame == nil {
            GameManager.shared.startNewGame()
        }
        GameManager.shared.normalizeCurrentIfNeeded()
        
        // Tournament mode uses nil scores to distinguish unplayed holes (for Stableford).
        // Seeding with par would cause unplayed holes to count as 1 pt each.
        if GameManager.shared.currentGame?.resolvedGameType != .tournament {
            GameManager.shared.seedScoresWithParsForActivePlayers()
        }
        
        // ✅ Apply mode-based visibility (Wolf vs 6-point)
        applyGameTypeUI()
        
        // --- Keyboard / tap-to-dismiss ---
        scoreFields.forEach {
            $0.keyboardType = .numberPad
            $0.inputAccessoryView = makeDoneToolbar()
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        
        // --- Totals labels ---
        totalMoneyLabels = totalMoneyLabels.sorted { $0.tag < $1.tag }
        for label in totalMoneyLabels {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
        }
        refreshTotalMoneyLabels()
        
        // --- Toggle button styling (these may be hidden depending on mode) ---
        setupToggleButton(rollPushed,     onColor: .label, offColor: .systemOrange, onTitle: "Roll",    offTitle: "Roll")
        setupToggleButton(rerollPushed,   onColor: .label, offColor: .systemOrange, onTitle: "Re-Roll", offTitle: "Re-Roll")
        setupToggleButton(alonePushed,    onColor: .label, offColor: .systemOrange, onTitle: "Double",   offTitle: "Alone")
        setupToggleButton(pressedPushed2, onColor: .label, offColor: .systemOrange, onTitle: "PERSISTENT PRESS",   offTitle: "PERSISTENT PRESS")
        pressedPushed2.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .heavy)

        // --- Score fields ---
        for (i, f) in scoreFields.enumerated() {
            f.tag = i
            f.keyboardType = .numberPad
            f.clearsOnBeginEditing = true  // storyboard already sets this; explicit here for parity with extra rows
            f.addTarget(self, action: #selector(scoreEdited(_:)), for: .editingDidEnd)
            f.addTarget(self, action: #selector(scoreChanged(_:)), for: .editingChanged)
            f.backgroundColor = .secondarySystemBackground
            f.textColor = .label
        }
        
        // --- Player money fields ---
        for (i, tf) in playerMoneyFields.enumerated() {
            tf.tag = i
            tf.isUserInteractionEnabled = false
            tf.textAlignment = .right
            tf.adjustsFontSizeToFitWidth = true
            tf.minimumFontSize = 9
            tf.accessibilityTraits = .staticText
        }
        
        // --- Button tags + styles ---
        for (i, b) in wolfButtons.enumerated() { b.tag = i }
        for (i, b) in proxButtons.enumerated() { b.tag = i }
        styleWolfButtons()

        // --- Player row long-press (mute/unmute mid-round) ---
        setupPlayerRowLongPress()

        // --- Initial paint ---
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
        
       
              
           
        // 👇 Take over back behavior
       
        addHoldRulesToGameModeSegment()
       
         //   let longPress = UILongPressGestureRecognizer(
          //      target: self,
           //     action: #selector(showNassauInfo(_:))
         //   )
         //   longPress.minimumPressDuration = 0.5
         //   nassauButton.addGestureRecognizer(longPress)
        
    
        navigationItem.backButtonTitle = "Players"
        holeStatsSwitch.isOn = !AppSettings.holeStatsPromptMuted
        holeStatsSwitch.addTarget(self, action: #selector(holeStatsSwitchChanged), for: .valueChanged)
        holeStatsTapped.isHidden = true

        // S column replaced by inline stroke indicators on name labels
        playerStrokesFields.forEach { $0.isHidden = true }

        // Elements moved to Stats/Settings screen
        gameModeSegment.isHidden = true

        NotificationCenter.default.addObserver(self, selector: #selector(handleReloadUI), name: .reloadUI, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRemoteMatchDidStart), name: .remoteMatchDidStart, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAppBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleKeyboardWillHide), name: UIResponder.keyboardWillHideNotification, object: nil)
        findColumnHeaderLabels()
    }

    @objc private func handleAppBackground() {
        autoSaveToHistory()
    }

    private func autoSaveToHistory() {
        guard let g = GameManager.shared.currentGame,
              let gameID = g.historyGameID else { return }

        let seats = 0..<min(MAX_PLAYERS, min(g.playerNames.count, g.playerActivated.count))
        for seat in seats where g.playerActivated[seat] {
            let name = g.playerNames[seat].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seat < g.scores.count else { continue }
            let nonNil = zip(g.scores[seat].prefix(STANDARD_HOLES), g.holeCommitted.prefix(STANDARD_HOLES))
                .filter { score, committed in score != nil && committed }
                .count
        }

        RoundStore.shared.upsertAllPlayersFromCurrentGame(gameID: gameID)
    }

    @objc private func handleRemoteMatchDidStart() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.installLiveNassauButtonIfNeeded()
            self.liveNassauButton?.isHidden = false
        }
    }

    @objc private func handleReloadUI() {
        applyGameTypeUI()
        paintEverythingForCurrentHole()
        installLiveTabBarIfNeeded()
        refreshTournamentBanner()
        updateLiveTabBarVisibility()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.isModalInPresentation = true
        // Sync local currentHole from the model every time the screen appears
        // so returning to an active game always shows the correct hole.
        if let g = GameManager.shared.currentGame {
            currentHole = g.hole
        }
        gameContentScrollView?.setContentOffset(.zero, animated: false)
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
        refreshTournamentBanner()
        installLiveNassauButtonIfNeeded()
        liveNassauButton?.isHidden = false
        updateLiveTabBarVisibility()
        Task { await BestBallSyncQueue.shared.flush() }
        submitBestBallBackfill()
        refreshSyncBanner()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent { navigationController?.isModalInPresentation = false }
        navigationController?.setNavigationBarHidden(false, animated: animated)
        newDayPollTimer?.invalidate()
        newDayPollTimer = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gameContentScrollView?.setContentOffset(.zero, animated: false)
        showFirstGameTipIfNeeded()
        showMuteTipBannerIfNeeded()
        startNewDayPollingIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        installSortButtonIfNeeded()
        installGameHeaderIfNeeded()
        installLiveTabBarIfNeeded()
        applyStoryboardShiftIfNeeded()      // sets currentIBShift; must run before repositionSortButton and layoutBottomControls
        let wasBuildDone = extraScoringRowsBuilt
        buildExtraScoringRowsIfNeeded()     // must run before applyAdaptiveColumnLayout so rows 5-6 are in the arrays
        applyAdaptiveColumnLayout()         // pins Score to trailing, flexes Name, shrinks Game/Hole proportionally — covers all rows
        repositionSortButton()              // uses updated playerNameLabels[0].frame.minX — idempotent
        layoutBottomControls()              // must run before installLiveNassauButtonIfNeeded
        installLiveNassauButtonIfNeeded()
        refreshPlayerRowCards()
        if !wasBuildDone && extraScoringRowsBuilt {
            styleWolfButtons()
            paintEverythingForCurrentHole()
            refreshTotalMoneyLabels()
        }
        relayoutScoringPage()
        // Z-order: gameHeader first so liveContentContainer lands above it; bar and nassau stay at front.
        if let header = gameHeaderView { view.bringSubviewToFront(header) }
        if let container = liveContentContainer { view.bringSubviewToFront(container) }
        if let bar = liveTabBar { view.bringSubviewToFront(bar) }
        // Only float to front when the button lives directly on view (legacy path); when embedded
        // in Row 7 its superview is the stack view and bringSubviewToFront would detach it.
        if let btn = liveNassauButton, btn.superview === view { view.bringSubviewToFront(btn) }
        installSyncBanner()
    }

    // MARK: - Dark green game header

    private func installGameHeaderIfNeeded() {
        guard !gameHeaderInstalled else { return }
        gameHeaderInstalled = true

        holePlaying.isHidden = true
        parOfHole.isHidden = true

        let darkGreen = UIColor(red: 0.118, green: 0.227, blue: 0.165, alpha: 1.0) // #1e3a2a

        let header = UIView()
        header.backgroundColor = darkGreen
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)
        gameHeaderView = header

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            // Height is driven by nav row bottom — set below after prevBtn is created
        ])

        // Ghost back button (top-left, safe area)
        let backBtn = UIButton(type: .system)
        backBtn.translatesAutoresizingMaskIntoConstraints = false
        backBtn.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        backBtn.layer.cornerRadius = 18
        backBtn.clipsToBounds = true
        backBtn.tintColor = .white
        let chevronCfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        backBtn.setImage(UIImage(systemName: "chevron.left", withConfiguration: chevronCfg), for: .normal)
        backBtn.addTarget(self, action: #selector(gameBackTapped), for: .touchUpInside)
        header.addSubview(backBtn)
        NSLayoutConstraint.activate([
            backBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            backBtn.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            backBtn.widthAnchor.constraint(equalToConstant: 36),
            backBtn.heightAnchor.constraint(equalToConstant: 36),
        ])

        // Info button (top-right, mirrors back button)
        let infoBtn = UIButton(type: .system)
        scoringInfoButton = infoBtn
        infoBtn.translatesAutoresizingMaskIntoConstraints = false
        infoBtn.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        infoBtn.layer.cornerRadius = 18
        infoBtn.clipsToBounds = true
        infoBtn.tintColor = .white
        let infoCfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        infoBtn.setImage(UIImage(systemName: "info.circle", withConfiguration: infoCfg), for: .normal)
        infoBtn.addTarget(self, action: #selector(scoringPageInfoTapped), for: .touchUpInside)
        header.addSubview(infoBtn)
        NSLayoutConstraint.activate([
            infoBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            infoBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            infoBtn.widthAnchor.constraint(equalToConstant: 44),
            infoBtn.heightAnchor.constraint(equalToConstant: 44),
        ])

        // Standings button (top-right, left of info button — only shown for local Stableford)
        let standingsBtn = UIButton(type: .system)
        standingsBtn.translatesAutoresizingMaskIntoConstraints = false
        standingsBtn.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        standingsBtn.layer.cornerRadius = 16
        standingsBtn.clipsToBounds = true
        standingsBtn.tintColor = .white
        standingsBtn.setTitle("Stableford", for: .normal)
        standingsBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        standingsBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 14, bottom: 5, right: 14)
        standingsBtn.addTarget(self, action: #selector(standingsTapped), for: .touchUpInside)
        standingsBtn.isHidden = true
        standingsHeaderButton = standingsBtn
        // Added to toggleRowStack below alongside the $ Money / Pts toggle.

        // Hole info label (centered, white, bold 17)
        let infoLabel = UILabel()
        infoLabel.textAlignment = .center
        infoLabel.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        infoLabel.textColor = .white
        infoLabel.adjustsFontSizeToFitWidth = true
        infoLabel.minimumScaleFactor = 0.6
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(infoLabel)
        NSLayoutConstraint.activate([
            infoLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            infoLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            infoLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backBtn.trailingAnchor, constant: 8),
            infoLabel.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -60),
        ])
        holeInfoLabel = infoLabel

        // Course name label (below info, white 60% opacity, size 12)
        let courseLabel = UILabel()
        courseLabel.textAlignment = .center
        courseLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        courseLabel.textColor = UIColor.white.withAlphaComponent(0.60)
        courseLabel.adjustsFontSizeToFitWidth = true
        courseLabel.minimumScaleFactor = 0.7
        courseLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(courseLabel)
        NSLayoutConstraint.activate([
            courseLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            courseLabel.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 3),
            courseLabel.leadingAnchor.constraint(greaterThanOrEqualTo: header.leadingAnchor, constant: 60),
            courseLabel.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -60),
        ])
        courseHeaderLabel = courseLabel

        // Live pill — shown below course name when a live session is active
        let pillBtn = UIButton(type: .system)
        pillBtn.translatesAutoresizingMaskIntoConstraints = false
        pillBtn.setTitleColor(.white, for: .normal)
        pillBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        pillBtn.backgroundColor = UIColor(red: 1, green: 0.27, blue: 0.27, alpha: 0.85)
        pillBtn.layer.cornerRadius = 9
        pillBtn.clipsToBounds = true
        pillBtn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        pillBtn.addTarget(self, action: #selector(livePillTapped), for: .touchUpInside)
        header.addSubview(pillBtn)
        let pillHeight = pillBtn.heightAnchor.constraint(equalToConstant: 0)
        pillHeight.isActive = true
        livePillButton = pillBtn
        livePillHeightConstraint = pillHeight
        NSLayoutConstraint.activate([
            pillBtn.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            pillBtn.topAnchor.constraint(equalTo: courseLabel.bottomAnchor, constant: 4),
        ])

        // Hole navigation row (Prev pill | dots | Next pill)
        let ghostPillBG = UIColor.white.withAlphaComponent(0.15)

        let prevBtn = UIButton(type: .system)
        prevBtn.translatesAutoresizingMaskIntoConstraints = false
        prevBtn.setTitle("< Prev", for: .normal)
        prevBtn.setTitleColor(.white, for: .normal)
        prevBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        prevBtn.backgroundColor = ghostPillBG
        prevBtn.layer.cornerRadius = 16
        prevBtn.clipsToBounds = true
        prevBtn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        prevBtn.addTarget(self, action: #selector(previousHoleTapped(_:)), for: .touchUpInside)
        header.addSubview(prevBtn)

        let nextBtn = UIButton(type: .system)
        nextBtn.translatesAutoresizingMaskIntoConstraints = false
        nextBtn.setTitle("Next >", for: .normal)
        nextBtn.setTitleColor(.white, for: .normal)
        nextBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        nextBtn.backgroundColor = ghostPillBG
        nextBtn.layer.cornerRadius = 16
        nextBtn.clipsToBounds = true
        nextBtn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        nextBtn.addTarget(self, action: #selector(nextHoleTapped(_:)), for: .touchUpInside)
        header.addSubview(nextBtn)

        // Dots container
        let dotsContainer = UIView()
        dotsContainer.translatesAutoresizingMaskIntoConstraints = false
        dotsContainer.backgroundColor = .clear
        header.addSubview(dotsContainer)

        // $ Money / Pts segmented toggle — hidden unless tournament (Stableford) mode is active
        let toggle = UISegmentedControl(items: ["$ Money", "Pts"])
        toggle.selectedSegmentIndex = 0
        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.addTarget(self, action: #selector(stablefordDisplayToggled(_:)), for: .valueChanged)
        toggle.isHidden = true
        toggle.widthAnchor.constraint(equalToConstant: 180).isActive = true
        stablefordToggle = toggle

        // Toggle row: $ Money/Pts control + Stableford standings pill side-by-side.
        // UIStackView collapses hidden items, so the row shrinks to zero when both are hidden.
        let toggleRowStack = UIStackView(arrangedSubviews: [toggle, standingsBtn])
        toggleRowStack.axis = .horizontal
        toggleRowStack.spacing = 8
        toggleRowStack.alignment = .center
        toggleRowStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(toggleRowStack)

        NSLayoutConstraint.activate([
            toggleRowStack.topAnchor.constraint(equalTo: pillBtn.bottomAnchor, constant: 4),
            toggleRowStack.centerXAnchor.constraint(equalTo: header.centerXAnchor),

            prevBtn.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            prevBtn.topAnchor.constraint(equalTo: toggleRowStack.bottomAnchor, constant: 8),
            prevBtn.heightAnchor.constraint(equalToConstant: 32),

            nextBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            nextBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            nextBtn.heightAnchor.constraint(equalToConstant: 32),

            dotsContainer.leadingAnchor.constraint(equalTo: prevBtn.trailingAnchor, constant: 6),
            dotsContainer.trailingAnchor.constraint(equalTo: nextBtn.leadingAnchor, constant: -6),
            dotsContainer.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            dotsContainer.heightAnchor.constraint(equalToConstant: 10),

            // Header height is content-driven: ends 12pt below the nav row
            header.bottomAnchor.constraint(equalTo: prevBtn.bottomAnchor, constant: 12),
        ])

        holeDotContainer = dotsContainer
        let initialDotCount = GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES
        buildHoleDots(in: dotsContainer, count: initialDotCount)

        buildTournamentBanner()
        updateStablefordToggleVisibility()
        refreshHoleInfoHeader()
        // Toggle visibility (and showingStablefordPoints) is now correct — repaint so
        // Stableford pts appear immediately instead of waiting for the first hole advance.
        paintEverythingForCurrentHole()
    }

    private func buildTournamentBanner() {
        let banner = UIView()
        banner.backgroundColor = UIColor(red: 1.0, green: 0.6, blue: 0.0, alpha: 0.18) // amber
        banner.layer.cornerRadius = 6
        banner.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.font = UIFont.systemFont(ofSize: 11, weight: .medium)
        label.textColor = UIColor(red: 0.7, green: 0.35, blue: 0.0, alpha: 1.0) // dark amber
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        label.translatesAutoresizingMaskIntoConstraints = false
        banner.addSubview(label)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tournamentBannerTapped))
        banner.addGestureRecognizer(tap)
        banner.isUserInteractionEnabled = true

        view.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: courseHeaderLabel!.bottomAnchor, constant: 4),
            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            banner.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),

            label.topAnchor.constraint(equalTo: banner.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -8),
        ])

        tournamentBannerView  = banner
        tournamentBannerLabel = label
        refreshTournamentBanner()
    }

    func refreshTournamentBanner() {
        guard let g = GameManager.shared.currentGame,
              g.resolvedGameType == .tournament || g.tournamentCode != nil else {
            tournamentBannerView?.isHidden = true
            return
        }
        let name = g.tournamentName ?? "Tournament"
        tournamentBannerLabel?.text = "🏆 TOURNEY  \(name)"
        tournamentBannerView?.isHidden = false
    }

    @objc private func tournamentBannerTapped() {
        guard let g = GameManager.shared.currentGame, let code = g.tournamentCode else { return }
        let name    = g.tournamentName ?? "Tournament"
        let type    = (g.tournamentGameType ?? "wolf").capitalized
        let scoring = (g.tournamentScoringType ?? "gross").capitalized

        let vc = UIViewController()
        vc.view.backgroundColor = .systemBackground

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor, constant: 32),
            stack.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -24),
        ])

        func row(_ title: String, _ value: String) -> UIView {
            let t = UILabel(); t.text = title
            t.font = UIFont.systemFont(ofSize: 13, weight: .regular); t.textColor = .secondaryLabel
            let v = UILabel(); v.text = value
            v.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
            let s = UIStackView(arrangedSubviews: [t, v])
            s.axis = .vertical; s.spacing = 2; return s
        }
        stack.addArrangedSubview(row("Tournament", name))
        stack.addArrangedSubview(row("Format", type))
        stack.addArrangedSubview(row("Scoring", scoring))
        stack.addArrangedSubview(row("Code", code))

        let leaveBtn = UIButton(type: .system)
        var cfg = UIButton.Configuration.filled()
        cfg.baseBackgroundColor = .systemRed
        cfg.baseForegroundColor = .white
        cfg.cornerStyle = .large
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)
        cfg.title = "Leave Tournament"
        leaveBtn.configuration = cfg
        leaveBtn.translatesAutoresizingMaskIntoConstraints = false
        leaveBtn.addAction(UIAction { [weak self, weak vc] _ in
            vc?.dismiss(animated: true) {
                let confirm = UIAlertController(
                    title: "Leave Tournament?",
                    message: "You will need your tournament code to rejoin. Your scores already submitted will be kept.",
                    preferredStyle: .alert
                )
                confirm.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                confirm.addAction(UIAlertAction(title: "Leave Tournament", style: .destructive) { [weak self] _ in
                    let ud = UserDefaults.standard
                    if let g = GameManager.shared.currentGame {
                        ud.set(g.tournamentCode,        forKey: "lastTournamentCode")
                        ud.set(g.tournamentMatchId,     forKey: "lastTournamentMatchId")
                        ud.set(g.groupCode,             forKey: "lastTournamentGroupCode")
                        ud.set(g.tournamentName,        forKey: "lastTournamentName")
                        ud.set(g.tournamentGameType,    forKey: "lastTournamentGameType")
                        ud.set(g.tournamentScoringType, forKey: "lastTournamentScoringType")
                    }
                    GameManager.shared.update { g in
                        g.tournamentCode        = nil
                        g.groupCode             = nil
                        g.tournamentMatchId     = nil
                        g.tournamentName        = nil
                        g.tournamentGameType    = nil
                        g.tournamentScoringType = nil
                    }
                    GameManager.shared.saveCurrent()
                    self?.refreshTournamentBanner()
                    self?.updateLiveTabBarVisibility()
                })
                self?.present(confirm, animated: true)
            }
        }, for: .touchUpInside)
        vc.view.addSubview(leaveBtn)
        NSLayoutConstraint.activate([
            leaveBtn.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 24),
            leaveBtn.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -24),
            leaveBtn.bottomAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
        ])

        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: nil, action: nil
        )
        vc.navigationItem.rightBarButtonItem?.primaryAction = UIAction { [weak vc] _ in
            vc?.dismiss(animated: true)
        }

        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .pageSheet
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    private func refreshHoleInfoHeader() {
        guard let g = GameManager.shared.currentGame else { return }
        let h = max(0, min(g.totalHoles - 1, g.hole))
        let courseH = g.courseHoleIndex(for: h)
        let par = g.courseParToPass[safe: courseH] ?? 4
        let rawSI = g.course.holeHandicaps[safe: courseH] ?? (courseH + 1)
        let si = max(1, min(STANDARD_HOLES, rawSI == 0 ? (courseH + 1) : rawSI))

        holeInfoLabel?.text = "Hole \(courseH + 1)  ·  Par \(par)  ·  HC \(si)"

        let storedName = g.course.name.trimmingCharacters(in: .whitespacesAndNewlines)
        courseHeaderLabel?.text = storedName.isEmpty ? "Custom Course" : storedName

        refreshHoleDots()
    }

    private func refreshHoleDots() {
        guard let g = GameManager.shared.currentGame else { return }
        let currentH = max(0, min(g.totalHoles - 1, g.hole))
        rebuildHoleDotsIfNeeded()
        for (i, dot) in holeDotViews.enumerated() {
            dot.backgroundColor = (i == currentH)
                ? .white
                : UIColor.white.withAlphaComponent(0.30)
        }
    }

    private func rebuildHoleDotsIfNeeded() {
        let expected = GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES
        guard holeDotViews.count != expected, let container = holeDotContainer else { return }
        holeDotViews.forEach { $0.removeFromSuperview() }
        holeDotViews.removeAll()
        container.layoutGuides.forEach { container.removeLayoutGuide($0) }
        buildHoleDots(in: container, count: expected)
    }

    private func buildHoleDots(in container: UIView, count: Int) {
        let dotSize: CGFloat    = count > STANDARD_HOLES ? 4 : 6
        let dotSpacing: CGFloat = count > STANDARD_HOLES ? 2 : 3
        var prevDot: UIView? = nil
        for i in 0..<count {
            let dot = UIView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.layer.cornerRadius = dotSize / 2
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.30)
            container.addSubview(dot)
            holeDotViews.append(dot)
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: dotSize),
                dot.heightAnchor.constraint(equalToConstant: dotSize),
                dot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            ])
            if let prev = prevDot {
                dot.leadingAnchor.constraint(equalTo: prev.trailingAnchor, constant: dotSpacing).isActive = true
            } else {
                dot.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor).isActive = true
            }
            if i == count - 1 {
                dot.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor).isActive = true
            }
            prevDot = dot
        }
        if let first = holeDotViews.first, let last = holeDotViews.last {
            let guide = UILayoutGuide()
            container.addLayoutGuide(guide)
            NSLayoutConstraint.activate([
                guide.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                first.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                last.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            ])
        }
    }

    private func repositionSortButton() {
        guard let btn = sortButton,
              let first = playerNameLabels.sorted(by: { $0.tag < $1.tag }).first else { return }
        // Compute from original storyboard frame + currentIBShift (set by applyStoryboardShiftIfNeeded
        // this same pass). This is idempotent: the result depends only on the original frame and the
        // current shift, not on whatever frame value is currently set.
        let firstMinY: CGFloat
        if let original = originalIBFrames[ObjectIdentifier(first)] {
            firstMinY = original.minY - currentIBShift
        } else {
            guard first.frame.minY > 0 else { return }
            firstMinY = first.frame.minY
        }
        // Column headers sit ~20pt above the first player row's center.
        let headerCenterY = firstMinY - 20
        let h: CGFloat = 26
        let w: CGFloat = 72
        btn.frame = CGRect(x: first.frame.minX, y: headerCenterY - h / 2, width: w, height: h)
    }

    // Column header labels are tagged in the storyboard (tags 1001-1005).
    private func capButtonDynamicType(_ btn: UIButton) {
        btn.maximumContentSizeCategory = .accessibilityMedium
    }

    private func findColumnHeaderLabels() {
        colHeaderGame  = view.viewWithTag(1001) as? UILabel
        colHeaderHole  = view.viewWithTag(1002) as? UILabel
        colHeaderProx  = view.viewWithTag(1003) as? UILabel
        colHeaderWolf  = view.viewWithTag(1004) as? UILabel
        colHeaderScore = view.viewWithTag(1005) as? UILabel
    }

    // Repositions every scoring-row column so the Score field is always pinned to the
    // trailing edge. Game and Hole shrink proportionally; Name fills the remainder.
    // Safe to call every viewDidLayoutSubviews pass — only touches .origin.x / .size.width.
    private func applyAdaptiveColumnLayout() {
        let vw = view.bounds.width
        guard vw > 10 else { return }

        // Storyboard designed for 393 pt. Fixed overhead per row (px that can't shrink):
        //   leftMargin(14) + game-hole gap(1) + hole-prox gap(3)
        //   + prox(36) + wolf(36) + wolf-name gap(6) + name-score gap(3)
        //   + score(44) + rightMargin(12) = 155
        let leftMargin:  CGFloat = 14
        let rightMargin: CGFloat = 12
        let proxW:       CGFloat = 36
        let wolfW:       CGFloat = 36
        let scoreW:      CGFloat = 44
        let ghGap:       CGFloat = 1
        let hpGap:       CGFloat = 3
        let pwGap:       CGFloat = 6   // min gap between Prox and Wolf; taken from Name, not Game/Hole
        let wnGap:       CGFloat = 6
        let nsGap:       CGFloat = 3

        // fixedOverhead excludes pwGap so Game/Hole scaling is unaffected; Name absorbs it instead.
        let fixedOverhead = leftMargin + ghGap + hpGap + proxW + wolfW + wnGap + nsGap + scoreW + rightMargin
        let flex = vw - fixedOverhead          // space shared by Game + Hole + Name

        let designGameW: CGFloat = 77
        let designHoleW: CGFloat = 55
        let designNameW: CGFloat = 106
        let designTotal  = designGameW + designHoleW + designNameW   // 238

        let scale  = flex / designTotal
        let gameW  = max(44, (designGameW * scale).rounded())
        let holeW  = max(36, (designHoleW * scale).rounded())

        let gameX  = leftMargin
        let holeX  = gameX + gameW + ghGap
        let proxX  = holeX + holeW + hpGap
        let wolfX  = proxX + proxW + pwGap
        let nameX  = wolfX + wolfW + wnGap
        let scoreX = vw - rightMargin - scoreW
        let nameW  = max(62, scoreX - nsGap - nameX)

        func resize(_ v: UIView?, x: CGFloat, w: CGFloat) {
            guard let v else { return }
            var f = v.frame; f.origin.x = x; f.size.width = w; v.frame = f
        }
        func moveX(_ v: UIView?, x: CGFloat) {
            guard let v else { return }
            var f = v.frame; f.origin.x = x; v.frame = f
        }

        for lbl in totalMoneyLabels  { resize(lbl, x: gameX, w: gameW) }
        for fld in playerMoneyFields { resize(fld, x: holeX, w: holeW) }
        for btn in proxButtons       { moveX(btn, x: proxX) }
        for btn in wolfButtons       { moveX(btn, x: wolfX) }
        for lbl in playerNameLabels  { resize(lbl, x: nameX, w: nameW) }
        for fld in scoreFields       { moveX(fld, x: scoreX) }

        // Header labels (no IBOutlet — found by text in viewDidLoad)
        resize(colHeaderGame,  x: gameX,  w: gameW)
        resize(colHeaderHole,  x: holeX,  w: holeW)
        moveX(colHeaderProx,   x: proxX)
        moveX(colHeaderWolf,   x: wolfX)
        moveX(colHeaderScore,  x: scoreX)
        // Sort button follows playerNameLabels[0].frame.minX — repositionSortButton() handles it.
    }

    private func applyStoryboardShiftIfNeeded() {
        guard let header = gameHeaderView,
              header.frame.maxY > 50 else { return }

        let headerMaxY = header.frame.maxY

        // Capture original (pre-shift) frames once, on the first valid layout pass.
        // We require score fields to be non-zero so we know Auto Layout has finished.
        if originalIBFrames.isEmpty {
            let sortedFields = scoreFields.sorted(by: { $0.tag < $1.tag })
            guard let firstField = sortedFields.first, firstField.frame != .zero else { return }
            for sv in ibSubviews where sv.frame != .zero {
                originalIBFrames[ObjectIdentifier(sv)] = sv.frame
            }
        }
        guard !originalIBFrames.isEmpty else { return }

        // Skip if the header hasn't moved since our last apply — no work to do.
        guard lastShiftedHeaderMaxY != headerMaxY else { return }

        // Compute shift entirely from the original frames (idempotent: same inputs → same output
        // regardless of how many times this has already run or what the current frames are).
        // This prevents compound shifts when the nav-bar transition temporarily widens the safe
        // area and changes headerMaxY mid-animation.
        let originalTopmostY = ibSubviews
            .filter { !$0.isHidden }
            .compactMap { originalIBFrames[ObjectIdentifier($0)]?.minY }
            .filter { $0 >= 0 }
            .min() ?? 0
        guard originalTopmostY > 0 else { return }

        let targetTopmostY = headerMaxY + 4
        let shift = originalTopmostY - targetTopmostY

        storyboardContentShifted = true
        lastShiftedHeaderMaxY = headerMaxY
        currentIBShift = shift

        for sv in ibSubviews {
            guard let original = originalIBFrames[ObjectIdentifier(sv)] else { continue }
            var f = original
            f.origin.y -= shift
            sv.frame = f
        }

        playerRowCardViews.forEach { $0.removeFromSuperview() }
        playerRowCardViews.removeAll()
        playerRowCardsInstalled = false
    }

    private func installSortButtonIfNeeded() {
        let labels = playerNameLabels.sorted(by: { $0.tag < $1.tag })
        guard !sortButtonInstalled,
              let firstLabel = labels.first,
              let superview = firstLabel.superview else { return }
        sortButtonInstalled = true

        // ── Sort pill lives in the header row at the player-name column (frame-based) ───
        let btn = UIButton(type: .custom)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        btn.setTitleColor(.label, for: .normal)
        btn.backgroundColor = UIColor.systemGray6
        btn.layer.cornerRadius = 11
        btn.layer.borderWidth = 1
        btn.layer.borderColor = UIColor.systemGray3.cgColor
        btn.layer.masksToBounds = true
        btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        btn.addTarget(self, action: #selector(sortButtonTapped), for: .touchUpInside)
        superview.addSubview(btn)

        sortButton = btn
        updateSortButtonTitle()
    }

    private func refreshPlayerRowCards() {
        let labels = playerNameLabels.sorted(by: { $0.tag < $1.tag })
        guard !playerRowCardsInstalled,
              let superview = labels.first?.superview,
              let firstFrame = labels.first?.frame,
              firstFrame != .zero else { return }
        playerRowCardsInstalled = true

        playerRowCardViews.forEach { $0.removeFromSuperview() }
        playerRowCardViews.removeAll()

        for label in labels {
            let cardView = UIView()
            cardView.backgroundColor = UIColor.secondarySystemGroupedBackground
            cardView.layer.cornerRadius = 8
            cardView.layer.borderWidth = 0.5
            cardView.layer.borderColor = UIColor.separator.cgColor
            let y = label.frame.minY - 6
            let h = label.frame.height + 12
            cardView.frame = CGRect(x: 0, y: y, width: superview.bounds.width, height: h)
            superview.insertSubview(cardView, at: 0)
            playerRowCardViews.append(cardView)
        }
    }

    private func installLiveNassauButtonIfNeeded() {
        guard !liveNassauInstalled else { return }
        liveNassauInstalled = true

        let amber = UIColor(red: 0.831, green: 0.725, blue: 0.416, alpha: 1.0)
        let headerGreen = UIColor(red: 0.118, green: 0.227, blue: 0.165, alpha: 1.0)
        var cfg = UIButton.Configuration.filled()
        cfg.title = "Remote Match"
        cfg.image = UIImage(systemName: "dot.radiowaves.left.and.right")
        cfg.imagePlacement = .leading
        cfg.imagePadding = 6
        cfg.cornerStyle = .capsule
        cfg.baseBackgroundColor = amber
        cfg.baseForegroundColor = headerGreen
        cfg.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            return out
        }
        let btn = UIButton(configuration: cfg)
        btn.addTarget(self, action: #selector(liveNassauTapped), for: .touchUpInside)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.isHidden = false
        view.addSubview(btn)

        let bottomCon = btn.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        NSLayoutConstraint.activate([
            btn.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            bottomCon,
        ])
        liveNassauBottomConstraint = bottomCon
        liveNassauButton = btn
        updateLiveNassauButtonPosition()
    }

    private func updateLiveNassauButtonPosition() {
        guard let btn = liveNassauButton, btn.superview === view else { return }
        let tabBarHeight: CGFloat
        if let bar = liveTabBar, !bar.isHidden {
            tabBarHeight = liveTabBarHeightConstraint?.constant ?? 44
        } else {
            tabBarHeight = 0
        }
        liveNassauBottomConstraint?.constant = -(16 + tabBarHeight)
        // MUST stay async — do not make this call synchronous.
        // In Nassau mode, viewWillAppear calls installLiveNassauButtonIfNeeded(), which
        // calls here, which would call view.layoutIfNeeded() before the real layout cycle
        // starts. That premature drain causes applyStoryboardShiftIfNeeded to run inside
        // layoutIfNeeded's passes, so repositionSortButton and layoutBottomControls never
        // see the post-shift coordinates. Deferring to the next run-loop turn lets the
        // normal viewDidLayoutSubviews sequence finish first; the animation fires cleanly
        // after the shift has already been applied.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }
    }

    @objc private func liveNassauTapped() {
        let g = GameManager.shared.currentGame
        let sheet = UIAlertController(title: "Remote Match", message: nil, preferredStyle: .actionSheet)

        if let matchId = g?.remoteMatchId {
            sheet.addAction(UIAlertAction(title: "Open Active Match", style: .default) { [weak self] _ in
                guard let self else { return }
                Task {
                    do {
                        let match = try await SupabaseService.shared.fetchMatch(id: matchId)
                        await MainActor.run {
                            guard let nav = self.navigationController else { return }
                            RemoteMatchRouter.open(match, from: nav)
                        }
                    } catch {
                        await MainActor.run {
                            let ac = UIAlertController(title: "Error", message: error.localizedDescription,
                                                       preferredStyle: .alert)
                            ac.addAction(UIAlertAction(title: "OK", style: .default))
                            self.present(ac, animated: true)
                        }
                    }
                }
            })
        }

        sheet.addAction(UIAlertAction(title: "Start Remote Match", style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.startRemoteMatch(from: self)
        })
        sheet.addAction(UIAlertAction(title: "Join with Code", style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.joinRemoteMatch(from: self)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 40, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    // MARK: - Live Tab Bar

    private func installLiveTabBarIfNeeded() {
        guard !liveTabBarInstalled else { return }
        liveTabBarInstalled = true

        let wolfGreen = UIColor(red: 0.10, green: 0.33, blue: 0.18, alpha: 1.0)

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.97)
        bar.layer.borderWidth = 0.5
        bar.layer.borderColor = UIColor.separator.cgColor
        bar.layer.zPosition = 1000
        self.view.addSubview(bar)

        let heightCon = bar.heightAnchor.constraint(equalToConstant: 44)
        liveTabBarHeightConstraint = heightCon
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            heightCon,
        ])

        func makeTabButton(icon: String, title: String) -> UIButton {
            var cfg = UIButton.Configuration.plain()
            cfg.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
            cfg.title = title
            cfg.imagePlacement = .leading
            cfg.imagePadding = 4
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 12, weight: .semibold),
                    maximumPointSize: 16,
                    compatibleWith: self?.traitCollection)
                return a
            }
            cfg.titleLineBreakMode = .byTruncatingTail
            let btn = UIButton(configuration: cfg)
            btn.tintColor = .secondaryLabel
            capButtonDynamicType(btn)
            return btn
        }

        let scoreBtn = makeTabButton(icon: "target", title: "Score")
        scoreBtn.addTarget(self, action: #selector(liveTabScoreTapped), for: .touchUpInside)

        let liveBtn = makeTabButton(icon: "tv", title: "Live")
        liveBtn.addTarget(self, action: #selector(liveTabLiveTapped), for: .touchUpInside)

        let leaderboardBtn = makeTabButton(icon: "trophy", title: "Leaderboard")
        leaderboardBtn.addTarget(self, action: #selector(liveTabLeaderboardTapped), for: .touchUpInside)
        leaderboardBtn.isHidden = true

        // Stack distributes widths automatically: 50/50 when leaderboard hidden, 33/33/33 when shown
        let btnStack = UIStackView(arrangedSubviews: [scoreBtn, liveBtn, leaderboardBtn])
        btnStack.axis         = .horizontal
        btnStack.distribution = .fillEqually
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(btnStack)
        NSLayoutConstraint.activate([
            btnStack.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            btnStack.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            btnStack.topAnchor.constraint(equalTo: bar.topAnchor),
            btnStack.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        // Pulsing green dot anchored near the trailing edge of the Live Wolf button
        let dot = UIView()
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.backgroundColor = UIColor(red: 0.2, green: 1.0, blue: 0.4, alpha: 1)
        dot.layer.cornerRadius = 4
        dot.isUserInteractionEnabled = false
        bar.addSubview(dot)

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0; pulse.toValue = 0.2
        pulse.duration = 0.85; pulse.autoreverses = true; pulse.repeatCount = .infinity
        dot.layer.add(pulse, forKey: "livePulse")

        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            dot.centerYAnchor.constraint(equalTo: liveBtn.centerYAnchor),
            dot.trailingAnchor.constraint(equalTo: liveBtn.trailingAnchor, constant: -8),
        ])

        liveTabBar            = bar
        liveTabScoreButton    = scoreBtn
        liveTabLiveButton     = liveBtn
        liveTabLeaderboardButton = leaderboardBtn
        activeTabIndex = 0
        scoreBtn.tintColor = wolfGreen
        updateLiveTabBarVisibility()
        updateLiveNassauButtonPosition()
    }

    private func updateLiveTabBarVisibility() {
        let isLive           = GameManager.shared.currentGame?.liveSessionId    != nil
        let isLiveTournament = GameManager.shared.currentGame?.tournamentMatchId != nil

        // Show bar only when Live Wolf or a Live & Connected tournament is active
        liveTabBar?.isHidden = !(isLive || isLiveTournament)
        if !isLive { hideLiveContent() }

        // Live Wolf tab: only when a live session is running
        liveTabLiveButton?.isHidden = !isLive
        // Leaderboard tab: only when participating in a Live & Connected tournament
        liveTabLeaderboardButton?.isHidden = !isLiveTournament
        // Bottom grid button: "Live" when session is active, "Go Live" when not
        if var cfg = liveWolfGridButton?.configuration {
            cfg.title = isLive ? "Live" : "Go Live"
            liveWolfGridButton?.configuration = cfg
        }

        // 50 pt for all three tabs, 44 pt for any two-tab combination
        liveTabBarHeightConstraint?.constant = (isLive && isLiveTournament) ? 50 : 44
        updateLiveNassauButtonPosition()

        // Live pill under course name
        if isLive {
            let g = GameManager.shared.currentGame
            var pillText = "● Live · Share"
            if let eventCode = g?.liveLinkedEventCode, !eventCode.isEmpty {
                pillText = "● Live · Share · Event \(eventCode)"
            }
            livePillButton?.setTitle(pillText, for: .normal)
            livePillHeightConstraint?.constant = 18
            livePillButton?.isHidden = false
        } else {
            livePillHeightConstraint?.constant = 0
            livePillButton?.isHidden = true
        }
    }

    @objc private func livePillTapped() {
        WolfActions.presentGoLive(from: self)
    }

    @objc private func liveTabScoreTapped() { hideLiveContent() }

    @objc private func liveTabLiveTapped() { showLiveContent() }

    @objc private func liveTabLeaderboardTapped() {
        guard let code = GameManager.shared.currentGame?.tournamentCode else { return }
        let gameType = GameManager.shared.currentGame?.tournamentGameType
        let sfEnabled = GameManager.shared.currentGame?.tournamentStablefordEnabled ?? false
        let vc = TournamentLeaderboardViewController(code: code, gameType: gameType, stablefordEnabled: sfEnabled)
        navigationController?.pushViewController(vc, animated: true)
    }

    private func selectScoreTab() {
        let wolfGreen = UIColor(red: 0.10, green: 0.33, blue: 0.18, alpha: 1.0)
        liveTabScoreButton?.tintColor = wolfGreen
        liveTabLiveButton?.tintColor = .secondaryLabel
        liveTabLeaderboardButton?.tintColor = .secondaryLabel
        activeTabIndex = 0
    }

    private func selectLiveTab() {
        let wolfGreen = UIColor(red: 0.10, green: 0.33, blue: 0.18, alpha: 1.0)
        liveTabScoreButton?.tintColor = .secondaryLabel
        liveTabLiveButton?.tintColor = wolfGreen
        liveTabLeaderboardButton?.tintColor = .secondaryLabel
        activeTabIndex = 1
    }

    private func showLiveContent() {
        guard liveContentVC == nil,
              let code = GameManager.shared.currentGame?.liveSessionCode,
              !code.isEmpty,
              let bar = liveTabBar else { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = .systemBackground
        container.layer.zPosition = 999
        // Insert below bar, then push gameHeader behind so live content and its toolbar receive touches.
        self.view.insertSubview(container, belowSubview: bar)
        if let header = gameHeaderView { view.insertSubview(header, belowSubview: container) }

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.topAnchor.constraint(equalTo: view.topAnchor),
            container.bottomAnchor.constraint(equalTo: bar.topAnchor),
        ])

        let vc = WolfSpectatorViewController()
        vc.sessionCode = code
        vc.isEmbedded = true
        addChild(vc)
        vc.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(vc.view)
        NSLayoutConstraint.activate([
            vc.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            vc.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            vc.view.topAnchor.constraint(equalTo: container.topAnchor),
            vc.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        vc.didMove(toParent: self)

        liveContentVC = vc
        liveContentContainer = container
        selectLiveTab()
    }

    private func hideLiveContent() {
        guard let vc = liveContentVC else {
            selectScoreTab()
            return
        }
        vc.willMove(toParent: nil)
        vc.view.removeFromSuperview()
        vc.removeFromParent()
        liveContentVC = nil
        liveContentContainer?.removeFromSuperview()
        liveContentContainer = nil
        selectScoreTab()
    }

    @objc private func sortButtonTapped() {
        isSortedByDollarGame.toggle()
        updateSortButtonTitle()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
    }

    private func updateSortButtonTitle() {
        sortButton?.setTitle("Sort", for: .normal)
    }

    deinit {
        NotificationCenter.default.removeObserver(self, name: .reloadUI, object: nil)
    }
    @objc private func holeStatsSwitchChanged(_ sender: UISwitch) {
        AppSettings.holeStatsPromptMuted = !sender.isOn
    }
    private func addHoldRulesToGameModeSegment() {
        let lp = UILongPressGestureRecognizer(target: self,
                                              action: #selector(gameModeSegmentHeld(_:)))
        lp.minimumPressDuration = 0.5
        lp.cancelsTouchesInView = false   // keeps normal taps working
        gameModeSegment.addGestureRecognizer(lp)
    }
    @objc private func showNassauInfo(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }

        let message = """
  Nassau is a side game that runs in parallel with whatever main game you are playing.

  It tracks separate match-play bets for:
  • Front 9
  • Back 9
  • 18-hole total

  Nassau does not replace Wolf, Skins, Hammer, or other formats. It simply runs automtically, alongside them as an additional side game.

  WolfMore uses a default $1 Nassau bet. Players can apply any multiplier they choose to match their group's usual stakes.

  WolfMore automatically starts a Nassau press bet whenever a side falls 2-down. A press creates an additional parallel bet and does not replace the original Nassau bet.

  Press bets apply separately to the Front 9 and Back 9 matches.
  """

        let alert = UIAlertController(
            title: "How Nassau Works",
            message: message,
            preferredStyle: .alert
        )

        alert.addAction(UIAlertAction(title: "Got It", style: .default))
        present(alert, animated: true)
    }
    @objc private func gameModeSegmentHeld(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began else { return }

        let ac = UIAlertController(
            title: "Scoring Rules",
            message: allThreeGameRulesText(),
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
    
    private func allThreeGameRulesText() -> String {
        """
        • Teams of two vs two or three

        6-Point Scotch
        • 2 points low ball
        • 2 points low team total
        • 1 point prox
        • 1 point birdie
        • Sweep all 6 points and points double. Umbie button can mute this double.

        2-Point
        • 1 point team low ball
        • 1 point team low total

        1-Point
        • 1-Point team low ball

        Match Play
        \(matchPlayRules())

        Best Ball
        \(bestBallRules())
        """
    }

    private func sixPointRules() -> String {
        """
        • Teams of two vs two or three
        • 2 points low ball
        • 2 points low team total
        • 1 point prox
        • 1 point birdie
        • Sweep all 6 points and points double unless muted by umbie button
        """
    }

    private func twoPointRules() -> String {
        """
        • Teams of two vs two or three
        • 1 point low ball
        • 1 point low team total
        """
    }

    private func onePointRules() -> String {
        """
        • Teams of two vs two or three
        • 1 point low ball
        """
    }

    private func matchPlayRules() -> String {
        """
        • Fixed teams assigned before the round
        • Each hole is won, lost, or halved
        • The team that wins more holes wins the match
        • A stake is paid per hole — no accumulation
        • The match ends when one team leads by more holes than remain
        • Handicap strokes apply on the holes with the lowest stroke index
        • Supports 36-hole rounds (same course played twice back-to-back)
        • Dual Match: two simultaneous 1v1 matches within the group
        """
    }

    private func bestBallRules() -> String {
        """
        • Fixed teams assigned before the round
        • Each player plays their own ball every hole
        • The best net score on each team counts for that hole
        • Running totals accumulate across all 18 holes — no per-hole stake
        • The team with the lowest cumulative best-net total wins
        • Handicap strokes apply using each player's index vs the field's lowest
        • Needs 2+ players per team (Dual Match not available)
        """
    }

    private func allRules() -> String {
        """
        6-Point Scotch:
        \(sixPointRules())

        2-Point:
        \(twoPointRules())

        1-Point:
        \(onePointRules())

        Match Play:
        \(matchPlayRules())

        Best Ball:
        \(bestBallRules())
        """
    }

 
    

    private func presentRules(title: String, message: String) {
        let ac = UIAlertController(title: title, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }

    @objc private func gameBackTapped() {
        if let nav = navigationController {
            // Pop back to PlayerSetupViewController if it's in the stack
            if let setupVC = nav.viewControllers.last(where: { $0 is PlayerSetupViewController }) {
                nav.popToViewController(setupVC, animated: true)
            } else {
                nav.popViewController(animated: true)
            }
            return
        }
        dismiss(animated: true)
    }

    @objc private func scoringPageInfoTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "How to Play", style: .default) { [weak self] _ in
            guard let self else { return }
            let vc = HowToPlayViewController()
            vc.modalPresentationStyle = .formSheet
            vc.sheetPresentationController?.detents = [.large()]
            vc.sheetPresentationController?.prefersGrabberVisible = true
            self.present(vc, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Scoring Tips", style: .default) { [weak self] _ in
            self?.showScoringTips()
        })
        sheet.addAction(UIAlertAction(title: "Change Course", style: .default) { [weak self] _ in
            self?.changeCourse()
        })
        sheet.addAction(UIAlertAction(title: "Change Handicap", style: .default) { [weak self] _ in
            self?.changeHandicap()
        })
        sheet.addAction(UIAlertAction(title: "Change Base $ Bet", style: .default) { [weak self] _ in
            self?.changeBaseStake()
        })
        sheet.addAction(UIAlertAction(title: "Pass Game to Another Phone", style: .default) { [weak self] _ in
            self?.passGame()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentActionSheet(sheet, from: scoringInfoButton)
    }

    private func changeBaseStake() {
        guard let g = GameManager.shared.currentGame else { return }
        let current = g.gameHoleDollarsArray[safe: g.hole] ?? 2.0
        let currentStr = current == current.rounded() ? String(Int(current)) : String(format: "%.2f", current)

        let ac = UIAlertController(
            title: "Change Base $ Bet",
            message: "Applies to all 18 holes.",
            preferredStyle: .alert)
        ac.addTextField { tf in
            tf.keyboardType = .decimalPad
            tf.placeholder  = "e.g. 5"
            tf.text         = currentStr
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Apply", style: .default) { [weak self] _ in
            guard let self,
                  let text = ac.textFields?.first?.text?.trimmingCharacters(in: .whitespaces),
                  let entered = Double(text), entered >= 1 else { return }
            let amount = entered.rounded()   // snap to $1 increments
            GameManager.shared.update { g in
                g.gameHoleDollarsArray = Array(repeating: amount, count: STANDARD_HOLES)
                g.holeBaseAmount       = Array(repeating: amount, count: STANDARD_HOLES)
            }
            GameManager.shared.saveCurrent()
            self.refreshForCurrentHole()
            self.paintEverythingForCurrentHole()
        })
        present(ac, animated: true)
    }

    private func changeHandicap() {
        guard let g = GameManager.shared.currentGame else { return }
        let sheet = UIAlertController(title: "Change Handicap", message: "Select a player", preferredStyle: .actionSheet)
        let hcLimit = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let seats = 0..<min(hcLimit, min(g.playerNames.count, g.playerActivated.count, g.hcPlayers.count))
        for seat in seats where g.playerActivated[seat] {
            let name = g.playerNames[seat].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let currentHC = g.hcPlayers[seat]
            sheet.addAction(UIAlertAction(title: "\(name)  (HC \(HandicapField.displayString(for: currentHC)))", style: .default) { [weak self] _ in
                self?.editHandicap(for: seat, name: name, currentHC: currentHC)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentActionSheet(sheet, from: scoringInfoButton)
    }

    private func editHandicap(for seat: Int, name: String, currentHC: Int) {
        let ac = UIAlertController(title: name, message: "Enter course handicap", preferredStyle: .alert)
        ac.addTextField { tf in
            tf.keyboardType = .numbersAndPunctuation
            tf.text = HandicapField.displayString(for: currentHC)
            tf.placeholder = "e.g. 12 or +2"
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Save", style: .default) { [weak ac] _ in
            let text = ac?.textFields?.first?.text ?? ""
            let hc = HandicapField.parseValue(from: text) ?? currentHC
            GameManager.shared.update { g in g.hcPlayers[seat] = hc }
            GameManager.shared.saveCurrent()
            NotificationCenter.default.post(name: .reloadUI, object: nil)
        })
        present(ac, animated: true)
    }

    private func changeCourse() {
        let sb = UIStoryboard(name: "Main", bundle: nil)
        guard let vc = sb.instantiateViewController(withIdentifier: "CoursePickerVC") as? CoursePickerViewController else { return }
        vc.onPickCourse = { [weak self] courseID in
            guard let self,
                  let picked = CourseLibrary.shared.courses.first(where: { $0.id == courseID }) else { return }
            self.presentCourseSetupIfNeeded(picked) { [weak self] playAsEighteen in
                guard let self else { return }
                GameManager.shared.applyCourse(picked, playAsEighteen: playAsEighteen)
                GameManager.shared.saveCurrent()
                NotificationCenter.default.post(name: .reloadUI, object: nil)
                self.navigationController?.popViewController(animated: true)
            }
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func showScoringTips() {
        let ac = UIAlertController(title: "Scoring Tips", message: """
        Long press a player name to mute them mid-round (e.g. they leave early). Their scores from holes already played are kept.

        W = Wolf partner buttons
        P = Prox (closest to pin)

        Roll / Re-Roll — doubles the hole stake
        Alone — Lone Wolf, also doubles the stake
        Press — adds the base stake to all remaining holes in the half
        Hammer — adds the base stake to the current hole bet

        Bet formats and stakes can be customized in Settings.

        Long press most buttons for a full description.
        """, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Got It", style: .default))
        present(ac, animated: true)
    }

    private func passGame() {
        guard let game = GameManager.shared.currentGame else { return }

        let spinner = UIActivityIndicatorView(style: .large)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        Task {
            defer { spinner.removeFromSuperview() }
            do {
                let code = try await SupabaseService.shared.uploadSharedGame(game)
                var comps = URLComponents()
                comps.scheme = "wolfmore"
                comps.host   = "game"
                comps.queryItems = [URLQueryItem(name: "code", value: code)]
                guard let url = comps.url else { return }

                await MainActor.run {
                    let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                    av.popoverPresentationController?.sourceView = self.scoringInfoButton ?? self.view
                    self.present(av, animated: true)
                }
            } catch {
                await MainActor.run {
                    let ac = UIAlertController(title: "Share Failed",
                                               message: error.localizedDescription,
                                               preferredStyle: .alert)
                    ac.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(ac, animated: true)
                }
            }
        }
    }

    private func setRejectHammerEnabled(_ on: Bool) { /* replaced by hammer stepper */ }

    
    @inline(__always)
    private func moneyStringNoMinus(_ x: Double) -> String {
        plainMoneyFmt.string(from: NSNumber(value: abs(x))) ?? String(format: "%.1f", abs(x))
    }

    @inline(__always)
    

    private func refreshTotalMoneyLabels() {
        guard let g = GameManager.shared.currentGame else { return }
        if g.tournamentGameType == "scramble" {
            showScrambleRunningScore(g: g)
            return
        }
        if g.resolvedGameType == .tournament || g.tournamentGameType == "stableford" {
            if showingStablefordPoints {
                refreshTournamentTotalPoints(g: g)
            } else {
                let current = max(0, min(g.totalHoles - 1, g.hole))
                let start   = max(0, min(g.totalHoles - 1, g.startHole ?? current))
                let holesToSum: [Int] = start <= current
                    ? Array(start...current)
                    : Array(start..<g.totalHoles) + Array(0...current)
                var totals = Array(repeating: 0.0, count: MAX_PLAYERS)
                for hole in holesToSum {
                    let p = GameManager.shared.computeHolePayout(
                        hole: hole, umbePressed: g.isUmbrella, modeOverride: .sixPointScotch)
                    for i in 0..<min(totals.count, p.count) { totals[i] += p[i] }
                }
                let order = displayOrder
                for i in 0..<min(totalMoneyLabels.count, MAX_PLAYERS) {
                    let seat = order[safe: i] ?? i
                    let isActive = g.playerActivated[safe: seat] ?? true
                    setTotalMoneyLabel(totalMoneyLabels[i], seat < totals.count ? totals[seat] : 0)
                    totalMoneyLabels[i].alpha = isActive ? 1.0 : 0.4
                }
            }
            return
        }
        // Hybrid Wolf+Stableford: show Stableford running totals when Pts tab is active
        if g.tournamentStablefordEnabled == true && showingStablefordPoints {
            refreshTournamentTotalPoints(g: g)
            return
        }

        let current = max(0, min(g.totalHoles - 1, g.hole))
        // If not set yet, treat current hole as the start (so hole 10 shows only hole 10)
        let start = max(0, min(g.totalHoles - 1, g.startHole ?? current))

        let total = g.totalHoles
        func holesFrom(_ start: Int, to end: Int) -> [Int] {
            return (start <= end) ? Array(start...end)
                                  : Array(start..<total) + Array(0...end)
        }
        let holesToSum = holesFrom(start, to: current)

        // Seat × hole matrix padded to totalHoles
        let maxSeats = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let money: [[Double]] = g.playerMoney.isEmpty
            ? Array(repeating: Array(repeating: 0.0, count: total), count: maxSeats)
            : g.playerMoney.map { row in
                row.count >= total ? Array(row.prefix(total))
                                   : row + Array(repeating: 0.0, count: total - row.count)
            }

        let totals: [Double] = money.map { row in
            holesToSum.reduce(0.0) { $0 + (row[safe: $1] ?? 0.0) }
        }
        
        let order = displayOrder
        let seatsToPaint = min(totalMoneyLabels.count, totals.count)
        for i in 0..<seatsToPaint {
            let seat = order[safe: i] ?? i
            let isActive = g.playerActivated[safe: seat] ?? true
            setTotalMoneyLabel(totalMoneyLabels[i], seat < totals.count ? totals[seat] : 0)
            totalMoneyLabels[i].alpha = isActive ? 1.0 : 0.4
        }
        refreshLiveSummaryStrip()
    }

    private let plainMoneyFmt: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1   // ← one decimal
        f.maximumFractionDigits = 1   // ← one decimal
        return f
    }()

    // Plain integer formatter (no decimals, no comma separators for compact display)
    private let integer0: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.minimumFractionDigits = 0
        nf.maximumFractionDigits = 0
        nf.usesGroupingSeparator = false
        return nf
    }()

    private func moneyBgColor(for value: Double) -> UIColor {
        if value > 0 { return UIColor.systemYellow.withAlphaComponent(0.18) }
        if value < 0 { return UIColor.systemRed.withAlphaComponent(0.10) }
        return .clear
    }

    private func setTotalMoneyLabel(_ label: UILabel, _ value: Double) {
        let rounded = value.rounded(.toNearestOrAwayFromZero)
        let isNegative = rounded < 0
        let display = abs(rounded)
        label.text = integer0.string(from: NSNumber(value: display)) ?? String(format: "%.0f", display)
        label.textColor = isNegative ? .systemRed : .label
        label.backgroundColor = moneyBgColor(for: rounded)
        label.layer.cornerRadius = 4
        label.clipsToBounds = true
    }

    private func showScrambleRunningScore(g: GameData) {
        guard let label = totalMoneyLabels[safe: 0] ?? totalMoneyLabels.first else { return }
        var toPar = 0
        var anyScore = false
        for h in 0..<g.totalHoles {
            guard let gross = g.scores[safe: 0].flatMap({ $0[safe: h] }) ?? nil else { continue }
            let par = g.courseParToPass[safe: g.courseHoleIndex(for: h)] ?? 4
            toPar += gross - par
            anyScore = true
        }
        if anyScore {
            label.text = toPar == 0 ? "E" : (toPar > 0 ? "+\(toPar)" : "\(toPar)")
            label.textColor = toPar < 0
                ? UIColor(red: 0.08, green: 0.58, blue: 0.15, alpha: 1)
                : (toPar > 0 ? .systemRed : .label)
        } else {
            label.text = "E"
            label.textColor = .label
        }
        label.backgroundColor = .clear
        label.layer.cornerRadius = 4
        label.clipsToBounds = true
        for i in 1..<min(totalMoneyLabels.count, MAX_PLAYERS) {
            setTotalMoneyLabel(totalMoneyLabels[i], 0)
        }
    }

    @inline(__always)
    private func setMoneyLabel(_ label: UILabel, _ value: Double) {
        label.text = moneyStringNoMinus(value)            // no minus sign
        label.textColor = (value < 0) ? .systemRed : .label
    }

    // Paint all 7 Wolf buttons from the saved model state (multiple Wolves allowed)
    
    // One place to set the ON/OFF look — updates both configuration (for initial
    // load persistence through the config render cycle) and direct properties
    // + forced layout (for immediate tap feedback).
    private func applyWolfStyle(_ button: UIButton, isOn: Bool) {
        if #available(iOS 15.0, *) {
            var c = button.configuration ?? .filled()
            c.baseForegroundColor = isOn ? .systemBackground : .white
            c.baseBackgroundColor = isOn ? .label : UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
            c.cornerStyle = .large
            button.configuration = c
        }
        // Direct assignment ensures immediate visual response (tap feedback)
        // and serves as a fallback on pre-iOS 15.
        button.backgroundColor = isOn ? .label : UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        button.setTitleColor(isOn ? .systemBackground : .white, for: .normal)
        button.layer.cornerRadius = 10
        button.layer.masksToBounds = true
        button.setNeedsLayout()
        button.layoutIfNeeded()
        button.accessibilityValue = isOn ? "On" : "Off"
    }

    // Cosmetic only: rounds corners + sets readable default colors
    private func styleWolfButtons() {
        for b in wolfButtons {
            if #available(iOS 15.0, *) {
                var c = b.configuration ?? .filled()
                c.baseForegroundColor = .white       // title color
                c.baseBackgroundColor = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0) // default OFF color
                c.cornerStyle = .large
                b.configuration = c
            } else {
                b.setTitleColor(.white, for: .normal)
                b.backgroundColor = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)     // default OFF color
                b.layer.cornerRadius = 10
                b.layer.masksToBounds = true
            }
            b.accessibilityTraits.insert(.button)
        }
    }
    @objc private func dismissKeyboard() { view.endEditing(true) }

    @objc private func handleKeyboardWillHide(_ notification: Notification) {
        // Snap back to top after every keyboard dismissal. PinnedScrollView blocks the initial
        // auto-scroll for non-scrollable layouts; for 7-player scrollable mode, snapping back
        // ensures player 1 stays visible after each score entry.
        gameContentScrollView?.setContentOffset(.zero, animated: false)
    }

   
    
    private func makeDoneToolbar() -> UIToolbar {
        let bar = UIToolbar(); bar.sizeToFit()
        let flex = UIBarButtonItem(systemItem: .flexibleSpace)
        let done = UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(dismissKeyboard))
        bar.items = [flex, done]
        return bar
    }
    private func stepDollars(by delta: Double) {
        GameManager.shared.update { g in
            // ✅ Always safe / consistent
            g.normalize(holes: STANDARD_HOLES)
            if g.gameHoleDollarsArray.count != STANDARD_HOLES {
                g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES)
            }

            // ✅ Use the model hole (0...(STANDARD_HOLES-1))
            let h = max(0, min(g.totalHoles - 1, g.hole))
            self.currentHole = h   // keep your VC’s currentHole in sync (prevents “sometimes”)

            // ✅ Start from current value (fallback to 2.0)
            var amount = g.gameHoleDollarsArray[h]
            if amount <= 0 { amount = 2.0 }

            // ✅ Apply delta, clamp, snap to $1
            amount = max(1.0, amount + delta)
            amount = amount.rounded()

            g.gameHoleDollarsArray[h] = amount
            // Track the pure base when no multipliers are distorting the displayed value
            let noHoleMultipliers = !(g.rollApplied[safe: h] ?? false)
                                 && !(g.rerollApplied[safe: h] ?? false)
                                 && !(g.aloneApplied[safe: h] ?? false)
            let noPressOnHole = (g.pressLevel[safe: h] ?? 0) == 0
            if noHoleMultipliers && noPressOnHole {
                if g.holeBaseAmount.count != STANDARD_HOLES { g.holeBaseAmount = Array(repeating: 2.0, count: STANDARD_HOLES) }
                g.holeBaseAmount[h] = amount
            }
        }

        // ✅ Repaint everything that shows dollars
        DispatchQueue.main.async {
            self.refreshForCurrentHole()
            self.paintEverythingForCurrentHole()
        }
    }

    private func setupPlayerRowLongPress() {
        for label in playerNameLabels {
            label.isUserInteractionEnabled = true
            let lp = UILongPressGestureRecognizer(target: self, action: #selector(playerRowLongPressed(_:)))
            lp.minimumPressDuration = 0.6
            label.addGestureRecognizer(lp)
        }
    }

    // MARK: - One-time mute tip banner

    private func showMuteTipBannerIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.muteTipShownKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.muteTipShownKey)

        let banner = UIView()
        banner.backgroundColor = UIColor.systemGray5
        banner.layer.cornerRadius = 10
        banner.layer.shadowColor = UIColor.black.cgColor
        banner.layer.shadowOpacity = 0.12
        banner.layer.shadowRadius = 6
        banner.layer.shadowOffset = CGSize(width: 0, height: 2)
        banner.alpha = 0
        banner.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = "Tip: Long press a player name to mute them mid-round"
        label.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = UIColor.secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        banner.addSubview(label)
        view.addSubview(banner)
        view.bringSubviewToFront(banner)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: banner.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -14),

            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
            banner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            UIView.animate(withDuration: 0.3) { banner.alpha = 1 }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            UIView.animate(withDuration: 0.4, animations: { banner.alpha = 0 }) { _ in
                banner.removeFromSuperview()
            }
        }
    }

    @objc private func playerRowLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let pressedLabel = gesture.view as? UILabel,
              let g = GameManager.shared.currentGame else { return }
        // Determine slot by vertical position — reliable regardless of storyboard tag values
        let sortedByY = playerNameLabels.sorted { $0.frame.origin.y < $1.frame.origin.y }
        guard let slot = sortedByY.firstIndex(where: { $0 === pressedLabel }) else { return }
        let seat = displayOrder[safe: slot] ?? slot
        let name = (seat < g.playerNames.count)
            ? g.playerNames[seat].trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        guard !name.isEmpty else { return }
        let isActive = g.playerActivated[safe: seat] ?? false
        let action = isActive ? "Mute" : "Unmute"
        let message = isActive
            ? "Mute \(name) for the rest of the round. Their scores from holes already played are kept."
            : "Unmute \(name) — they'll rejoin scoring from the current hole."
        let sheet = UIAlertController(title: "\(action) \(name)?", message: message, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: action, style: isActive ? .destructive : .default) { [weak self] _ in
            GameManager.shared.update { g in g.playerActivated[seat].toggle() }
            self?.paintEverythingForCurrentHole()
            self?.refreshTotalMoneyLabels()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentActionSheet(sheet, from: gesture.view ?? view)
    }

    private func refreshPlayerNameLabels() {
        guard let g = GameManager.shared.currentGame else { return }
        let order = displayOrder
        let hole  = max(0, min(g.totalHoles - 1, g.hole))

        let capacity = min(g.playerNames.count, g.hcPlayers.count, g.playerActivated.count)
        let activeSeats = (0..<capacity).filter {
            g.playerActivated[$0] &&
            !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let isTournament = g.resolvedGameType == .tournament || g.tournamentCode != nil
        let roundBaseHC  = activeSeats.compactMap { $0 < g.hcPlayers.count ? g.hcPlayers[$0] : nil }.min() ?? 0

        // For 1 vs 1 dual-match, each player's dot baseline is the lower HC in their specific pairing.
        func dotBaseHC(for seat: Int) -> Int {
            guard g.isDualMatch else { return roundBaseHC }
            let pairings: [([Int], [Int])] = [
                (g.matchPlayTeamA  ?? [], g.matchPlayTeamB  ?? []),
                (g.matchPlayTeamA2 ?? [], g.matchPlayTeamB2 ?? [])
            ]
            for (a, b) in pairings where (a + b).contains(seat) {
                return (a + b).compactMap { g.hcPlayers[safe: $0] }.min() ?? roundBaseHC
            }
            return roundBaseHC
        }

        let sortedNameLabels = playerNameLabels.sorted(by: { $0.tag < $1.tag })

        let nameGreen = UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)

        let teamSlot = stablefordTeamSlotIndex(for: g)
        for (i, label) in sortedNameLabels.enumerated() {
            if let ts = teamSlot, i == ts {
                label.attributedText = nil
                label.text = "Team"
                label.font = UIFont.boldSystemFont(ofSize: label.font.pointSize)
                label.textColor = .systemBlue
                continue
            }

            let seat = order[safe: i] ?? i
            let name = (seat < g.playerNames.count) ? g.playerNames[seat] : ""

            let isActive = activeSeats.isEmpty
                ? !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                : (seat < g.playerActivated.count && g.playerActivated[seat] &&
                   !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            label.alpha = isActive ? 1.0 : 0.4

            var redPops   = 0
            var greenPops = 0
            var onAltTee  = false
            if isActive {
                let courseH  = g.courseHoleIndex(for: hole)
                let si = g.hcForHole(courseH, player: seat)
                let playerHC = seat < g.hcPlayers.count ? g.hcPlayers[seat] : 0
                var delta    = max(0, playerHC - dotBaseHC(for: seat))
                if g.isNineHoleMatch { delta = Int((Double(delta) / 2.0).rounded()) }
                redPops      = NassauEngine.pops(for: delta, strokeIndex: si, holeCount: g.isNineHoleMatch ? 9 : STANDARD_HOLES)
                if isTournament || g.tournamentStablefordEnabled == true {
                    greenPops = GameManager.shared.absoluteStrokesGiven(playerHC: playerHC, strokeIndex: si)
                }
                onAltTee = g.isUsingAltTee(player: seat)
            }

            label.lineBreakMode = .byTruncatingTail
            label.numberOfLines = 1

            let nominalPt = label.font.pointSize
            let colWidth = label.bounds.width > 4 ? label.bounds.width : 100.0

            // Shrink font until name fits or hits 60% of nominal size
            func fittingPt(_ s: String, weight: UIFont.Weight = .regular) -> CGFloat {
                var pt = nominalPt
                let minPt = (nominalPt * 0.6).rounded(.down)
                while pt > minPt {
                    let f = UIFont.systemFont(ofSize: pt, weight: weight)
                    let w = (s as NSString).size(withAttributes: [.font: f]).width
                    if w <= colWidth { break }
                    pt -= 0.5
                }
                return pt
            }

            // Pts tab: show absolute strokes (blue) that feed the Stableford net score calculation.
            // Money tab: show delta strokes (red) for the Wolf/Scotch pops system.
            // Net Skins / Team Tee tournaments also use absolute strokes for their handicapping.
            // In tournaments, show both local-match (red) and full-HC (green) dots side by side.
            let hasStablefordComponent = g.resolvedGameType == .tournament || g.tournamentStablefordEnabled == true
            let isAbsoluteStrokeContext = (hasStablefordComponent && showingStablefordPoints)
                || (g.tournamentCode != nil && (g.tournamentGameType == "skins" || g.teamTeeSettings?.isEnabled == true))
            let inTournament = g.tournamentCode != nil

            var dotRuns: [(text: String, color: UIColor)] = []
            if inTournament {
                let redStr   = redPops   > 0 ? " " + String(repeating: "•", count: redPops)   : ""
                let greenStr = greenPops > 0 ? " " + String(repeating: "•", count: greenPops) : ""
                if !redStr.isEmpty   { dotRuns.append((redStr,   onAltTee ? .systemOrange : .systemRed)) }
                if !greenStr.isEmpty { dotRuns.append((greenStr, .systemGreen)) }
            } else {
                let popsToShow = isAbsoluteStrokeContext ? greenPops : redPops
                let dotColor: UIColor = isAbsoluteStrokeContext ? .systemBlue : (onAltTee ? .systemOrange : .systemRed)
                let singleStr = popsToShow > 0 ? " " + String(repeating: "•", count: popsToShow) : ""
                if !singleStr.isEmpty { dotRuns.append((singleStr, dotColor)) }
            }
            let allDotsStr = dotRuns.map { $0.text }.joined()

            if !allDotsStr.isEmpty {
                // Reserve space for dots at a fixed size, then shrink/truncate name into what's left.
                // This guarantees dots are always fully visible regardless of name length.
                let dotPt   = nominalPt * 1.4
                let dotFont = UIFont.systemFont(ofSize: dotPt)
                let dotW    = (allDotsStr as NSString).size(withAttributes: [.font: dotFont]).width
                let nameW   = max(20, colWidth - dotW)

                var pt = nominalPt
                let minPt = (nominalPt * 0.6).rounded(.down)
                var truncName = name
                // Shrink font to fit name in reserved width
                while pt > minPt {
                    let w = (truncName as NSString)
                        .size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: pt)]).width
                    if w <= nameW { break }
                    pt -= 0.5
                }
                // If still too wide at minimum font, truncate characters
                let boldMin = UIFont.boldSystemFont(ofSize: pt)
                if (truncName as NSString).size(withAttributes: [.font: boldMin]).width > nameW {
                    while truncName.count > 1 {
                        let candidate = String(truncName.dropLast()) + "…"
                        if (candidate as NSString).size(withAttributes: [.font: boldMin]).width <= nameW {
                            truncName = candidate
                            break
                        }
                        truncName = String(truncName.dropLast())
                    }
                }

                label.numberOfLines = 1
                let combined = NSMutableAttributedString(string: truncName, attributes: [
                    .font: boldMin,
                    .foregroundColor: nameGreen
                ])
                for run in dotRuns {
                    combined.append(NSAttributedString(string: run.text, attributes: [
                        .font: dotFont,
                        .foregroundColor: run.color
                    ]))
                }
                label.attributedText = combined
            } else {
                label.numberOfLines = 1
                let pt = fittingPt(name)
                label.attributedText = nil
                label.text = name
                label.font = UIFont.systemFont(ofSize: pt, weight: .regular)
                label.textColor = .label
            }
        }
    }

  
    private func syncAloneButtonForHole(_ hole: Int) {
        guard let g = GameManager.shared.currentGame else { return }
        let on = (hole < g.aloneApplied.count) ? g.aloneApplied[hole] : false
        alonePushed.isSelected = on
        alonePushed.setBackgroundImage(.pixel(of: on ? UIColor(white: 0.22, alpha: 1) : .systemOrange), for: .normal)
        alonePushed.setTitleColor(.white, for: .normal)
        alonePushed.setTitle(on ? "Alone On" : "Alone", for: .normal)
    }
    // Paint all 5 buttons from the saved model (multiple Wolves allowed)
    private func refreshWolfButtons() {
        guard let g = GameManager.shared.currentGame else { return }
        let hole = max(0, min(g.totalHoles - 1, g.hole))
        let order = displayOrder
        let isTournament = g.resolvedGameType == .tournament || g.tournamentCode != nil

        let teamSlot = stablefordTeamSlotIndex(for: g)
        for (slot, b) in wolfButtons.enumerated() {
            if let ts = teamSlot, slot == ts {
                b.isHidden = true
                continue
            }
            b.isHidden = false
            let seat = order[safe: slot] ?? slot
            b.tag = seat
            let isSeatActive = g.playerActivated[safe: seat] ?? true
            b.alpha = isSeatActive ? 1.0 : 0.4
            guard (0..<WOLF_MAX_PLAYERS).contains(seat) else { continue }
            let isOn = g.wolfButtonStatus[safe: seat]?[safe: hole] ?? false
            applyWolfStyle(b, isOn: isOn)
        }
    }

    // Simple, reliable painting
    private func applyWolfStyleDirect(_ button: UIButton, isOn: Bool) {
        button.backgroundColor = isOn ? .label : UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        button.setTitleColor(isOn ? .systemBackground : .white, for: .normal)
        button.layer.cornerRadius = 10
        button.layer.masksToBounds = true
        button.setNeedsLayout()
        button.layoutIfNeeded()
    }
   
   
    private func baseStake(for hole: Int, in g: GameData) -> Double {
        let raw = g.gameHoleDollarsArray[safe: hole] ?? 2.0
        return raw == 0 ? 2.0 : raw
    }
    private func installUmbieHelp() {
        addHelp(to: umbrellaButton, title: "Umbie (Sweep)", message: """
    Six-Point only.
    If a team wins all 6 points, the hole automatically doubles.
    Tap Umbie to mute/enable the sweep doubling.
    """)
    }

    private func hammerCount(for hole: Int, in g: GameData) -> Int {
        max(0, g.hammerCountPerHole?[safe: hole] ?? 0)
    }

    private func effectiveStake(for hole: Int, in g: GameData) -> Double {
        roundToHalf(baseStake(for: hole, in: g) * g.hammerMultiplier(for: hole))
    }

    private func paintHammerUIForCurrentHole() {
        guard let g = GameManager.shared.currentGame else { return }
        let h = max(0, min(g.totalHoles - 1, g.hole))
        let count = hammerCount(for: h, in: g)
        paintHammerStepperView(count: count)
        let shown = effectiveStake(for: h, in: g)
        gameDollarsField.text = String(format: "%.2f", shown)
        syncDollarStepper()
    }

    private func paintHammerStepperView(count: Int) {
        guard let container = hammerStepperContainer,
              let levelLabel = hammerLevelLabel,
              let minusBtn   = hammerMinusButton else { return }
        let style = GameManager.shared.currentGame?.hammerStyle ?? .doubling
        let mult  = style == .doubling ? (1 << count) : (count + 1)
        levelLabel.text    = count == 0 ? "–" : "\(mult)×"
        minusBtn.isEnabled = count > 0

        let fg: UIColor    = .white
        let minusFG        = count == 0 ? UIColor.white.withAlphaComponent(0.4) : UIColor.white

        container.backgroundColor    = count == 0 ? .systemOrange : .black
        hammerTitleLabel?.textColor  = fg
        levelLabel.textColor         = fg
        minusBtn.tintColor           = minusFG
        hammerPlusButton?.tintColor  = fg
    }
    private func refreshForCurrentHole() {
        applyGameTypeUI()
        guard let g = GameManager.shared.currentGame else { return }
        let h = max(0, min(g.totalHoles - 1, g.hole))

        // Money fields
        let order = displayOrder
        for (slot, tf) in playerMoneyFields.enumerated() {
            let seat = order[safe: slot] ?? slot
            let amt = g.moneyFor(hole: h, player: seat)
            tf.text = amt == 0 ? "" : String(format: "%.2f", amt)
            tf.backgroundColor = amt == 0 ? .clear : moneyBgColor(for: amt)
            let isActive = g.playerActivated[safe: seat] ?? true
            tf.isEnabled = isActive
            tf.alpha = isActive ? 1.0 : 0.4
            tf.tag = seat
        }

        paintReRoll(g, hole: h)
        paintBetButtons(g, hole: h)

        // Header (hidden storyboard labels kept in sync; new combined label updated below)
        holePlaying.text = "\(h + 1)"
        parOfHole.text   = "\(g.courseParToPass[safe: h] ?? 4)"
        refreshHoleInfoHeader()

        // ❌ DO NOT set gameDollarsField from base dollars here

        // Wolf
        let wolfSeat = g.wolfIndexPerHole[safe: h] ?? nil
        for (slot, b) in wolfButtons.enumerated() {
            let seat = order[safe: slot] ?? slot
            b.tag = seat
            let isWolf = (wolfSeat == seat)
            b.isSelected = isWolf
            b.backgroundColor = isWolf ? .label : UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
            b.setTitleColor(isWolf ? .systemBackground : .white, for: .normal)
        }

        // Prox
        let proxSeat = g.proxWinnerPerHole[safe: h] ?? nil
        for (slot, b) in proxButtons.enumerated() {
            let seat = order[safe: slot] ?? slot
            b.tag = seat
            let on = (proxSeat == seat)
            b.isSelected = on
            b.backgroundColor = on ? UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0) : .systemGray
        }

        // Scores
        for (slot, tf) in scoreFields.enumerated() {
            let seat = order[safe: slot] ?? slot
            let v = g.scores[safe: seat]?[safe: h] ?? nil
            tf.text = v.map(String.init) ?? ""
            let isActive = g.playerActivated[safe: seat] ?? true
            tf.isEnabled = isActive
            tf.alpha = isActive ? 1.0 : 0.4
            tf.tag = seat
        }

        paintHolePops(blankZeros: false)

        // ✅ ONE call paints hammer button + reject + dollars label (effective)
        paintHammerUIForCurrentHole()
    }

    private func paintHolePops(blankZeros: Bool = false) {
        refreshPlayerNameLabels()
    }
    // Single source-of-truth pop formula (standard):
    // +floor(S/18) on every hole, plus +1 on SI 1…(S % STANDARD_HOLES).
   
    private func pops(for delta: Int, strokeIndex: Int) -> Int {
        let si = max(1, min(STANDARD_HOLES, strokeIndex == 0 ? STANDARD_HOLES : strokeIndex))  // clamp SI to 1…18; 0 → 18
        let d  = max(0, delta)
        let full = d / STANDARD_HOLES
        let rem  = d % STANDARD_HOLES
        return full + ((rem > 0 && si <= rem) ? 1 : 0)
    }
   
    private func siAt(_ hole: Int, in course: Course) -> Int {
        let raw = course.holeHandicaps.indices.contains(hole) ? course.holeHandicaps[hole] : STANDARD_HOLES
        // clamp 0→18, then into 1…18
        return max(1, min(STANDARD_HOLES, raw == 0 ? STANDARD_HOLES : raw))
    }
    private func parAt(_ hole: Int, in course: Course) -> Int {
        return course.pars.indices.contains(hole) ? course.pars[hole] : 4
    }

    private func makeReadOnly(_ fields: [UITextField]?) {
        fields?.forEach {
            $0.isEnabled = false
            $0.isUserInteractionEnabled = false
            $0.borderStyle = .none
            $0.textColor = .label
            $0.backgroundColor = .clear
        }
    }
    @IBAction func skinsTapped(_ sender: UIButton) {
        let sb = UIStoryboard(name: "Main", bundle: nil)

        guard let vc = sb.instantiateViewController(withIdentifier: "SkinsViewController") as? SkinsViewController else {
            print("❌ Could not load SkinsViewController")
            return
        }

        vc.gameData = GameManager.shared.currentGame
        navigationController?.pushViewController(vc, animated: true)
    }
    @IBAction private func gameModeChanged(_ sender: UISegmentedControl) {
        let newType: GameType
        switch sender.selectedSegmentIndex {
        case 0: newType = .sixPointScotch
        case 1: newType = .wolf
        default: newType = .wolfLowBall
        }

        GameManager.shared.update { g in
            g.gameType = newType
            g.normalize()
            if newType != .sixPointScotch { g.isUmbrella = false }  // 6-Point only
        }

        applyGameTypeUI()
        paintEverythingForCurrentHole()
    }


    private func applyScrambleSlotVisibility(isScramble: Bool) {
        let sortedScore  = scoreFields.sorted      { $0.tag < $1.tag }
        let sortedNames  = playerNameLabels.sorted { $0.tag < $1.tag }
        let sortedMoney  = playerMoneyFields.sorted { $0.tag < $1.tag }
        let sortedTotals = totalMoneyLabels.sorted { $0.tag < $1.tag }
        for i in 1..<sortedScore.count  { sortedScore[i].isHidden  = isScramble }
        for i in 1..<sortedNames.count  { sortedNames[i].isHidden  = isScramble }
        for i in 1..<sortedMoney.count  { sortedMoney[i].isHidden  = isScramble }
        for i in 1..<sortedTotals.count { sortedTotals[i].isHidden = isScramble }
        for i in 1..<wolfButtons.count  { wolfButtons[i].isHidden  = isScramble }
        for i in 1..<proxButtons.count  { proxButtons[i].isHidden  = isScramble }
        playerRowCardViews.dropFirst().forEach { $0.isHidden = isScramble }
    }

    private func applyInactiveSlotVisibility() {
        guard let g = GameManager.shared.currentGame else { return }
        let supportsExtra = g.resolvedGameType.supportsSevenPlayers
        let teamSlot = stablefordTeamSlotIndex(for: g)
        let order = displayOrder
        let slotCount = scoreFields.count  // 5 normally, 7 after extra rows built
        for slot in 0..<slotCount {
            let seat = order[safe: slot] ?? slot
            let isExtraSeat = seat >= MAX_PLAYERS
            let isTeamSlot = (teamSlot == slot)
            let isActive = g.playerActivated[safe: seat] ?? false
            let hide: Bool
            if isTeamSlot {
                hide = false
            } else if isExtraSeat {
                hide = !supportsExtra || !isActive
            } else {
                hide = !isActive
            }
            if slot < scoreFields.count       { scoreFields[slot].isHidden       = hide }
            if slot < playerNameLabels.count  { playerNameLabels[slot].isHidden  = hide }
            if slot < playerMoneyFields.count { playerMoneyFields[slot].isHidden = hide }
            if slot < totalMoneyLabels.count  { totalMoneyLabels[slot].isHidden  = hide }
            if slot < wolfButtons.count       { wolfButtons[slot].isHidden       = hide }
            if slot < proxButtons.count       { proxButtons[slot].isHidden       = hide }
            if slot < playerRowCardViews.count { playerRowCardViews[slot].isHidden = hide }
        }
    }

    private func applyGameTypeUI() {
        guard let g = GameManager.shared.currentGame else { return }
        let t = g.resolvedGameType

        // Scramble tournaments: single-team score entry, no bet controls
        if g.tournamentGameType == "scramble" {
            wolfControlsStack.isHidden   = true
            scotchControlsStack.isHidden = true
            bottomRow1?.isHidden = true
            bottomRow2?.isHidden = true
            nassauButton?.isHidden = true
            liveNassauButton?.isHidden = true
            liveSummaryStrip?.isHidden = true
            standingsHeaderButton?.isHidden = true
            applyScrambleSlotVisibility(isScramble: true)
            updateStablefordToggleVisibility()
            return
        }
        applyScrambleSlotVisibility(isScramble: false)

        // Pure stableford: no per-hole betting controls
        // Hybrid (tournamentStablefordEnabled) keeps scotch/bet controls for the $ tab.
        // Check both resolvedGameType and tournamentGameType to handle sessions joined
        // before setupJoinedGame began setting gameType.
        let isPureStableford = (t == .tournament || g.tournamentGameType == "stableford")
            && g.tournamentStablefordEnabled != true
        liveSummaryStrip?.isHidden = true // temporarily hidden (was: isPureStableford)
        standingsHeaderButton?.setTitle("Stableford", for: .normal)

        wolfControlsStack.isHidden   = !t.isWolf
        let showScotchControls = t.isScotch || (t == .tournament && !showingStablefordPoints && !isPureStableford)
        scotchControlsStack.isHidden = !showScotchControls

        // Hide per-hole bet controls for Match Play (fixed teams) and pure Stableford
        let isMatchPlay = t.isMatchPlay
        bottomRow1?.isHidden = isMatchPlay || isPureStableford
        bottomRow2?.isHidden = isMatchPlay || isPureStableford

        // In Match Play / pure Stableford, hide Nassau betting
        nassauButton?.isHidden = isMatchPlay || isPureStableford
        if isMatchPlay || isPureStableford {
            liveNassauButton?.isHidden = true
        }

        // Umbrella is 6-point only
        if !t.isScotch, g.isUmbrella {
            GameManager.shared.update { $0.isUmbrella = false }
        }

        // keep segment in sync
        switch t {
        case .sixPointScotch: gameModeSegment.selectedSegmentIndex = 0
        case .wolf:           gameModeSegment.selectedSegmentIndex = 1
        case .wolfLowBall:    gameModeSegment.selectedSegmentIndex = 2
        case .matchPlay, .fourball, .bestBall:
                              gameModeSegment.selectedSegmentIndex = -1  // no match in 3-item segment
        case .hammer:         gameModeSegment.selectedSegmentIndex = 0
        case .tournament:     break
        }

        // Standings header button: show for pure Stableford rounds and hybrid Wolf+Stableford rounds.
        // Also check tournamentGameType directly to cover sessions joined before gameType was persisted.
        let isStablefordTournament = g.tournamentGameType == "stableford"
            || (t == .tournament && g.tournamentGameType == nil)
            || g.tournamentStablefordEnabled == true
        standingsHeaderButton?.isHidden = !isStablefordTournament

        updateStablefordToggleVisibility()
        applyInactiveSlotVisibility()
        view.setNeedsLayout()
    }

    private func updateStablefordToggleVisibility() {
        guard let g = GameManager.shared.currentGame else { return }
        let showToggle = g.resolvedGameType == .tournament
            || g.tournamentStablefordEnabled == true
            || g.tournamentGameType == "stableford"
        let isPureStableford = g.tournamentGameType == "stableford"
            || (g.resolvedGameType == .tournament && g.tournamentGameType == nil)

        // Pure Stableford: always Pts mode, no toggle needed.
        // Set showingStablefordPoints before the toggle nil-guard so the first paint
        // in viewWillAppear (before viewDidLayoutSubviews installs the header) is correct.
        if isPureStableford {
            showingStablefordPoints = true
            stablefordToggle?.isHidden = true
            return
        }

        // Hybrid Wolf+Stableford or non-Stableford: toggle controls the display.
        guard let toggle = stablefordToggle else { return }

        if showToggle {
            toggle.isHidden = false
            // Default to $ Money (showingStablefordPoints stays false)
        } else {
            // Not a Stableford context: reset points mode unconditionally so a GameVC
            // that transitions from a tournament to a Wolf game can never stay stuck on Pts.
            showingStablefordPoints = false
            toggle.isHidden = true
            toggle.selectedSegmentIndex = 0
        }
    }

    @objc private func stablefordDisplayToggled(_ sender: UISegmentedControl) {
        showingStablefordPoints = (sender.selectedSegmentIndex == 1)
        applyGameTypeUI()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
    }

    @objc private func scorecardTapped() {
        guard let g = GameManager.shared.currentGame else { return }
        let vc = TournamentScorecardViewController(game: g)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    @objc private func standingsTapped() {
        guard let g = GameManager.shared.currentGame else { return }
        // Hybrid Wolf+Stableford always shows the local summary (scorecard, share, etc.).
        // Pure tournament Stableford uses the tournament leaderboard when online.
        if g.tournamentStablefordEnabled == true || g.resolvedGameType != .tournament {
            let vc = TournamentSummaryViewController(game: g)
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .fullScreen
            present(nav, animated: true)
        } else {
            if let code = g.tournamentCode, !code.isEmpty {
                let sfEnabled = g.tournamentStablefordEnabled ?? false
                let vc = TournamentLeaderboardViewController(code: code, gameType: g.tournamentGameType, stablefordEnabled: sfEnabled)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let vc = TournamentSummaryViewController(game: g)
                let nav = UINavigationController(rootViewController: vc)
                nav.modalPresentationStyle = .fullScreen
                present(nav, animated: true)
            }
        }
    }
    
    private func roundToHalf(_ x: Double) -> Double {
        (x * 2.0).rounded() / 2.0
    }

    private func baseStakeForHole(_ h: Int, g: GameData) -> Double {
        // IMPORTANT: treat 0 as "unset" -> 2.0 (do NOT clamp 0 to 1 for display)
        let raw = g.gameHoleDollarsArray[safe: h] ?? 2.0
        return (raw == 0) ? 2.0 : raw
    }

    private func hammerCountForHole(_ h: Int, g: GameData) -> Int {
        max(0, g.hammerCountPerHole?[safe: h] ?? 0)
    }

    private func effectiveStakeForHole(_ h: Int, g: GameData) -> Double {
        roundToHalf(baseStakeForHole(h, g: g) * g.hammerMultiplier(for: h))
    }

    private func refreshDollarsLabel() {
        guard let g = GameManager.shared.currentGame else { return }
        let h = max(0, min(g.totalHoles - 1, g.hole))
        let shown = effectiveStakeForHole(h, g: g)
        gameDollarsField.text = String(format: "%.2f", shown)
        syncDollarStepper()
    }


    @IBAction private func holeStatsTapped(_ sender: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }

        // 1) Make sure we have a home / tracking course set
        guard
            let homeUUID = UUID(uuidString: ProfileStore.homeCourseID),
            let homeCourse = CourseLibrary.shared.get(id: homeUUID)
        else {
            let alert = UIAlertController(
                title: "Non-Tracked Course",
                message: "Hole stats are only tracked for your home course.\nSet a home course in Course Setup first.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        // 2) Compare current game layout to the home course layout
        let currentPars = Array(g.course.pars.prefix(STANDARD_HOLES))
        let currentHCs  = Array(g.course.holeHandicaps.prefix(STANDARD_HOLES))

        let homePars = Array(homeCourse.pars.prefix(STANDARD_HOLES))
        let homeHCs  = Array(homeCourse.hcs.prefix(STANDARD_HOLES))

        let isHomeCourse = (currentPars == homePars && currentHCs == homeHCs)

        // 3) If NOT the home course → show message instead of stats
        guard isHomeCourse else {
            let alert = UIAlertController(
                title: "Non-Tracked Course",
                message: "Hole stats are only tracked for your home course.\nThis round is on a different layout.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        // 4) If we get here, we ARE on the home course → show Hole Stats
        let holeIndex = g.hole

        let sb = storyboard ?? UIStoryboard(name: "Main", bundle: nil)
        guard let vc = sb.instantiateViewController(withIdentifier: "HoleStatsVC")
                as? HoleStatsViewController else { return }

        vc.holeIndex = holeIndex
        navigationController?.pushViewController(vc, animated: true)

    }


    @IBAction func pressedPush2(_ sender: UIButton) {
        // Replaced by the press stepper — this IBOutlet is hidden; action is a no-op
    }

    
    @IBAction private func rerollPushedTapped(_ sender: UIButton) {
        GameManager.shared.update { g in
            if g.rerollApplied.count != STANDARD_HOLES { g.rerollApplied = Array(repeating: false, count: STANDARD_HOLES) }
            if g.gameHoleDollarsArray.count != STANDARD_HOLES { g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }

            let h = max(0, min(g.hole, g.totalHoles - 1))

            // Re-roll is only valid if Roll is ON
            guard g.rollApplied[safe: h] ?? false else {
                g.rerollApplied[h] = false
                return
            }

            if g.rerollApplied[h] {
                // TURN OFF: clear flag and recompute from pure base + remaining active flags
                g.rerollApplied[h] = false
                g.recomputeHoleAmount(hole: h)
            } else {
                // TURN ON: double the current displayed value
                let current = g.gameHoleDollarsArray[h]
                g.gameHoleDollarsArray[h] = roundToHalf(max(1.0, current * 2.0))
                g.rerollApplied[h] = true
            }
        }

        refreshForCurrentHole()
        paintEverythingForCurrentHole()
    }

    @IBAction private func rollPushedTapped(_ sender: UIButton) {
        sender.isSelected.toggle()

        GameManager.shared.update { g in
            // Safety for old saves
            if g.rollApplied.count != STANDARD_HOLES { g.rollApplied = Array(repeating: false, count: STANDARD_HOLES) }
            if g.rollBaseAmount.count != STANDARD_HOLES { g.rollBaseAmount = Array(repeating: 0.0, count: STANDARD_HOLES) }
            if g.rerollApplied.count != STANDARD_HOLES { g.rerollApplied = Array(repeating: false, count: STANDARD_HOLES) }
            if g.rerollBaseAmount.count != STANDARD_HOLES { g.rerollBaseAmount = Array(repeating: 0.0, count: STANDARD_HOLES) }
            if g.gameHoleDollarsArray.count != STANDARD_HOLES { g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }

            let hole = max(0, min(g.hole, g.totalHoles - 1))

            if sender.isSelected {
                // TURN ON: double the current displayed value
                if !g.rollApplied[hole] {
                    let current = g.gameHoleDollarsArray[hole]
                    g.gameHoleDollarsArray[hole] = roundToHalf(max(1.0, current * 2.0))
                    g.rollApplied[hole] = true
                }
            } else {
                // TURN OFF: clear roll (and reroll which requires roll), then recompute from pure base
                if g.rollApplied[hole] {
                    g.rollApplied[hole] = false
                    g.rerollApplied[hole] = false
                    g.recomputeHoleAmount(hole: hole)
                }
            }
        }
        // Button look
        if sender.isSelected {
            sender.backgroundColor = .label
            sender.setTitleColor(.systemBackground, for: .normal)
            sender.setTitle("Roll On", for: .normal)
        } else {
            sender.backgroundColor = .systemOrange
            sender.setTitleColor(.white, for: .normal)
            sender.setTitle("Roll", for: .normal)
        }

        refreshForCurrentHole()
        paintEverythingForCurrentHole()
    }
    // MARK: - Persist-as-you-type
    @objc private func scoreEdited(_ tf: UITextField) {
        guard let g = GameManager.shared.currentGame else { return }
        let hole = g.hole
        let seat = tf.tag
        let val  = Int(tf.text ?? "")  // Int? (nil if blank)

        GameManager.shared.update { m in
            let totalH = m.totalHoles
            if m.scores.count < WOLF_MAX_PLAYERS || m.scores.first?.count != totalH {
                m.scores = Array(repeating: Array(repeating: nil, count: totalH), count: WOLF_MAX_PLAYERS)
            }
            if (0..<WOLF_MAX_PLAYERS).contains(seat), (0..<totalH).contains(hole) {
                m.scores[seat][hole] = val
            }
        }
        if !(tf.text ?? "").isEmpty { tf.layer.borderWidth = 0 }
        //DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
        //    self?.maybePromptForHoleStats()
       // }
    }

    private func showEnterScoresMessage() {
        let lbl = UILabel()
        lbl.text = "Enter all scores first"
        lbl.font = .systemFont(ofSize: 14, weight: .medium)
        lbl.textColor = .white
        lbl.backgroundColor = UIColor.systemRed.withAlphaComponent(0.9)
        lbl.textAlignment = .center
        lbl.layer.cornerRadius = 8
        lbl.layer.masksToBounds = true
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.alpha = 0
        view.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.centerXAnchor.constraint(equalTo: UpdateScores.centerXAnchor),
            lbl.bottomAnchor.constraint(equalTo: UpdateScores.topAnchor, constant: -6),
            lbl.widthAnchor.constraint(equalToConstant: 220),
            lbl.heightAnchor.constraint(equalToConstant: 34)
        ])
        UIView.animate(withDuration: 0.2, animations: { lbl.alpha = 1.0 }) { _ in
            UIView.animate(withDuration: 0.4, delay: 1.1, options: [], animations: { lbl.alpha = 0 }) { _ in
                lbl.removeFromSuperview()
            }
        }
    }

    // MARK: - Quick Help (Long-press)

    private struct HelpItem {
        let title: String
        let message: String
    }

    private func installLongPressHelp() {
        // Hammer / Reject
        // Hammer help is attached in layoutBottomControls when the stepper is first created

        // Roll / Re-Roll / Press / Alone
        addHelp(to: rollPushed, title: "Roll", message: """
    Doubles the hole stake for this hole.
    Often used when teams want to raise the action on a single hole.
    """)

        addHelp(to: rerollPushed, title: "Re-Roll", message: """
    Doubles the stake again on this hole.
    Only available if Roll is already ON.
    """)

        // Press tooltip is added to the stepper container in layoutBottomControls

        addHelp(to: alonePushed, title: "Alone (Lone Wolf)", message: """
    Player goes solo (no partner). Doubles the stake for this hole.

    Team total method (set in Game Settings → Lone Wolf Team Score):
    · Ghost (Classic): your score + an imaginary partner halfway between your score and bogey. Par 4, score 4 → 4 + (4+5)÷2 = 8.5.
    · Double Score: your score counts twice. Par 4, score 4 → 8.

    Quick guide: better than bogey, Double Score helps you. Worse than bogey, Ghost helps you. At bogey, they're equal.
    """)

    }

    private func button(forAction action: Selector) -> UIButton? {
        let name = NSStringFromSelector(action)
        func search(_ v: UIView) -> UIButton? {
            for sub in v.subviews {
                if let btn = sub as? UIButton,
                   btn.actions(forTarget: self, forControlEvent: .touchUpInside)?.contains(name) == true {
                    return btn
                }
                if let found = search(sub) { return found }
            }
            return nil
        }
        return search(view)
    }

    private func addHelp(to view: UIView?, title: String, message: String) {
        guard let view else { return }
        view.isUserInteractionEnabled = true

        // Store text on the view itself (simple and reliable)
        view.accessibilityLabel = title
        view.accessibilityValue = message

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleHelpLongPress(_:)))
        lp.minimumPressDuration = 0.45
        view.addGestureRecognizer(lp)
    }

    private func hammerTooltipMessage() -> String {
        let style = GameManager.shared.currentGame?.hammerStyle ?? .additive
        let dTag  = style == .doubling ? " (current)" : ""
        let aTag  = style == .additive ? " (current)" : ""
        return """
        Hammer raises the hole bet. Tap + to hammer, − to undo the last hammer on this hole only.

        Doubling mode\(dTag): each hammer doubles the bet — 1× → 2× → 4× → 8×
        Additive mode\(aTag): each hammer adds the base stake — 1× → 2× → 3× → 4×

        Change mode in Game Settings → Hammer Style.
        """
    }

    private func pressTooltipMessage() -> String {
        let style = GameManager.shared.currentGame?.pressStyle ?? .additive
        let dTag  = style == .doubling ? " (current)" : ""
        let aTag  = style == .additive ? " (current)" : ""
        return """
        Press raises the bet for all remaining holes in the half. Tap + to add a press, − to undo the last press on this hole only.

        Doubling mode\(dTag): each press doubles the bet — 1× → 2× → 4× → 8×
        Additive mode\(aTag): each press adds the base stake — 1× → 2× → 3× → 4×

        Press applies to remaining holes — once committed it carries forward.
        Change mode in Game Settings → Press Style.
        """
    }

    @objc private func handleHelpLongPress(_ gr: UILongPressGestureRecognizer) {
        guard gr.state == .began, let source = gr.view else { return }

        let title = source.accessibilityLabel ?? "Help"
        let message: String
        if source === hammerStepperContainer {
            message = hammerTooltipMessage()
        } else if source === pressStepperContainer {
            message = pressTooltipMessage()
        } else {
            message = source.accessibilityValue ?? ""
        }

        let ac = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        ac.addAction(UIAlertAction(title: "Got it", style: .cancel))

        // iPad anchor safety
        if let pop = ac.popoverPresentationController {
            pop.sourceView = source
            pop.sourceRect = source.bounds
        }

        present(ac, animated: true)
    }

    private func effectiveHCs(_ hc: [Int], activeSeats: [Int]) -> [Int] {
        guard !activeSeats.isEmpty else { return hc }
        let maxActive = activeSeats.map { hc[$0] }.max() ?? 0
        var out = hc
        for (i, _) in hc.enumerated() where !activeSeats.contains(i) {
            out[i] = maxActive      // push inactives up so they can’t be the low man
        }
        return out
    }
    private func recalcMoneyForCurrentHole() {
        guard let g = GameManager.shared.currentGame else { return }
        let hole = g.hole

        // 👇 GLOBAL — not per-hole
        let muted = g.isUmbrella

        var payouts = GameManager.shared.computeHolePayout(
            hole: hole,
            umbePressed: muted
        )

        // ✅ HAMMER overlay (doubles the RESULT for this hole)
        



        GameManager.shared.update { g in
            if g.playerMoney.count < WOLF_MAX_PLAYERS {
                g.playerMoney = Array(repeating: Array(repeating: 0.0, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
            }
            for s in 0..<payouts.count {
                if g.playerMoney[s].count < STANDARD_HOLES {
                    g.playerMoney[s] = Array(repeating: 0.0, count: STANDARD_HOLES)
                }
                g.playerMoney[s][hole] = payouts[s]
            }
        }

        refreshMoneyFieldsForCurrentHole()
    }
    private var hasSavedThisOpen = false

    private func debugStrokes(_ tag: String) {
        guard let g = GameManager.shared.currentGame else { return }
        print("🧮[\(tag)] names:", g.playerNames)
        print("🧮[\(tag)] actives:", g.playerActivated)
        print("🧮[\(tag)] HCs:", g.hcPlayers)
    }

    private func refreshScoreFieldsForCurrentHole() {
        guard let g = GameManager.shared.currentGame else { return }
        let h = g.hole
        let order = displayOrder
        let isTournament = g.resolvedGameType == .tournament || g.tournamentCode != nil
        let teamSlot = stablefordTeamSlotIndex(for: g)
        let maxScoreSlots = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let slots = min(scoreFields.count, maxScoreSlots)
        for s in 0..<slots {
            if let ts = teamSlot, s == ts {
                scoreFields[s].text = ""
                scoreFields[s].isEnabled = false
                scoreFields[s].backgroundColor = UIColor.systemGray6
                continue
            }
            let seat    = order[safe: s] ?? s
            let isActive = g.playerActivated[safe: seat] ?? true
            let courseH = g.courseHoleIndex(for: h)
            let par     = g.parForHole(courseH, player: seat)
            scoreFields[s].layer.borderWidth = 0
            let v = (seat < g.scores.count && h < g.scores[seat].count) ? g.scores[seat][h] : nil
            if !scoreFields[s].isFirstResponder {
                scoreFields[s].text = v.map(String.init) ?? String(par)
            }
            scoreFields[s].isEnabled = isActive
            scoreFields[s].alpha = isActive ? 1.0 : 0.4
            scoreFields[s].tag = seat
            let isCommitted = g.tournamentGameType == "scramble"
                && (g.holeCommitted[safe: h] == true)
                && v != nil
            scoreFields[s].backgroundColor = isCommitted
                ? UIColor.systemGreen.withAlphaComponent(0.3)
                : .secondarySystemBackground
        }
    }


    @IBAction private func updateDollarsTapped(_ sender: UIButton) {
        // quick flash
        let oldColor = sender.backgroundColor
        sender.backgroundColor = .systemGray
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            sender.backgroundColor = oldColor ?? UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
        }
        
        // copy current hole's amount to ALL holes
        GameManager.shared.update { g in
            let hole = max(0, min(g.hole, g.gameHoleDollarsArray.count - 1))
            var amount = g.gameHoleDollarsArray[hole]
            if amount == 0 { amount = 2.0 }             // default if somehow unset
            amount = max(1.0, amount)                   // minimum 1.0
            amount = amount.rounded()                   // snap to $1
            g.gameHoleDollarsArray = Array(repeating: amount, count: STANDARD_HOLES)
            g.holeBaseAmount = Array(repeating: amount, count: STANDARD_HOLES)
        }
        
        // repaint label
        refreshForCurrentHole()

        // debug print of the full dollars array
        if let arr = GameManager.shared.currentGame?.gameHoleDollarsArray {
            let pretty = arr.map { String(format: "%.2f", $0) }.joined(separator: ", ")
            print("Dollars per hole: [\(pretty)]")
        } else {
            print("Dollars per hole: (no current game)")
        }
    }
    
    @IBAction private func umbrellaTapped(_ sender: UIButton) {
        // ✅ block in Wolf
        guard GameManager.shared.currentGame?.resolvedGameType == .sixPointScotch else { return }

        GameManager.shared.update { $0.isUmbrella.toggle() }

        // repaint everything that might overwrite styles…
        paintEverythingForCurrentHole()

        // ✅ …then force Umbie UI LAST so it wins
        refreshUmbrellaButtonUI(sender)
    }


    
    @IBAction func previousHoleTapped(_ sender: UIButton) {
        view.endEditing(true)
        let total = GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES
        currentHole = (currentHole - 1 + total) % total
        GameManager.shared.update { $0.hole = currentHole }
        gameContentScrollView?.setContentOffset(.zero, animated: false)
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
        hasPromptedForThisHole = false
    }

    @IBAction func nextHoleTapped(_ sender: UIButton) {
        view.endEditing(true)
        let total = GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES
        currentHole = (currentHole + 1) % total
        GameManager.shared.update { $0.hole = currentHole }
        gameContentScrollView?.setContentOffset(.zero, animated: false)
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
        hasPromptedForThisHole = false
    }

    // Put near the top of GameViewController
    private let currencyFmt: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        // f.maximumFractionDigits = 0  // optional
        return f
    }()

    private func moneyString(_ x: Double) -> String {
        currencyFmt.string(from: NSNumber(value: abs(x))) ?? String(format: "$%.2f", abs(x))
    }
   
    private func refreshUmbrellaButtonUI(_ button: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }
        let muted = g.isUmbrella   // true = OFF (muted)

        let title = muted ? "Umbrella: OFF" : "Umbrella: ON"
        let bg    = muted ? UIColor.systemBrown : UIColor.systemOrange

        if #available(iOS 15.0, *) {
            var cfg = button.configuration ?? UIButton.Configuration.filled()
            cfg.title = title
            cfg.baseBackgroundColor = bg

            cfg.baseForegroundColor = .label

            // ✅ slightly smaller font
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 13, weight: .semibold) // tweak
                outgoing.foregroundColor = UIColor.label
                return outgoing
            }

            button.configuration = cfg

            // extra safety for state changes
            button.setTitleColor(.label, for: .normal)
            button.setTitleColor(.label, for: .highlighted)
            button.setTitleColor(.label, for: .selected)
            button.setTitleColor(.label, for: .disabled)
        } else {
            button.setTitle(title, for: .normal)
            button.backgroundColor = bg
            button.setTitleColor(.label, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            button.alpha = 1.0
        }
    }



    private func refreshHeaderForCurrentHole() {
        DispatchQueue.main.async {
            guard let game = GameManager.shared.currentGame else { return }
            // Use the model's hole, not self.currentHole, so returning to an
            // active game always shows the correct hole immediately.
            let h = max(0, min(game.totalHoles - 1, game.hole))
            let holeNo = h + 1
            let courseH = h % STANDARD_HOLES
            let par = game.course.pars.indices.contains(courseH) ? game.course.pars[courseH] : 4

            self.holePlaying.text = "\(holeNo)"
            self.parOfHole.text   = "\(par)"
            self.refreshHoleInfoHeader()
        }
    }
 
    @IBAction func alonePushedTapped(_ sender: UIButton) {
        sender.isSelected.toggle()

        GameManager.shared.update { g in
            // Ensure arrays are correct length (handles old saves)
            if g.aloneApplied.count != STANDARD_HOLES     { g.aloneApplied     = Array(repeating: false, count: STANDARD_HOLES) }
            if g.aloneBaseAmount.count != STANDARD_HOLES  { g.aloneBaseAmount  = Array(repeating: 0.0,  count: STANDARD_HOLES) }
            if g.gameHoleDollarsArray.count != STANDARD_HOLES { g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }

            let hole = max(0, min(g.hole, g.totalHoles - 1))

            if sender.isSelected {
                // TURN ON: double the current displayed value
                if !g.aloneApplied[hole] {
                    let current = g.gameHoleDollarsArray[hole]
                    g.gameHoleDollarsArray[hole] = roundToHalf(max(1.0, current * 2.0))
                    g.aloneApplied[hole] = true
                }
            } else {
                // TURN OFF: clear flag and recompute from pure base + remaining active flags
                if g.aloneApplied[hole] {
                    g.aloneApplied[hole] = false
                    g.recomputeHoleAmount(hole: hole)
                }
            }
        }

        // Button visuals: orange (off) ↔︎ label (on)
        if sender.isSelected {
            sender.backgroundColor = .label
            sender.setTitleColor(.systemBackground, for: .normal)
            sender.setTitle("Alone On", for: .normal)
        } else {
            sender.backgroundColor = .systemOrange
            sender.setTitleColor(.white, for: .normal)
            sender.setTitle("Alone", for: .normal)
        }

        refreshForCurrentHole()

        // (Optional) quick debug
        if let g = GameManager.shared.currentGame {
            let h = max(0, min(g.hole, g.totalHoles - 1))
            print(String(format: "Alone toggle → Hole %d dollars: %.2f", h + 1, g.gameHoleDollarsArray[h]))
        }
        
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
    }

    @objc private func reversePushedTapped(_ sender: UIButton) {
        GameManager.shared.update { g in
            if g.holeReversed.count != STANDARD_HOLES { g.holeReversed = Array(repeating: false, count: STANDARD_HOLES) }
            let hole = max(0, min(g.hole, g.totalHoles - 1))
            g.holeReversed[hole] = !g.holeReversed[hole]

            // If the hole is already committed, immediately flip the stored payouts so the
            // money display and running totals update without needing another Update Scores tap.
            // Update Scores recomputes from scratch using the flag, so there is no double-apply.
            guard g.holeCommitted[safe: hole] == true else { return }
            let totalH = g.totalHoles
            if g.playerMoney.count < WOLF_MAX_PLAYERS ||
               g.playerMoney.contains(where: { $0.count != totalH }) {
                g.playerMoney = Array(repeating: Array(repeating: 0, count: totalH), count: WOLF_MAX_PLAYERS)
            }
            for s in 0..<min(WOLF_MAX_PLAYERS, g.playerMoney.count) {
                if hole < g.playerMoney[s].count {
                    g.playerMoney[s][hole] = -g.playerMoney[s][hole]
                }
            }
        }

        guard let g = GameManager.shared.currentGame else { return }
        let hole = max(0, min(g.hole, g.totalHoles - 1))
        paintBetButtons(g, hole: hole)

        guard g.holeCommitted[safe: hole] == true else { return }

        // Repaint the per-player money row and running totals
        let payouts = (0..<min(WOLF_MAX_PLAYERS, g.playerMoney.count)).map {
            g.playerMoney[$0][safe: hole] ?? 0.0
        }
        let maxSeats = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let seatsToPaint = min(maxSeats, playerMoneyFields.count, payouts.count)
        for s in 0..<seatsToPaint {
            setMoneyField(playerMoneyFields[s], to: payouts[s])
        }
        refreshTotalMoneyLabels()

        // Push the updated hole to live spectators
        guard let sessionId = g.liveSessionId else { return }
        Task {
            let holeScores = (0..<g.activePlayerLimit).map { s -> Int in
                guard s < g.playerActivated.count, g.playerActivated[s],
                      s < g.scores.count, hole < g.scores[s].count else { return 0 }
                return g.scores[s][hole] ?? 0
            }
            let wolfMask    = g.wolfMaskByHole[safe: hole] ?? []
            let wolfSlots   = wolfMask.enumerated().compactMap { $0.element ? $0.offset : nil }
            let wolfSlot    = wolfSlots[safe: 0]
            let partnerSlot = wolfSlots[safe: 1]
            let wentAlone   = g.aloneApplied[safe: hole] ?? false
            let rerollOn    = g.rerollApplied[safe: hole] ?? false
            let rollOn      = g.rollApplied[safe: hole] ?? false
            let reversedOn  = g.holeReversed[safe: hole] ?? false
            let baseDecision: String? = wentAlone ? "alone" : rerollOn ? "reroll" : rollOn ? "roll" : nil
            let decision: String? = reversedOn
                ? (baseDecision.map { $0 + "+reverse" } ?? "reverse")
                : baseDecision
            let holePayouts = g.playerMoney.map { $0[safe: hole] ?? 0.0 }
            let holeHammer  = Int(g.hammerMultiplier(for: hole))
            let pressLevel  = g.pressLevel[safe: hole] ?? 0
            let teamWon     = hole < g.wolfTeamWonPerHole.count && g.wolfTeamWonPerHole[hole]
            do {
                try await SupabaseService.shared.submitWolfHole(
                    sessionId: sessionId,
                    hole: hole + 1,
                    scores: holeScores,
                    wolfSlot: wolfSlot,
                    partnerSlot: partnerSlot,
                    wentAlone: wentAlone,
                    teamWon: teamWon,
                    payouts: holePayouts,
                    decision: decision,
                    hammerMultiplier: holeHammer,
                    pressed: pressLevel,
                    skinWinner: nil,
                    skinValue: nil,
                    nassauStatus: nil,
                    skinCount: nil,
                    skinTiedSeats: nil,
                    mpSeats: nil
                )
            } catch {
                print("ERROR submitWolfHole (reverse) hole=\(hole + 1): \(error)")
            }
        }
    }

    @IBAction private func plusPointDollarsTapped(_ sender: UIButton) {
        stepDollars(by: 1)
    }

    @IBAction private func minusPointDollarsTapped(_ sender: UIButton) {
        stepDollars(by: -1)
    }

    @objc private func dollarStepperChanged(_ sender: UIStepper) {
        let snapped = sender.value.rounded()
        sender.value = snapped
        GameManager.shared.update { g in
            g.normalize(holes: STANDARD_HOLES)
            let h = max(0, min(g.totalHoles - 1, g.hole))
            self.currentHole = h
            g.gameHoleDollarsArray[h] = snapped
        }
        DispatchQueue.main.async {
            self.refreshForCurrentHole()
            self.paintEverythingForCurrentHole()
        }
    }

    private func syncDollarStepper() {
        guard let stepper = dollarStepper,
              let g = GameManager.shared.currentGame else { return }
        let h = max(0, min(g.totalHoles - 1, g.hole))
        stepper.value = baseStakeForHole(h, g: g)
    }

    // Call this when a score field edits
    
    @IBAction private func wolfButtonTapped(_ sender: UIButton) {
        let player = sender.tag
        guard (0..<WOLF_MAX_PLAYERS).contains(player) else { return }

        GameManager.shared.update { g in
            let hole = max(0, min(g.totalHoles - 1, g.hole))
            let totalH = g.totalHoles
            if g.wolfButtonStatus.first?.count != totalH {
                g.wolfButtonStatus = Array(repeating: Array(repeating: false, count: totalH), count: WOLF_MAX_PLAYERS)
            } else if g.wolfButtonStatus.count < WOLF_MAX_PLAYERS {
                let empty = Array(repeating: false, count: totalH)
                while g.wolfButtonStatus.count < WOLF_MAX_PLAYERS { g.wolfButtonStatus.append(empty) }
            }
            g.wolfButtonStatus[player][hole].toggle()
        }

        // ← This ensures both (or all) Wolves paint black
        refreshWolfButtons()

    }
    // Currency with NO cents
    private let currency0: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .currency
        nf.minimumFractionDigits = 0
        nf.maximumFractionDigits = 0
        nf.roundingMode = .halfUp
        return nf
    }()

    private func setScore(_ strokes: Int?, playerIndex: Int, holeIndex: Int) {
        GameManager.shared.update { g in
            guard playerIndex < g.playerNames.count,   // ✅ not g.players
                  holeIndex < g.courseParToPass.count else { return }  // ✅ not g.course.pars
            g.scores[playerIndex][holeIndex] = strokes
        }
    }


    // Exclusive prox winner per hole
    @IBAction private func proxButtonTapped(_ sender: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }
        let allowProx = g.resolvedGameType == .sixPointScotch ||
                        (g.resolvedGameType == .tournament && !showingStablefordPoints)
        guard allowProx else { return }

        let player = sender.tag
        guard (0..<WOLF_MAX_PLAYERS).contains(player) else { return }

        GameManager.shared.update { g in
            if g.proxWinnerPerHole.count != STANDARD_HOLES { g.proxWinnerPerHole = Array(repeating: nil, count: STANDARD_HOLES) }
            let hole = max(0, min(g.totalHoles - 1, g.hole))
            g.proxWinnerPerHole[hole] = (g.proxWinnerPerHole[hole] == player) ? nil : player
        }

        refreshProxButtons()
    }

    private func hammerMultiplier(for count: Int) -> Int {
        1 << max(0, count)
    }

    // Creates a stepper view with Auto Layout internals so it works inside a UIStackView.
    private func makeStepperView(title: String, minusAction: Selector, plusAction: Selector)
        -> (container: UIView, titleLabel: UILabel, levelLabel: UILabel, minus: UIButton, plus: UIButton) {
        let container = UIView()
        container.layer.cornerRadius = 10
        container.clipsToBounds = true

        let titleLabel = UILabel()
        titleLabel.text          = title
        titleLabel.font          = UIFont.systemFont(ofSize: 9, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let symConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)

        let minus = UIButton(type: .system)
        minus.setImage(UIImage(systemName: "minus", withConfiguration: symConfig), for: .normal)
        minus.addTarget(self, action: minusAction, for: .touchUpInside)
        minus.translatesAutoresizingMaskIntoConstraints = false

        let levelLabel = UILabel()
        levelLabel.text          = "–"
        levelLabel.font          = UIFont.systemFont(ofSize: 17, weight: .bold)
        levelLabel.textAlignment = .center
        levelLabel.translatesAutoresizingMaskIntoConstraints = false

        let plus = UIButton(type: .system)
        plus.setImage(UIImage(systemName: "plus", withConfiguration: symConfig), for: .normal)
        plus.addTarget(self, action: plusAction, for: .touchUpInside)
        plus.translatesAutoresizingMaskIntoConstraints = false

        [titleLabel, minus, levelLabel, plus].forEach { container.addSubview($0) }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: container.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            titleLabel.heightAnchor.constraint(equalToConstant: 14),

            minus.topAnchor.constraint(equalTo: titleLabel.bottomAnchor),
            minus.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            minus.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            minus.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 1.0/3.0),

            levelLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor),
            levelLabel.leadingAnchor.constraint(equalTo: minus.trailingAnchor),
            levelLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            levelLabel.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 1.0/3.0),

            plus.topAnchor.constraint(equalTo: titleLabel.bottomAnchor),
            plus.leadingAnchor.constraint(equalTo: levelLabel.trailingAnchor),
            plus.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            plus.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return (container, titleLabel, levelLabel, minus, plus)
    }

    @objc private func hammerStepperPlusTapped() {
        var newCount = 0
        GameManager.shared.update { g in
            g.normalize(holes: STANDARD_HOLES)
            let h = max(0, min(g.totalHoles - 1, g.hole))
            if g.hammerCountPerHole == nil || g.hammerCountPerHole?.count != STANDARD_HOLES {
                g.hammerCountPerHole = Array(repeating: 0, count: STANDARD_HOLES)
            }
            g.hammerCountPerHole![h] += 1
            newCount = g.hammerCountPerHole![h]
        }
        paintHammerStepperView(count: newCount)
        refreshDollarsLabel()
    }

    @objc private func hammerStepperMinusTapped() {
        var newCount = 0
        GameManager.shared.update { g in
            g.normalize(holes: STANDARD_HOLES)
            let h = max(0, min(g.totalHoles - 1, g.hole))
            if g.hammerCountPerHole == nil || g.hammerCountPerHole?.count != STANDARD_HOLES {
                g.hammerCountPerHole = Array(repeating: 0, count: STANDARD_HOLES)
            }
            g.hammerCountPerHole![h] = max(0, g.hammerCountPerHole![h] - 1)
            newCount = g.hammerCountPerHole![h]
        }
        paintHammerStepperView(count: newCount)
        refreshDollarsLabel()
    }

    @IBAction func sendRemoteInviteTapped(_ sender: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }
        guard let myIndex = myPlayerIndex(in: g) else { return }

        promptForRemoteStake { [weak self] stake in
            guard let self else { return }

            let round = SharedRoundBuilder.make(from: g, playerIndex: myIndex, stake: stake)

            guard let encoded = RemoteRoundCodec.encode(round) else {
                self.showRemoteImportError(message: "Could not create remote invite.")
                return
            }

            print("📤 SENDING round.playerName =", round.playerName)
            print("📤 SENDING encoded =")
            print(encoded)

            let messageBody = """
            WolfMore Remote Nassau Invite

            Player: \(round.playerName)
            Course: \(round.courseName)
            Stake: $\(stake) per bet

            Paste this code into WolfMore:
            \(encoded)
            """

            if MFMessageComposeViewController.canSendText() {
                let composer = MFMessageComposeViewController()
                composer.messageComposeDelegate = self
                composer.body = messageBody
                self.present(composer, animated: true)
            } else {
                UIPasteboard.general.string = encoded

                let ac = UIAlertController(
                    title: "Messages Unavailable",
                    message: "This device cannot send texts. The invite code was copied to the clipboard instead.",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(ac, animated: true)
            }
        }
    }
    private var onMessageComposeDismissed: (() -> Void)?

    func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                      didFinishWith result: MessageComposeResult) {
        let failed = result == .failed
        controller.dismiss(animated: true) { [weak self] in
            if failed { self?.showRemoteImportError(message: "Message failed to send.") }
            self?.onMessageComposeDismissed?()
            self?.onMessageComposeDismissed = nil
        }
    }

    private func acceptChallenge(myRound: SharedRound, opponentRound: SharedRound, stake: Int) {
        let match = RemoteMatch(
            myRound: myRound,
            opponentName: opponentRound.playerName,
            stakePerBet: stake,
            inviteCode: nil,
            isAccepted: true,
            opponentRound: opponentRound,
            roundApplied: false
        )
        print("DEBUG RemoteNassau sameCourse: \(match.sameCourse) local: \(myRound.courseName) remote: \(opponentRound.courseName)")
        RemoteMatchStore.shared.add(match)
        sendAcceptanceMessage(match: match)
    }

    private func sendAcceptanceMessage(match: RemoteMatch) {
        let body = buildAcceptanceMessage(match: match)
        if MFMessageComposeViewController.canSendText() {
            onMessageComposeDismissed = { [weak self] in
                self?.showAcceptanceConfirmation()
            }
            let composer = MFMessageComposeViewController()
            composer.messageComposeDelegate = self
            composer.body = body
            present(composer, animated: true)
        } else {
            showAcceptanceConfirmation()
        }
    }

    private func showAcceptanceConfirmation() {
        let ac = UIAlertController(
            title: "Challenge Accepted! 🏌️",
            message: "Play your round, then open Remote Match → View Matches and tap \"Apply Round & Calculate Results\".",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Let's Play!", style: .default))
        present(ac, animated: true)
    }

    private func buildAcceptanceMessage(match: RemoteMatch) -> String {
        """
        WolfMore Nassau — Challenge Accepted! 🏌️
        \(match.myRound.playerName) @ \(match.myRound.courseName)
        Stake: $\(match.stakePerBet) per bet
        Results coming after my round!
        """
    }
    @IBAction func startRemoteNassauTapped(_ sender: UIButton) {
        guard let g = GameManager.shared.currentGame else { return }

        guard let myIndex = myPlayerIndex(in: g) else {
            showRemoteImportError(message: "Set your name in Profile before importing a challenge.")
            return
        }

        self.promptForRemoteRound { [weak self] opponentRound in
            guard let self else { return }

            let myRound = SharedRoundBuilder.makeIdentity(from: g, playerIndex: myIndex)

            if self.isSamePlayer(myRound.playerName, opponentRound.playerName) {
                self.showRemoteImportError(
                    message: "You pasted your own remote round code. Paste your opponent’s code instead."
                )
                return
            }

            if let stake = opponentRound.stake {
                let ac = UIAlertController(
                    title: "Challenge Accepted",
                    message: "Stake: $\(stake) per bet, set by \(opponentRound.playerName)",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                ac.addAction(UIAlertAction(title: "Accept", style: .default) { [weak self] _ in
                    self?.acceptChallenge(myRound: myRound, opponentRound: opponentRound, stake: stake)
                })
                self.present(ac, animated: true)
            } else {
                self.promptForRemoteStake { [weak self] stake in
                    self?.acceptChallenge(myRound: myRound, opponentRound: opponentRound, stake: stake)
                }
            }
        }
    }
    private func openRemoteMatch(_ match: RemoteMatch) {
        var m = match
        if m.lockedResult == nil, let computed = m.result {
            let complete = computed.holeResults.count == STANDARD_HOLES &&
                           computed.holeResults.allSatisfy { $0.grossA != nil && $0.grossB != nil }
            if complete {
                m.lockedResult = computed
                RemoteMatchStore.shared.update(m)
            }
        }
        guard let result = m.lockedResult ?? m.result,
              let opponentRound = m.opponentRound else {
            showRemoteImportError(message: "Could not calculate Remote Nassau result.")
            return
        }
        let vc = RemoteNassauViewController()
        vc.myRound = m.myRound
        vc.opponentRound = opponentRound
        vc.result = result
        vc.sameCourse = m.sameCourse
        navigationController?.pushViewController(vc, animated: true)
    }
    private func isSamePlayer(_ a: String, _ b: String) -> Bool {
          a.trimmingCharacters(in: .whitespacesAndNewlines)
              .localizedCaseInsensitiveCompare(
                  b.trimmingCharacters(in: .whitespacesAndNewlines)
              ) == .orderedSame
      }
    private func promptForRemoteStake(completion: @escaping (Int) -> Void) {
        let ac = UIAlertController(
            title: "Nassau Stake",
            message: "Enter the stake per bet (Front / Back / Overall)",
            preferredStyle: .alert
        )

        ac.addTextField { tf in
            tf.placeholder = "10"
            tf.text = "10"
            tf.keyboardType = .numberPad
        }

        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        ac.addAction(UIAlertAction(title: "Continue", style: .default) { _ in
            let rawText = ac.textFields?.first?.text ?? "10"
            let stake = Int(rawText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 10
            completion(max(1, stake))
        })

        present(ac, animated: true)
    }
    private func myPlayerIndex(in g: GameData) -> Int? {
        let myName = (ProfileStore.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !myName.isEmpty else { return nil }

        return g.playerNames.firstIndex {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(myName) == .orderedSame
        }
    }
    private func nassauText(for value: Int) -> String {
        if value > 0 { return "\(value) up" }
        if value < 0 { return "\(-value) down" }
        return "All square"
    }
    // MARK: - Best Ball Backfill

    private func installSyncBanner() {
        guard syncBannerLabel == nil else { return }
        let label = UILabel()
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.9)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isHidden = true
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            label.heightAnchor.constraint(equalToConstant: 20),
        ])
        syncBannerLabel = label
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshSyncBanner),
            name: .bestBallSyncQueueDidChange, object: nil)
    }

    @objc private func refreshSyncBanner() {
        let count = BestBallSyncQueue.shared.pending.count
        let hasBestBall = !(GameManager.shared.currentGame?.remoteBestBallTeamMap.isEmpty ?? true)
        if count > 0 && hasBestBall {
            let word = count == 1 ? "score" : "scores"
            syncBannerLabel?.text = "  \(count) \(word) not synced  "
            syncBannerLabel?.isHidden = false
        } else {
            syncBannerLabel?.isHidden = true
        }
    }

    private func submitBestBallBackfill() {
        guard let g = GameManager.shared.currentGame else { return }
        BestBallSyncQueue.shared.enqueueBackfill(for: g)
        Task { await BestBallSyncQueue.shared.flush() }
    }

    // MARK: - Remote Nassau Import

    private func promptForRemoteRound(completion: @escaping (SharedRound) -> Void) {
        let vc = ImportRemoteRoundViewController()
        vc.modalPresentationStyle = .fullScreen

        vc.onImport = { [weak self, weak vc] rawText in
            guard let self else { return }

            let cleaned = rawText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: "\r", with: "")

            let code: String
            if let range = cleaned.range(of: "WOLFMORE_REMOTE_NASSAU:") {
                code = String(cleaned[range.lowerBound...])
            } else {
                code = cleaned
            }

            print("📥 Raw typed text:")
            print(rawText)

            print("📥 Cleaned typed text:")
            print(cleaned)

            print("📥 Extracted code:")
            print(code)

            guard !code.isEmpty else {
                vc?.dismiss(animated: true) {
                    self.showRemoteImportError(message: "Paste a shared round code first.")
                }
                return
            }

            //
            // 🔥 SIMPLE TEST MODE (ADD THIS BLOCK)
            //
            if code.contains("-") {
                let parts = code.split(separator: "-")
                
                if parts.count == 2 {
                    let name = String(parts[0])
                    let scoreString = String(parts[1])
                    
                    let scores = scoreString.compactMap { Int(String($0)) }
                    
                    if scores.count == STANDARD_HOLES {
                        let round = SharedRound(
                            playerName: name,
                            courseName: "WolfMore",
                            pars: Array(repeating: 4, count: STANDARD_HOLES),
                            hcs: Array(1...STANDARD_HOLES),
                            scores: scores,
                            fairways: Array(repeating: nil, count: STANDARD_HOLES),
                            girs: Array(repeating: nil, count: STANDARD_HOLES),
                            putts: Array(repeating: nil, count: STANDARD_HOLES),
                            courseHandicap: 0
                        )

                        print("✅ SIMPLE IMPORT =", round.playerName)

                        vc?.dismiss(animated: true) {
                            completion(round)
                        }
                        return
                    }
                }
            }
            //
            // 🔥 END SIMPLE MODE
            //

            guard let round = RemoteRoundCodec.decode(code) else {
                vc?.dismiss(animated: true) {
                    self.showRemoteImportError(message: "That shared round code could not be read.")
                }
                return
            }

            vc?.dismiss(animated: true) {
                completion(round)
            }
        }

        present(vc, animated: true)
    }
    private func showRemoteImportError(message: String = "That shared round code could not be read.") {
        let ac = UIAlertController(
            title: "Import Failed",
            message: message,
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "OK", style: .default))
        present(ac, animated: true)
    }
    private func importRemoteRoundFromClipboardOrPrompt(completion: @escaping (SharedRound) -> Void) {
        if let clipboard = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !clipboard.isEmpty {

            let cleaned = clipboard
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: "\r", with: "")

            let code: String
            if let range = cleaned.range(of: "WOLFMORE_REMOTE_NASSAU:") {
                code = String(cleaned[range.lowerBound...])
            } else {
                code = cleaned
            }

            print("📋 Clipboard text:")
            print(cleaned)

            if let round = RemoteRoundCodec.decode(code) {
                print("✅ Imported from clipboard =", round.playerName)
                completion(round)
                return
            }
        }

        promptForRemoteRound(completion: completion)
    }
    
    @IBAction func remoteMatchesTapped(_ sender: UIButton) {
        let vc = RemoteMatchesViewController()
        navigationController?.pushViewController(vc, animated: true)
    }
    @IBAction func updateScorePushed(_ sender: UIButton) {
        sender.isEnabled = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            sender.isEnabled = true
        }

        GameManager.shared.update { g in
            if g.startHole == nil {
                g.startHole = g.hole
            }
        }

        // 0) get current game / hole
        guard let snap = GameManager.shared.currentGame else { return }
        let hole = snap.hole
        guard (0..<snap.totalHoles).contains(hole) else { return }

        // Block commit if any active player has no score entered
        let valOrder = displayOrder
        let valTeamSlot = stablefordTeamSlotIndex(for: snap)
        let valSlots = min(scoreFields.count, snap.activePlayerLimit)
        var missingScore = false
        for s in 0..<valSlots {
            if let ts = valTeamSlot, s == ts { continue }
            let seat = valOrder[safe: s] ?? s
            guard snap.playerActivated[safe: seat] == true else { continue }
            if (scoreFields[s].text ?? "").isEmpty {
                scoreFields[s].layer.borderWidth = 2
                scoreFields[s].layer.borderColor = UIColor.systemRed.cgColor
                scoreFields[s].layer.cornerRadius = 6
                scoreFields[s].layer.masksToBounds = true
                missingScore = true
            }
        }
        if missingScore { showEnterScoresMessage(); return }

        // ✅ use global flag (true = mute double everywhere)
        let umbrellaMuted = (snap.resolvedGameType == .sixPointScotch) ? snap.isUmbrella : false

        // keep your press logic
        let pressOnThisHole = (hole < snap.pressedPushedToggleArray.count)
            ? snap.pressedPushedToggleArray[hole]
            : false

        // 1) save scores from UI + mark hole committed
        GameManager.shared.update { g in
            let totalH = g.totalHoles
            if g.scores.count < WOLF_MAX_PLAYERS || g.scores.contains(where: { $0.count != totalH }) {
                g.scores = Array(repeating: Array(repeating: nil, count: totalH), count: WOLF_MAX_PLAYERS)
            }

            if g.holeCommitted.count != totalH {
                g.holeCommitted = Array(repeating: false, count: totalH)
            }

            let slots = min(g.activePlayerLimit, scoreFields.count)
            for s in 0..<slots {
                let seat = scoreFields[s].tag
                guard (0..<g.activePlayerLimit).contains(seat) else { continue }
                g.scores[seat][hole] = Int(scoreFields[s].text ?? "")
            }

            g.holeCommitted[hole] = true
        }

        // Save last round after the final hole score is stored
        let totalH = GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES
        if hole == totalH - 1 {
            GameManager.shared.saveCurrentRoundAsLastRound()
            print("✅ Last round saved at end of hole \(totalH)")
        }

        // 2) recalculate Nassau immediately (skipped for >5-player games where Nassau is disabled)
        GameManager.shared.update { g in
            let activeSideGameCount = (0..<g.activePlayerLimit).filter {
                (g.playerActivated[safe: $0] ?? false) &&
                !(g.playerNames[safe: $0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count
            guard activeSideGameCount <= MAX_PLAYERS else { return }
            if var ns = g.nassauState {
                NassauEngine.recalculate(state: &ns, gameData: g)
                g.nassauState = ns
            }
        }

        // 2b) recalculate local skins so live bar and results stay current (skipped for >5-player games)
        if GameManager.shared.currentGame?.tournamentCode == nil {
            GameManager.shared.update { g in
                let activeSideGameCount = (0..<g.activePlayerLimit).filter {
                    (g.playerActivated[safe: $0] ?? false) &&
                    !(g.playerNames[safe: $0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }.count
                guard activeSideGameCount <= MAX_PLAYERS else { return }
                if var ss = g.skinsState, ss.settings.isEnabled {
                    SkinsEngine.recalculate(state: &ss, gameData: g)
                    g.skinsState = ss
                }
            }
        }

        // 3) press carry-forward
        // Use the pure pressed amount (holeBaseAmount × pressMultiplier), not gameHoleDollarsArray
        // which may include roll/alone from this hole. Those are per-hole and must not leak forward.
        if pressOnThisHole {
            GameManager.shared.update { g in
                guard hole < g.gameHoleDollarsArray.count,
                      hole < g.pressedPushedToggleArray.count else { return }
                if g.holeBaseAmount.count != STANDARD_HOLES { g.holeBaseAmount = Array(repeating: 2.0, count: STANDARD_HOLES) }

                let end = (hole < 9) ? 9 : STANDARD_HOLES
                let pureBase = g.holeBaseAmount[hole] <= 0 ? 2.0 : g.holeBaseAmount[hole]
                let pl = g.pressLevel[safe: hole] ?? 0
                let pressedBase: Double
                if pl > 0 {
                    pressedBase = g.pressStyle == .additive
                        ? pureBase * Double(pl + 1)
                        : pureBase * Double(1 << pl)
                } else {
                    pressedBase = pureBase
                }
                let carryAmount = max(1.0, (pressedBase * 2).rounded() / 2.0)

                for idx in hole..<min(end, g.gameHoleDollarsArray.count) {
                    if idx < g.pressedPushedToggleArray.count {
                        g.pressedPushedToggleArray[idx] = true
                    }
                    g.gameHoleDollarsArray[idx] = carryAmount
                    // Sync holeBaseAmount for future holes so recomputeHoleAmount stays correct
                    if idx > hole { g.holeBaseAmount[idx] = pureBase }
                }
            }
        }

        // 4) compute payouts using GLOBAL umbrella
        let rawPayouts = GameManager.shared.computeHolePayout(
            hole: hole,
            umbePressed: umbrellaMuted
        )
        let isHoleReversed = GameManager.shared.currentGame?.holeReversed[safe: hole] ?? false
        let payouts: [Double] = isHoleReversed ? rawPayouts.map { -$0 } : rawPayouts

        // 5) save payouts
        GameManager.shared.update { g in
            let totalH = g.totalHoles
            if g.playerMoney.count < WOLF_MAX_PLAYERS || g.playerMoney.contains(where: { $0.count != totalH }) {
                g.playerMoney = Array(repeating: Array(repeating: 0, count: totalH), count: WOLF_MAX_PLAYERS)
            }

            let seats = min(WOLF_MAX_PLAYERS, g.playerMoney.count, payouts.count)
            for s in 0..<seats {
                g.playerMoney[s][hole] = payouts[s]
            }
        }

        // 5b) Cascade: re-run payouts for any later committed standings holes
        if let g = GameManager.shared.currentGame, g.resolvedGameType.supportsSevenPlayers {
            let activeCount = g.playerActivated.prefix(WOLF_MAX_PLAYERS)
                .enumerated()
                .filter { g.playerActivated[$0.offset] &&
                    !g.playerNames[$0.offset].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .count
            if activeCount > 0 {
                let totalH = g.totalHoles
                let boundary = (totalH / activeCount) * activeCount
                for laterHole in (hole + 1)..<totalH {
                    guard laterHole >= boundary,
                          g.holeCommitted[safe: laterHole] == true else { continue }
                    let laterRaw = GameManager.shared.computeHolePayout(
                        hole: laterHole,
                        umbePressed: umbrellaMuted
                    )
                    let laterReversed = g.holeReversed[safe: laterHole] ?? false
                    let laterPayouts: [Double] = laterReversed ? laterRaw.map { -$0 } : laterRaw
                    GameManager.shared.update { g2 in
                        let seats = min(WOLF_MAX_PLAYERS, g2.playerMoney.count, laterPayouts.count)
                        for s in 0..<seats {
                            if g2.playerMoney[s].count > laterHole {
                                g2.playerMoney[s][laterHole] = laterPayouts[s]
                            }
                        }
                    }
                }
            }
        }

        // 5c) Remote Nassau per-hole write — upsert into remote_nassau_hole_scores
        //     Skip for Best Ball matches; those are handled exclusively by section 5d.
        if let g = GameManager.shared.currentGame {
            let matchIds: [String] = {
                let ids = g.remoteMatchIds
                if !ids.isEmpty { return ids }
                return g.remoteMatchId.map { [$0] } ?? []
            }()
            if !matchIds.isEmpty {
                let hc = g.course.holeHandicaps[safe: hole] ?? (hole + 1)
                Task {
                    for matchId in matchIds {
                        guard shouldUseNassauSubmit(matchId: matchId,
                                                    bestBallTeamMap: g.remoteBestBallTeamMap) else { continue }
                        let ownerSlot = WolfActions.remoteNassauOwnerSlot(
                            matchId: matchId, game: g, myPlayerIndex: self.myPlayerIndex(in: g))
                        guard ownerSlot < g.scores.count, let gross = g.scores[ownerSlot][hole] else { continue }
                        let playerHc  = g.hcPlayers[safe: ownerSlot] ?? 0
                        let ownerName = g.playerNames[safe: ownerSlot] ?? (ProfileStore.name ?? "")
                        let side: String?
                        if let map = g.remoteNassauSideMap {
                            side = map[matchId]
                        } else {
                            side = g.remoteNassauSide  // old save: same side for all matches
                        }
                        guard let side else {
                            print("ERROR remote nassau write skipped — side unknown for matchId \(matchId)")
                            continue
                        }
                        print("DEBUG remote nassau writing: matchId=\(matchId) side=\(side) hole=\(hole + 1) score=\(gross) hc=\(hc) playerHc=\(playerHc) name=\(ownerName)")
                        do {
                            try await SupabaseService.shared.submitRemoteNassauHole(
                                matchId:    matchId,
                                side:       side,
                                hole:       hole + 1,
                                grossScore: gross,
                                handicap:   hc,
                                playerHc:   playerHc,
                                playerName: ownerName
                            )
                            print("DEBUG remote nassau write SUCCESS: matchId=\(matchId) side=\(side) hole=\(hole + 1)")
                        } catch {
                            print("ERROR remote nassau write FAILED: matchId=\(matchId) side=\(side) hole=\(hole + 1) error=\(error)")
                        }
                    }
                }
            }
        }

        // 5d) Best Ball per-hole write — auto-submit from scorecard for linked local players
        if let g = GameManager.shared.currentGame, !g.remoteBestBallTeamMap.isEmpty {
            let hc = g.course.holeHandicaps[safe: hole] ?? (hole + 1)
            for matchId in g.remoteMatchIds {
                guard let teamMap = g.remoteBestBallTeamMap[matchId],
                      let side = g.remoteNassauSideMap?[matchId] else { continue }
                for (slot, uuid) in g.playerUUIDs.enumerated() {
                    guard let team = teamMap[uuid.uuidString] else { continue }
                    guard g.playerActivated[safe: slot] == true else { continue }
                    let scoreOpt: Int? = g.scores[safe: slot]?[safe: hole] ?? nil
                    if let gross = scoreOpt, gross > 0 {
                        let playerHc = g.hcPlayers[safe: slot] ?? 0
                        let name     = g.playerNames[safe: slot]
                        let sub = BestBallHoleSubmission(
                            team: team, grossScore: gross, pickUp: false,
                            handicap: hc, playerHc: playerHc, playerName: name)
                        Task {
                            do {
                                try await SupabaseService.shared.submitBestBallHole(
                                    matchId: matchId, side: side, hole: hole + 1, submission: sub)
                            } catch {
                                BestBallSyncQueue.shared.enqueue(PendingBestBallOp(
                                    kind: .upsert, matchId: matchId, side: side, team: team,
                                    hole: hole + 1, grossScore: gross, pickUp: false,
                                    handicap: hc, playerHc: g.hcPlayers[safe: slot] ?? 0,
                                    playerName: g.playerNames[safe: slot]))
                            }
                        }
                    } else if scoreOpt == nil {
                        Task {
                            do {
                                try await SupabaseService.shared.clearBestBallHole(
                                    matchId: matchId, side: side, team: team, hole: hole + 1)
                            } catch {
                                BestBallSyncQueue.shared.enqueue(PendingBestBallOp(
                                    kind: .delete, matchId: matchId, side: side, team: team,
                                    hole: hole + 1, grossScore: nil, pickUp: false,
                                    handicap: 0, playerHc: nil, playerName: nil))
                            }
                        }
                    }
                }
            }
        }

        // 5e) Tournament hole score write — backfills startHole...hole so rejoining groups
        //     catch up any holes the server hasn't seen yet.
        if let g = GameManager.shared.currentGame, let tCode = g.tournamentCode {
            let gCode  = g.groupCode ?? ""
            let startH = max(0, min(g.totalHoles - 1, g.startHole ?? hole))
            let endH   = max(0, min(g.totalHoles - 1, hole))
            let backfillRange: [Int] = startH <= endH
                ? Array(startH...endH)
                : Array(startH..<g.totalHoles) + Array(0...endH)

            Task {
                // Re-check tournament day against server at submission time to avoid stale cached value.
                let effectiveDay: Int
                if let liveDay = (try? await SupabaseService.shared.fetchTournament(code: tCode))?.currentDay {
                    if liveDay > g.tournamentDay {
                        GameManager.shared.update { $0.tournamentDay = liveDay }
                    }
                    effectiveDay = liveDay
                } else {
                    effectiveDay = g.tournamentDay
                }

                let isPureStableford = g.tournamentGameType == "stableford"

                // Scramble: one gross score per hole (seat 0 = the team), submitted as the team name.
                if g.tournamentGameType == "scramble" {
                    let teamName = g.scrambleTeamName ?? (g.playerNames[safe: 0] ?? "Team")
                    for backfillHole in backfillRange {
                        guard let gross = g.scores[safe: 0].flatMap({ $0[safe: backfillHole] }) ?? nil else { continue }
                        let par = g.courseParToPass[safe: backfillHole] ?? 4
                        do {
                            try await SupabaseService.shared.submitTournamentHoleScore(
                                playerSlot:     0,
                                playerName:     teamName,
                                hole:           backfillHole,
                                grossScore:     gross,
                                netScore:       gross - par,
                                holeMoney:      0,
                                totalMoney:     0,
                                holeHc:         par,
                                playerHc:       0,
                                tournamentCode: tCode,
                                groupCode:      gCode,
                                day:            effectiveDay,
                                game_type:      "scramble"
                            )
                        } catch {
                            print("ERROR scramble tournament write hole=\(backfillHole+1): \(error)")
                        }
                    }
                    return
                }

                // Wolf/Skins money submission — skipped for pure Stableford tournaments.
                if !isPureStableford {
                    for backfillHole in backfillRange {
                        let holeHc = g.course.holeHandicaps[safe: backfillHole] ?? (backfillHole + 1)

                        for seat in 0..<min(MAX_PLAYERS, g.playerActivated.count) {
                            guard g.playerActivated[seat],
                                  seat < g.scores.count,
                                  let gross = g.scores[seat][backfillHole] else { continue }
                            let name = g.playerNames[safe: seat] ?? ""
                            guard !name.isEmpty else { continue }

                            let playerHc = g.hcPlayers[safe: seat] ?? 0
                            let holeMoney = seat < g.playerMoney.count
                                ? (g.playerMoney[seat][safe: backfillHole] ?? 0.0) : 0.0
                            // totalMoney = running sum from startHole through backfillHole
                            let totalRange: [Int] = startH <= backfillHole
                                ? Array(startH...backfillHole)
                                : Array(startH..<g.totalHoles) + Array(0...backfillHole)
                            let totalMoney = seat < g.playerMoney.count
                                ? totalRange.reduce(0.0) { $0 + (g.playerMoney[seat][safe: $1] ?? 0.0) }
                                : 0.0
                            let playerSI = g.hcForHole(backfillHole, player: seat)
                            let strokes  = GameManager.shared.absoluteStrokesGiven(playerHC: playerHc, strokeIndex: playerSI)
                            let netScore = gross - strokes

                            do {
                                print("🏆 5e tournament write seat=\(seat) name=\(name) hole=\(backfillHole+1) gross=\(gross) net=\(netScore) holeMoney=\(holeMoney) totalMoney=\(totalMoney)")
                                try await SupabaseService.shared.submitTournamentHoleScore(
                                    playerSlot:     seat,
                                    playerName:     name,
                                    hole:           backfillHole,
                                    grossScore:     gross,
                                    netScore:       netScore,
                                    holeMoney:      holeMoney,
                                    totalMoney:     totalMoney,
                                    holeHc:         holeHc,
                                    playerHc:       playerHc,
                                    tournamentCode: tCode,
                                    groupCode:      gCode,
                                    day:            effectiveDay,
                                    game_type:      "wolf"
                                )
                            } catch {
                                print("ERROR 5e tournament write failed seat=\(seat) name=\(name) hole=\(backfillHole+1): \(error)")
                            }
                        }
                    }
                }

                // 5e-stableford) Individual pts per player + one team row per hole.
                // Runs for pure Stableford AND for hybrid Wolf/Skins + stableford_enabled tournaments.
                if isPureStableford || (g.tournamentStablefordEnabled == true) {
                    struct SFPlayerRow {
                        let seat: Int; let name: String; let gross: Int; let strokes: Int
                        let holePts: Int; let totalPts: Int; let playerHc: Int
                    }
                    for backfillHole in backfillRange {
                        let holeHc = g.course.holeHandicaps[safe: backfillHole] ?? (backfillHole + 1)
                        let range: [Int] = startH <= backfillHole
                            ? Array(startH...backfillHole)
                            : Array(startH..<g.totalHoles) + Array(0...backfillHole)

                        // Pre-compute all values synchronously before concurrent submission.
                        var playerRows: [SFPlayerRow] = []
                        for seat in 0..<min(MAX_PLAYERS, g.playerActivated.count) {
                            guard g.playerActivated[seat],
                                  seat < g.scores.count,
                                  let gross = g.scores[seat][backfillHole] else { continue }
                            let name = g.playerNames[safe: seat] ?? ""
                            guard !name.isEmpty else { continue }
                            let playerHc = g.hcPlayers[safe: seat] ?? 0
                            let playerSI = g.hcForHole(backfillHole, player: seat)
                            let playerPar = g.parForHole(backfillHole, player: seat)
                            let strokes  = GameManager.shared.absoluteStrokesGiven(playerHC: playerHc, strokeIndex: playerSI)
                            let holePts = GameManager.shared.stablefordPoints(
                                grossScore: gross, par: playerPar, playerHC: playerHc,
                                strokeIndex: playerSI, baseline: g.stablefordBaseline,
                                mode: g.stablefordMode, modifiedTable: g.modifiedStablefordTable) ?? 0
                            let totalPts = range.reduce(0) { sum, h in
                                guard h < g.scores[seat].count, let sc = g.scores[seat][h] else { return sum }
                                let p  = g.parForHole(h, player: seat)
                                let si = g.hcForHole(h, player: seat)
                                return sum + (GameManager.shared.stablefordPoints(
                                    grossScore: sc, par: p, playerHC: playerHc,
                                    strokeIndex: si, baseline: g.stablefordBaseline,
                                    mode: g.stablefordMode, modifiedTable: g.modifiedStablefordTable) ?? 0)
                            }
                            playerRows.append(SFPlayerRow(seat: seat, name: name, gross: gross,
                                strokes: strokes, holePts: holePts, totalPts: totalPts, playerHc: playerHc))
                        }
                        let teamHolePts  = GameManager.shared.teamHoleScore(hole: backfillHole, game: g)
                        let teamTotalPts = range.reduce(0) { $0 + GameManager.shared.teamHoleScore(hole: $1, game: g) }

                        // Submit individual + team rows concurrently so they land simultaneously,
                        // preventing the leaderboard from seeing individual data before team data.
                        await withTaskGroup(of: Void.self) { group in
                            for row in playerRows {
                                group.addTask {
                                    do {
                                        try await SupabaseService.shared.submitTournamentHoleScore(
                                            playerSlot:     row.seat,
                                            playerName:     row.name,
                                            hole:           backfillHole,
                                            grossScore:     row.gross,
                                            netScore:       row.gross - row.strokes,
                                            holeMoney:      Double(row.holePts),
                                            totalMoney:     Double(row.totalPts),
                                            holeHc:         holeHc,
                                            playerHc:       row.playerHc,
                                            tournamentCode: tCode,
                                            groupCode:      gCode,
                                            day:            effectiveDay,
                                            game_type:      "stableford"
                                        )
                                    } catch {
                                        print("ERROR 5e-stableford write seat=\(row.seat) hole=\(backfillHole+1): \(error)")
                                    }
                                }
                            }
                            group.addTask {
                                do {
                                    try await SupabaseService.shared.submitTournamentHoleScore(
                                        playerSlot:     0,
                                        playerName:     "Team",
                                        hole:           backfillHole,
                                        grossScore:     0,
                                        netScore:       0,
                                        holeMoney:      Double(teamHolePts),
                                        totalMoney:     Double(teamTotalPts),
                                        holeHc:         holeHc,
                                        playerHc:       0,
                                        tournamentCode: tCode,
                                        groupCode:      gCode,
                                        day:            effectiveDay,
                                        game_type:      "stableford_team"
                                    )
                                } catch {
                                    print("ERROR 5e-stableford team write hole=\(backfillHole+1): \(error)")
                                }
                            }
                        }
                    }
                }

                // 5e-skins) Skins tournament backfill — absolute HC winner determination.
                // SkinsEngine.recalculate() is NOT called here; winners are determined inline
                // using absoluteStrokesGiven so tournament skins always use absolute HC.
                // When scoring = "both", runs twice: net → game_type "skins", gross → "gross_skins",
                // each using half the pot so the total payout equals the configured amount per day.
                let tourneySkinsState = g.skinsState ?? SkinsEngine.makeDefaultState()
                let activeIndexes = (0..<min(MAX_PLAYERS, g.playerActivated.count)).filter { g.playerActivated[$0] }
                guard activeIndexes.count >= 2 else { return }

                let skinValue   = tourneySkinsState.settings.skinValue
                let basePot     = g.tournamentPotAmount
                let activeCount = activeIndexes.count
                let carryTies   = g.tournamentCarryTies == true

                let scoringMode = g.tournamentScoringType ?? "net"
                let skinPasses: [(useGross: Bool, gameType: String, effectivePot: Double?)]
                // Scramble has already returned early above. Everything that isn't a dedicated
                // Skins tournament is Wolf-style — write both net and gross overlays regardless
                // of the exact tournamentGameType string ("wolf", nil, or any future variant).
                let isSkinsTournament = g.tournamentGameType == "skins"
                if !isSkinsTournament {
                    // Wolf (and any non-skins) tournament: always surface both passes as overlays.
                    // No skins pot in Wolf, so effectivePot is nil for both.
                    skinPasses = [(false, "skins", nil), (true, "gross_skins", nil)]
                } else if scoringMode == "gross" {
                    skinPasses = [(true,  "gross_skins", basePot)]
                } else if scoringMode == "both_combined" {
                    // Combined Pool: pot allocated by leaderboard based on total skins across both types.
                    // Write both passes with no effectivePot so totalMoney rows are omitted;
                    // the leaderboard reads skinsWon and divides the full pot itself.
                    skinPasses = [(false, "skins",       nil),
                                  (true,  "gross_skins", nil)]
                } else if scoringMode.hasPrefix("both:"),
                          let grossPct = Double(scoringMode.dropFirst("both:".count)) {
                    // Custom split: "both:NN" where NN is the integer % to gross.
                    let grossFrac = min(0.99, max(0.01, grossPct / 100.0))
                    skinPasses = [(false, "skins",       basePot.map { $0 * (1.0 - grossFrac) }),
                                  (true,  "gross_skins", basePot.map { $0 * grossFrac })]
                } else if scoringMode.hasPrefix("both") {
                    // Default "both" = 50/50 split
                    let half = basePot.map { $0 / 2.0 }
                    skinPasses = [(false, "skins",       half),
                                  (true,  "gross_skins", half)]
                } else {
                    // "net" (default) — also write gross_skins so the Gross Skins leaderboard
                    // tab is populated. tournamentGameType can be stale/wrong (e.g., a Wolf
                    // tournament stored as "skins" in the DB), so we can't rely on the Wolf
                    // branch above to catch every case. Writing gross_skins here is always safe:
                    // no pot is attached, so it costs nothing extra for Skins-net tournaments.
                    skinPasses = [(false, "skins",       basePot),
                                  (true,  "gross_skins", nil)]
                }

                for pass in skinPasses {
                    let isPotMode = (pass.effectivePot ?? 0) > 0

                    // Pre-compute winner per committed hole for this pass's scoring method.
                    var absWinnerByHole: [Int: Int] = [:]
                    var potByHole:       [Int: Int] = [:]
                    var currentPot = 1

                    for h in 0..<g.totalHoles {
                        guard g.holeCommitted[safe: h] == true else { continue }
                        var scored: [(idx: Int, net: Int)] = []
                        var complete = true
                        for idx in activeIndexes {
                            guard idx < g.scores.count,
                                  h < g.scores[idx].count,
                                  let gross = g.scores[idx][h] else { complete = false; break }
                            let playerHc = g.hcPlayers[safe: idx] ?? 0
                            let playerSI = g.hcForHole(h, player: idx)
                            let net = pass.useGross ? gross
                                : gross - GameManager.shared.absoluteStrokesGiven(playerHC: playerHc, strokeIndex: playerSI)
                            scored.append((idx, net))
                        }
                        guard complete, let low = scored.map(\.net).min() else { continue }
                        let winners = scored.filter { $0.net == low }
                        potByHole[h] = currentPot
                        if winners.count == 1 {
                            absWinnerByHole[h] = winners[0].idx
                            currentPot = 1
                        } else if carryTies {
                            currentPot += 1
                        } else {
                            currentPot = 1
                        }
                    }

                    for backfillHole in backfillRange {
                        guard g.holeCommitted[safe: backfillHole] == true else { continue }

                        var cumulativeMoney: [Int: Double] = [:]
                        var holeMoneyBySeat: [Int: Double] = [:]
                        var cumulativeSkinsWon: [Int: Int] = [:]

                        for h in 0...backfillHole {
                            guard let winner = absWinnerByHole[h] else { continue }
                            let skinsPot = potByHole[h] ?? 1
                            if !isPotMode {
                                let earned = Double(activeCount - 1) * skinValue * Double(skinsPot)
                                let paid   = skinValue * Double(skinsPot)
                                for idx in activeIndexes {
                                    if idx == winner {
                                        cumulativeMoney[idx, default: 0] += earned
                                        cumulativeSkinsWon[idx, default: 0] += skinsPot
                                        if h == backfillHole { holeMoneyBySeat[idx] = earned }
                                    } else {
                                        cumulativeMoney[idx, default: 0] -= paid
                                        if h == backfillHole { holeMoneyBySeat[idx] = -paid }
                                    }
                                }
                            } else {
                                cumulativeSkinsWon[winner, default: 0] += skinsPot
                            }
                        }

                        if isPotMode, let pot = pass.effectivePot {
                            let totalSkins = cumulativeSkinsWon.values.reduce(0, +)
                            for idx in activeIndexes {
                                let won = cumulativeSkinsWon[idx] ?? 0
                                cumulativeMoney[idx] = totalSkins > 0 ? (Double(won) / Double(totalSkins)) * pot : 0
                                holeMoneyBySeat[idx] = 0
                            }
                        }

                        for seat in activeIndexes {
                            guard let tCode = g.tournamentCode, !tCode.isEmpty else { continue }
                            let name = g.playerNames[safe: seat] ?? ""
                            guard !name.isEmpty else { continue }
                            let gross    = (seat < g.scores.count && backfillHole < g.scores[seat].count)
                                               ? (g.scores[seat][backfillHole] ?? 0) : 0
                            let holeHc   = g.course.holeHandicaps[safe: backfillHole] ?? (backfillHole + 1)
                            let playerHc = g.hcPlayers[safe: seat] ?? 0
                            let playerSI = g.hcForHole(backfillHole, player: seat)
                            let pops     = pass.useGross ? 0 : GameManager.shared.absoluteStrokesGiven(playerHC: playerHc, strokeIndex: playerSI)
                            let net      = gross - pops
                            let holeMoney  = holeMoneyBySeat[seat] ?? 0
                            let totalMoney = cumulativeMoney[seat] ?? 0
                            let skinsWon   = cumulativeSkinsWon[seat] ?? 0

                            do {
                                try await SupabaseService.shared.submitTournamentHoleScore(
                                    playerSlot:     seat,
                                    playerName:     name,
                                    hole:           backfillHole,
                                    grossScore:     gross,
                                    netScore:       net,
                                    holeMoney:      holeMoney,
                                    totalMoney:     totalMoney,
                                    holeHc:         holeHc,
                                    tournamentCode: tCode,
                                    groupCode:      gCode,
                                    day:            effectiveDay,
                                    game_type:      pass.gameType,
                                    skins_won:      skinsWon
                                )
                            } catch {
                                print("ERROR 5e-skins write failed seat=\(seat) name=\(name) hole=\(backfillHole+1) type=\(pass.gameType): \(error)")
                            }
                        }
                    }
                }
            }
        }

        // 5d) Wolf Live score sync — backfills all committed holes (0...hole) so spectators
        //     who join mid-round see the full history, not just the hole being committed now.
        print("DEBUG 5d liveSessionId=\(GameManager.shared.currentGame?.liveSessionId ?? "nil")")
        if let g = GameManager.shared.currentGame, let sessionId = g.liveSessionId {
            Task {
                for backfillHole in 0...hole {
                    guard g.holeCommitted[safe: backfillHole] == true else { continue }

                    let holeScores = (0..<g.activePlayerLimit).map { s -> Int in
                        guard s < g.playerActivated.count, g.playerActivated[s],
                              s < g.scores.count, backfillHole < g.scores[s].count else { return 0 }
                        return g.scores[s][backfillHole] ?? 0
                    }
                    // For Match Play: teams are fixed, so wolfSlot/partnerSlot come from matchPlayTeamA.
                    // For regular Wolf: derive from wolfButtonStatus mask.
                    let wolfSlot: Int?
                    let partnerSlot: Int?
                    // "m1a,m1b[,m2a,m2b]" — lets spectator compute match results from net scores
                    // instead of money deltas, so $0 stake and M1-halved holes work correctly.
                    let mpSeats: String?
                    if g.resolvedGameType.isMatchPlay {
                        wolfSlot    = g.matchPlayTeamA?.first
                        partnerSlot = (g.matchPlayTeamA?.count ?? 0) > 1 ? g.matchPlayTeamA?[1] : nil
                        if let a1 = g.matchPlayTeamA?.first, let b1 = g.matchPlayTeamB?.first {
                            if g.isDualMatch,
                               let a2 = g.matchPlayTeamA2?.first, let b2 = g.matchPlayTeamB2?.first {
                                mpSeats = "\(a1),\(b1),\(a2),\(b2)"
                            } else {
                                mpSeats = "\(a1),\(b1)"
                            }
                        } else {
                            mpSeats = nil
                        }
                    } else {
                        let wolfMask      = g.wolfMaskByHole[safe: backfillHole] ?? []
                        let wolfTeamSlots = wolfMask.enumerated().compactMap { $0.element ? $0.offset : nil }
                        wolfSlot    = wolfTeamSlots[safe: 0]
                        partnerSlot = wolfTeamSlots[safe: 1]
                        mpSeats     = nil
                    }
                    let wentAlone     = g.aloneApplied[safe: backfillHole] ?? false
                    let rerollOn      = g.rerollApplied[safe: backfillHole] ?? false
                    let rollOn        = g.rollApplied[safe: backfillHole] ?? false
                    let reversedHole  = g.holeReversed[safe: backfillHole] ?? false
                    let pressLevel    = g.pressLevel[safe: backfillHole] ?? 0
                    let teamWon       = backfillHole < g.wolfTeamWonPerHole.count && g.wolfTeamWonPerHole[backfillHole]
                    let holePayouts   = g.playerMoney.map { $0[safe: backfillHole] ?? 0.0 }
                    // "matchplay"/"bestball" signal the format to spectators; Wolf uses alone/reroll/roll.
                    // "+reverse" suffix means the hole payout was flipped.
                    let baseDecision: String? = g.resolvedGameType == .bestBall ? "bestball" :
                        (g.resolvedGameType == .matchPlay || g.resolvedGameType == .fourball) ? "matchplay" :
                        wentAlone ? "alone" : rerollOn ? "reroll" : rollOn ? "roll" : nil
                    let decision: String? = reversedHole
                        ? (baseDecision.map { $0 + "+reverse" } ?? "reverse")
                        : baseDecision
                    let holeHammer    = Int(g.hammerMultiplier(for: backfillHole))

                    // Skin winner/value/count/tied seats for this hole
                    let holeSkinResult = g.skinsState?.resultsByHole[safe: backfillHole]
                    let holeSkinWinner: String? = holeSkinResult.flatMap { r in
                        guard let idx = r.winningPlayerIndexes.first else { return nil }
                        return g.playerNames[safe: idx]
                    }
                    let holeSkinValue: Double? = holeSkinResult.flatMap { r -> Double? in
                        guard !r.winningPlayerIndexes.isEmpty, let ss = g.skinsState else { return nil }
                        if ss.settings.potAmount ?? 0 > 0 { return nil }
                        let activeCount = (0..<MAX_PLAYERS).filter {
                            g.playerActivated[safe: $0] == true && ss.playerIncluded[safe: $0] == true
                        }.count
                        guard activeCount > 1 else { return nil }
                        return Double(r.awardedSkinCount) * Double(activeCount - 1) * ss.settings.skinValue
                    }
                    // N for "{N}S": awardedSkinCount when there's a winner (accounts for carryover)
                    let holeSkinCount: Int? = holeSkinResult.flatMap { r in
                        r.winningPlayerIndexes.isEmpty ? nil : r.awardedSkinCount
                    }
                    // Tied seats: comma-separated seat indices who tied — only set when carryover is on
                    let holeSkinTiedSeats: String? = holeSkinResult.flatMap { r in
                        guard r.carriedToNextHole, !r.tiedPlayerIndexes.isEmpty else { return nil }
                        return r.tiedPlayerIndexes.map(String.init).joined(separator: ",")
                    }
                    // Nassau net standing per player across ALL matches as of this hole.
                    // overallStatusByHole[h] is positive when team-1 leads; we flip sign for team-2 players.
                    let holeNassauStatus: String? = {
                        guard let ns = g.nassauState, ns.isEnabled else { return nil }
                        let allMatches = ns.oneVsOneMatches + ns.twoVsTwoMatches
                        guard !allMatches.isEmpty else { return nil }
                        var netByPlayer: [Int: Int] = [:]
                        for match in allMatches {
                            let statusAtHole = match.overallStatusByHole.prefix(backfillHole + 1).last ?? 0
                            for idx in match.team1PlayerIndexes { netByPlayer[idx, default: 0] += statusAtHole }
                            for idx in match.team2PlayerIndexes { netByPlayer[idx, default: 0] -= statusAtHole }
                        }
                        let parts = netByPlayer.sorted { $0.key < $1.key }.compactMap { (idx, net) -> String? in
                            guard let name = g.playerNames[safe: idx] else { return nil }
                            let first = name.components(separatedBy: " ").first ?? name
                            if net == 0 { return "\(first) AS" }
                            return net > 0 ? "\(first) +\(net)" : "\(first) \(net)"
                        }
                        return parts.isEmpty ? nil : parts.joined(separator: " · ")
                    }()

                    do {
                        try await SupabaseService.shared.submitWolfHole(
                            sessionId: sessionId,
                            hole: backfillHole + 1,
                            scores: holeScores,
                            wolfSlot: wolfSlot,
                            partnerSlot: partnerSlot,
                            wentAlone: wentAlone,
                            teamWon: teamWon,
                            payouts: holePayouts,
                            decision: decision,
                            hammerMultiplier: holeHammer,
                            pressed: pressLevel,
                            skinWinner: holeSkinWinner,
                            skinValue: holeSkinValue,
                            nassauStatus: holeNassauStatus,
                            skinCount: holeSkinCount,
                            skinTiedSeats: holeSkinTiedSeats,
                            mpSeats: mpSeats
                        )
                    } catch let pgError as PostgrestError {
                        print("ERROR submitWolfHole hole=\(backfillHole+1) Postgrest \(pgError.code ?? "") \(pgError.message)")
                    } catch {
                        print("ERROR submitWolfHole hole=\(backfillHole+1): \(error)")
                    }
                }
                // Publish match status for event summary after backfill
                if let creatorToken = g.liveCreatorToken, g.liveLinkedEventCode != nil {
                    let played = (0...hole).filter { g.holeCommitted[safe: $0] == true }.count
                    if g.resolvedGameType.isMatchPlay {
                        let status = g.isDualMatch
                            ? liveDualMatchStatusString(g: g, throughHole: hole)
                            : liveMatchStatusString(g: g, throughHole: hole)
                        do {
                            try await SupabaseService.shared.publishMatchStatus(
                                sessionId: sessionId,
                                creatorToken: creatorToken,
                                matchStatus: status,
                                holesPlayed: played
                            )
                        } catch {
                            print("ERROR publishMatchStatus: \(error)")
                        }
                    } else {
                        try? await SupabaseService.shared.publishMatchStatus(
                            sessionId: sessionId,
                            creatorToken: creatorToken,
                            matchStatus: "Not playing match play",
                            holesPlayed: 0
                        )
                    }
                }
            }
        }

        // 6) paint
        let seatsToPaint = min(MAX_PLAYERS, playerMoneyFields.count, payouts.count)
        for s in 0..<seatsToPaint {
            setMoneyField(playerMoneyFields[s], to: payouts[s])
        }

        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()

        // Tint score field green for scramble — persists until user edits again
        if GameManager.shared.currentGame?.tournamentGameType == "scramble",
           let field = scoreFields.sorted(by: { $0.tag < $1.tag }).first {
            UIView.animate(withDuration: 0.2) {
                field.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.3)
            }
        }

        // 7) debug
        if let g = GameManager.shared.currentGame {
            let seats = min(MAX_PLAYERS, g.scores.count, g.playerNames.count)

            let scorePart = (0..<seats).map { s -> String in
                let name = g.playerNames[s].isEmpty ? "P\(s + 1)" : g.playerNames[s]
                let sc = g.scores[s][hole].map(String.init) ?? "-"
                return "\(name):\(sc)"
            }.joined(separator: "  ")

            let payoutPart = payouts.prefix(seats)
                .map { String(format: "%+.1f", Double($0)) }
                .joined(separator: "  ")

            print("H\(hole + 1)  umbMuted=\(umbrellaMuted)  \(scorePart)  |  $ \(payoutPart)")
            print("Hole \(hole + 1) Stats:")
            print("FW:", g.fairwayHit.map { $0[hole] })
            print("GIR:", g.girHit.map { $0[hole] })
            print("PUTTS:", g.puttsPerHole.map { $0[hole] })
        }

        paintEverythingForCurrentHole()
        refreshTotalMoneyLabels()
        paintHammerUIForCurrentHole()

        // Auto-save to history on every hole commit (upsert — no duplicate entries)
        autoSaveToHistory()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            guard let game = GameManager.shared.currentGame else { return }
            if game.resolvedGameType == .tournament {
                let endHole  = (game.tournamentStartHole + 17) % STANDARD_HOLES
                let halfHole = (game.tournamentStartHole + 8)  % STANDARD_HOLES
                if hole == endHole {
                    self.presentTournamentSummary()
                } else if hole == halfHole && !self.hasPromptedFront9Submit {
                    self.hasPromptedFront9Submit = true
                    self.presentFront9Submit(game: game)
                }
                return  // suppress stats prompt for all tournament holes
            }
            guard !game.holeStatsPromptMuted else { return }
            self.presentStatsPrompt()
        }
    }

    private func presentTournamentSummary() {
        guard let g = GameManager.shared.currentGame else { return }
        let vc = TournamentSummaryViewController(game: g)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func presentFront9Submit(game: GameData) {
        let filledHoles = game.tournamentStartHole..<(game.tournamentStartHole + 9)
        let ac = UIAlertController(
            title: "Front 9 Complete",
            message: "Submit scorecard to the pro shop?",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Not Now", style: .cancel))
        ac.addAction(UIAlertAction(title: "Submit", style: .default) { [weak self] _ in
            self?.shareTournamentScorecard(game: game, filledHoles: filledHoles)
        })
        present(ac, animated: true)
    }

    private func shareTournamentScorecard(game: GameData, filledHoles: Range<Int>) {
        let image = TournamentScorecardRenderer(game: game, filledHoles: filledHoles).render()
        let av = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let pop = av.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(av, animated: true)
    }
 
    private func presentStatsPrompt() {
        guard !(GameManager.shared.currentGame?.holeStatsPromptMuted ?? false) else { return }
        let ac = UIAlertController(
            title: "Add Hole Stats?",
            message: "Track Fairway, GIR, and Putts for this hole.",
            preferredStyle: .alert
        )

        ac.addAction(UIAlertAction(title: "Add Stats", style: .default) { [weak self] _ in
            self?.openHoleStatsEntry()
        })

        ac.addAction(UIAlertAction(title: "Skip", style: .cancel))

        ac.addAction(UIAlertAction(title: "Don't Ask Again", style: .destructive) { _ in
            GameManager.shared.currentGame?.holeStatsPromptMuted = true
            GameManager.shared.saveCurrent()
        })

        present(ac, animated: true)
    }
    
    private func openHoleStatsEntry() {
        guard let game = GameManager.shared.currentGame else { return }

        let hole = max(0, min(game.totalHoles - 1, game.hole))

        let myName = (ProfileStore.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let seats = 0..<min(game.playerNames.count, game.playerActivated.count)

        guard let playerIndex = seats.first(where: { i in
            game.playerActivated[i] &&
            game.playerNames[i]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(myName) == .orderedSame
        }) else {
            print("❌ Hole stats: could not match ProfileStore.name to active player")
            print("ProfileStore.name =", myName)
            print("Players =", game.playerNames)
            return
        }

        let vc = HoleStatsEntryViewController()
        vc.modalPresentationStyle = .overFullScreen

        vc.hasExistingStats =
            game.fairwayHit[safe: playerIndex]?[safe: hole] != nil ||
            game.girHit[safe: playerIndex]?[safe: hole] != nil ||
            game.puttsPerHole[safe: playerIndex]?[safe: hole] != nil ||
            game.scores[safe: playerIndex]?[safe: hole] != nil

        vc.existingFairway = game.fairwayHit[safe: playerIndex]?[safe: hole] ?? nil
        vc.existingGIR = game.girHit[safe: playerIndex]?[safe: hole] ?? nil
        vc.existingPutts = game.puttsPerHole[safe: playerIndex]?[safe: hole] ?? nil
        vc.existingScore = game.scores[safe: playerIndex]?[safe: hole] ?? nil
        vc.par = game.parForHole(hole, player: playerIndex)

        vc.onSave = { fairwayHit, girHit, putts, score in
            GameManager.shared.update { g in
                g.normalize(holes: STANDARD_HOLES)

                if g.fairwayHit.count < WOLF_MAX_PLAYERS || g.fairwayHit.contains(where: { $0.count != STANDARD_HOLES }) {
                    g.fairwayHit = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
                }

                if g.girHit.count < WOLF_MAX_PLAYERS || g.girHit.contains(where: { $0.count != STANDARD_HOLES }) {
                    g.girHit = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
                }

                if g.puttsPerHole.count < WOLF_MAX_PLAYERS || g.puttsPerHole.contains(where: { $0.count != STANDARD_HOLES }) {
                    g.puttsPerHole = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
                }

                if g.scores.count < WOLF_MAX_PLAYERS || g.scores.contains(where: { $0.count != STANDARD_HOLES }) {
                    g.scores = Array(repeating: Array(repeating: nil, count: STANDARD_HOLES), count: WOLF_MAX_PLAYERS)
                }

                g.fairwayHit[playerIndex][hole] = fairwayHit
                g.girHit[playerIndex][hole] = girHit
                g.puttsPerHole[playerIndex][hole] = putts
                g.scores[playerIndex][hole] = score
            }

            GameManager.shared.saveCurrent()
            self.refreshForCurrentHole()

            // Remote Nassau correction — only when the device owner's score is being corrected.
            // Skip for Best Ball matches; their scores are submitted via BestBallSyncQueue.
            if let g = GameManager.shared.currentGame, let gross = score {
                if let ownerSlot = self.myPlayerIndex(in: g) {
                    if playerIndex == ownerSlot {
                        let matchIds: [String] = {
                            let ids = g.remoteMatchIds
                            if !ids.isEmpty { return ids }
                            return g.remoteMatchId.map { [$0] } ?? []
                        }()
                        if !matchIds.isEmpty {
                            let hc       = g.course.holeHandicaps[safe: hole] ?? (hole + 1)
                            let playerHc = g.hcPlayers[safe: playerIndex] ?? 0
                            let name     = g.playerNames[safe: playerIndex] ?? (ProfileStore.name ?? "")
                            Task {
                                for matchId in matchIds {
                                    guard shouldUseNassauSubmit(matchId: matchId,
                                                                bestBallTeamMap: g.remoteBestBallTeamMap) else { continue }
                                    let side: String?
                                    if let map = g.remoteNassauSideMap {
                                        side = map[matchId]
                                    } else {
                                        side = g.remoteNassauSide  // old save: same side for all matches
                                    }
                                    guard let side else {
                                        print("ERROR remote nassau correction skipped — side unknown for matchId \(matchId)")
                                        continue
                                    }
                                    do {
                                        try await SupabaseService.shared.submitRemoteNassauHole(
                                            matchId:    matchId,
                                            side:       side,
                                            hole:       hole + 1,
                                            grossScore: gross,
                                            handicap:   hc,
                                            playerHc:   playerHc,
                                            playerName: name
                                        )
                                    } catch {
                                        print("ERROR remote nassau correction write FAILED: \(error)")
                                    }
                                }
                            }
                        }
                    }
                    // else: correcting another player's score — silently skip Remote Nassau write
                } else {
                    print("ERROR remote nassau correction skipped — owner slot unknown")
                }
            }

            print("✅ Saved hole stats")
            print("Player:", playerIndex, "Hole:", hole + 1)
            print("FIR:", fairwayHit as Any, "GIR:", girHit as Any, "Putts:", putts as Any, "Score:", score as Any)
        }

        present(vc, animated: true)
    }
    private func refreshHoleValueLabel() {
        guard let g = GameManager.shared.currentGame else {
            gameDollarsField.text = "$0"
            return
        }

        let hole = g.hole
        guard hole >= 0, hole < g.gameHoleDollarsArray.count else {
            gameDollarsField.text = "$0"
            return
        }

        let value = g.gameHoleDollarsArray[hole]

        gameDollarsField.text = "$\(formatMoney(value))"
    }

    private func formatMoney(_ value: Double) -> String {
        if value == floor(value) {
            return String(Int(value))
        } else {
            return String(format: "%.2f", value)
        }
    }

    // MARK: - Live Summary Strip

    private func makeLiveSummaryStrip() -> UIView {
        let bg = UIView()
        bg.backgroundColor = UIColor.systemGray6
        bg.layer.cornerRadius = 8
        bg.translatesAutoresizingMaskIntoConstraints = false

        func makeLabel() -> UILabel {
            let l = UILabel()
            l.font = .systemFont(ofSize: 11, weight: .medium)
            l.textColor = .secondaryLabel
            l.textAlignment = .center
            l.adjustsFontSizeToFitWidth = true
            l.minimumScaleFactor = 0.7
            l.translatesAutoresizingMaskIntoConstraints = false
            return l
        }

        let wolfLbl  = makeLabel()
        let skinLbl  = makeLabel()
        let nassLbl  = makeLabel()

        let div1 = makeDivider()
        let div2 = makeDivider()

        let hStack = UIStackView(arrangedSubviews: [wolfLbl, div1, skinLbl, div2, nassLbl])
        hStack.axis = .horizontal
        hStack.spacing = 4
        hStack.alignment = .center
        hStack.distribution = .fill
        hStack.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(hStack)

        // Small attribution label: whose perspective these numbers reflect
        let nameLbl = UILabel()
        nameLbl.font = .systemFont(ofSize: 9, weight: .regular)
        nameLbl.textColor = UIColor.tertiaryLabel
        nameLbl.textAlignment = .center
        nameLbl.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(nameLbl)

        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: bg.topAnchor, constant: 3),
            hStack.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 6),
            hStack.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -6),
            div1.widthAnchor.constraint(equalToConstant: 1),
            div1.heightAnchor.constraint(equalToConstant: 14),
            div2.widthAnchor.constraint(equalToConstant: 1),
            div2.heightAnchor.constraint(equalToConstant: 14),
            wolfLbl.widthAnchor.constraint(equalTo: skinLbl.widthAnchor),
            nassLbl.widthAnchor.constraint(equalTo: skinLbl.widthAnchor),
            nameLbl.topAnchor.constraint(equalTo: hStack.bottomAnchor, constant: 1),
            nameLbl.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 4),
            nameLbl.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -4),
            nameLbl.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -2),
        ])

        liveSummaryWolfLabel  = wolfLbl
        liveSummarySkinsLabel = skinLbl
        liveSummaryNassauLabel = nassLbl
        liveSummaryPlayerLabel = nameLbl

        return bg
    }

    private func makeDivider() -> UIView {
        let v = UIView()
        v.backgroundColor = UIColor.separator
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func refreshLiveSummaryStrip() {
        guard let g = GameManager.shared.currentGame else { return }
        guard liveSummaryWolfLabel != nil else { return }

        // When in Pts mode and all 5 player slots are occupied by real players,
        // there's no table row for the team total — show it here instead.
        if showingStablefordPoints {
            let capacity = min(g.playerNames.count, g.playerActivated.count)
            let activeCount = (0..<capacity).filter {
                g.playerActivated[$0] &&
                !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count
            if activeCount >= MAX_PLAYERS {
                let hole     = max(0, min(g.totalHoles - 1, g.hole))
                let holePts  = GameManager.shared.teamHoleScore(hole: hole, game: g)
                let totalPts = GameManager.shared.runningTeamStablefordTotal(game: g, upThrough: g.hole)
                liveSummaryPlayerLabel?.text = "Team"
                liveSummaryWolfLabel?.text   = "Hole: \(holePts) pt\(holePts == 1 ? "" : "s")"
                liveSummarySkinsLabel?.text  = "Total: \(totalPts) pt\(totalPts == 1 ? "" : "s")"
                liveSummaryNassauLabel?.text = nil
                return
            }
        }

        // Wolf: scorekeeper's seat running net through committed holes
        let mySeat = myPlayerIndex(in: g) ?? 0

        // Match Play / Best Ball: show running match status instead of dollar amounts
        if g.resolvedGameType.isMatchPlay {
            let upThrough = min(g.hole, g.totalHoles - 1)
            var played = 0
            for h in 0...upThrough { if g.holeCommitted[safe: h] == true { played += 1 } }

            // Best Ball: accumulate team best-net-vs-par totals across committed holes
            if g.resolvedGameType == .bestBall {
                let activeSeats = (0..<MAX_PLAYERS).filter {
                    $0 < g.playerActivated.count && g.playerActivated[$0] &&
                    !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                let baseHC = activeSeats.map { g.hcPlayers[$0] }.min() ?? 0

                func bbPops(hcDelta: Int, si: Int) -> Int {
                    let d = max(0, hcDelta)
                    if d <= STANDARD_HOLES { return si <= d ? 1 : 0 }
                    return 1 + (si <= d - STANDARD_HOLES ? 1 : 0)
                }
                func teamBestBallToPar(_ team: [Int]) -> Int {
                    var total = 0
                    for h in 0...upThrough {
                        guard g.holeCommitted[safe: h] == true else { continue }
                        let courseH = h % STANDARD_HOLES
                        let par = g.courseParToPass[safe: courseH] ?? 4
                        let si  = max(1, g.courseHCToPass[safe: courseH] ?? STANDARD_HOLES)
                        let bestNet = team.map { seat -> Int in
                            let gross = (seat < g.scores.count && h < g.scores[seat].count)
                                ? (g.scores[seat][h] ?? 99) : 99
                            guard gross < 99 else { return 99 }
                            let rawDelta = g.hcPlayers[seat] - baseHC
                            let hcDelta  = g.isNineHoleMatch ? Int((Double(rawDelta) / 2.0).rounded()) : rawDelta
                            return gross - bbPops(hcDelta: hcDelta, si: si)
                        }.min() ?? 99
                        if bestNet < 99 { total += bestNet - par }
                    }
                    return total
                }
                func toParStr(_ v: Int) -> String { v == 0 ? "E" : v > 0 ? "+\(v)" : "\(v)" }

                let thruText = played > 0 ? "Thru \(played)" : "—"
                let a1 = (g.matchPlayTeamA ?? []).filter { activeSeats.contains($0) }
                let b1 = (g.matchPlayTeamB ?? []).filter { activeSeats.contains($0) }

                if g.isDualMatch {
                    let a2 = (g.matchPlayTeamA2 ?? []).filter { activeSeats.contains($0) }
                    let b2 = (g.matchPlayTeamB2 ?? []).filter { activeSeats.contains($0) }
                    liveSummaryPlayerLabel?.text = g.resolvedGameType.displayName
                    liveSummaryWolfLabel?.text   = "M1: \(toParStr(teamBestBallToPar(a1))) / \(toParStr(teamBestBallToPar(b1)))"
                    liveSummarySkinsLabel?.text  = "M2: \(toParStr(teamBestBallToPar(a2))) / \(toParStr(teamBestBallToPar(b2)))"
                    liveSummaryNassauLabel?.text = thruText
                } else {
                    let aTP = teamBestBallToPar(a1)
                    let bTP = teamBestBallToPar(b1)
                    let aName = a1.compactMap { g.playerNames[safe: $0]?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.first ?? "A"
                    let bName = b1.compactMap { g.playerNames[safe: $0]?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.first ?? "B"
                    let diff = aTP - bTP
                    let leadText = diff < 0 ? "\(aName) leads \(abs(diff))" : diff > 0 ? "\(bName) leads \(diff)" : "Even"
                    liveSummaryPlayerLabel?.text = g.resolvedGameType.displayName
                    liveSummaryWolfLabel?.text   = "\(aName): \(toParStr(aTP))"
                    liveSummarySkinsLabel?.text  = "\(bName): \(toParStr(bTP))"
                    liveSummaryNassauLabel?.text = "\(leadText) · \(thruText)"
                }
                return
            }

            func matchStatus(teamA: [Int], teamB: [Int]) -> String {
                let refSeat = teamA.first ?? 0
                var wins = 0, losses = 0
                for h in 0...upThrough {
                    guard g.holeCommitted[safe: h] == true else { continue }
                    let p = g.playerMoney[safe: refSeat]?[safe: h] ?? 0.0
                    if p > 0.001 { wins += 1 } else if p < -0.001 { losses += 1 }
                }
                let onA = teamA.contains(mySeat)
                let diff = onA ? (wins - losses) : (losses - wins)
                if diff == 0  { return "All Square" }
                if diff > 0   { return "\(diff) Up" }
                return "\(abs(diff)) Down"
            }

            let a1 = (g.matchPlayTeamA ?? []).filter { $0 < MAX_PLAYERS }
            let b1 = (g.matchPlayTeamB ?? []).filter { $0 < MAX_PLAYERS }

            if g.isDualMatch {
                let a2 = (g.matchPlayTeamA2 ?? []).filter { $0 < MAX_PLAYERS }
                let b2 = (g.matchPlayTeamB2 ?? []).filter { $0 < MAX_PLAYERS }
                let playerName = g.playerNames[safe: mySeat]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                liveSummaryPlayerLabel?.text = playerName.isEmpty ? g.resolvedGameType.displayName : playerName
                liveSummaryWolfLabel?.text   = "M1: \(matchStatus(teamA: a1, teamB: b1))"
                liveSummarySkinsLabel?.text  = "M2: \(matchStatus(teamA: a2, teamB: b2))"
                liveSummaryNassauLabel?.text = played > 0 ? "Thru \(played)" : "—"
            } else {
                let playerName = g.playerNames[safe: mySeat]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                liveSummaryPlayerLabel?.text = playerName.isEmpty ? g.resolvedGameType.displayName : playerName
                liveSummaryWolfLabel?.text   = g.resolvedGameType.displayName
                liveSummarySkinsLabel?.text  = matchStatus(teamA: a1, teamB: b1)
                liveSummaryNassauLabel?.text = played > 0 ? "Thru \(played)" : "—"
            }
            return
        }

        let current = max(0, min(g.totalHoles - 1, g.hole))
        let start   = max(0, min(g.totalHoles - 1, g.startHole ?? current))
        let holes   = start <= current
            ? Array(start...current)
            : Array(start..<g.totalHoles) + Array(0...current)
        let wolfNet = holes.reduce(0.0) { $0 + (g.playerMoney[safe: mySeat]?[safe: $1] ?? 0.0) }
        let wolfSign = wolfNet >= 0 ? "+" : ""
        liveSummaryWolfLabel?.text = "Wolf \(wolfSign)$\(formatMoney(wolfNet))"

        let playerName = g.playerNames[safe: mySeat]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        liveSummaryPlayerLabel?.text = playerName.isEmpty ? nil : playerName

        // Skins and Nassau: hidden for >5-player games where those side games are disabled.
        let activeSideGameCount = (0..<g.activePlayerLimit).filter {
            (g.playerActivated[safe: $0] ?? false) &&
            !(g.playerNames[safe: $0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        let sideGamesEnabled = activeSideGameCount <= MAX_PLAYERS

        if sideGamesEnabled, let ss = g.skinsState, ss.settings.isEnabled,
           mySeat < ss.moneyWonByPlayer.count {
            let money = ss.moneyWonByPlayer[mySeat]
            let sign  = money > 0 ? "+" : ""
            liveSummarySkinsLabel?.text = "Skins \(sign)$\(formatMoney(money))"
        } else {
            liveSummarySkinsLabel?.text = "Skins —"
        }

        if sideGamesEnabled, let ns = g.nassauState, ns.isEnabled {
            let allMatches = ns.oneVsOneMatches + ns.twoVsTwoMatches
            if let match = allMatches.first(where: {
                $0.team1PlayerIndexes.contains(mySeat) || $0.team2PlayerIndexes.contains(mySeat)
            }) {
                let fromMyPerspective = match.team2PlayerIndexes.contains(mySeat)
                    ? match.overallStatusByHole.map { -$0 }
                    : match.overallStatusByHole
                let txt = NassauEngine.runningStatusText(fromMyPerspective)
                liveSummaryNassauLabel?.text = "Nassau \(txt)"
            } else {
                liveSummaryNassauLabel?.text = "Nassau —"
            }
        } else {
            liveSummaryNassauLabel?.text = "Nassau —"
        }

        refreshTeamTeeUI()
    }

    // MARK: - Team Tee Game live UI

    @objc private func teamTeeTabChanged(_ seg: UISegmentedControl) {
        teamTeeTabIndex = seg.selectedSegmentIndex
        refreshTeamTeeUI()
        view.setNeedsLayout()  // recalculate bottomStackView frame for Team Tee rows
    }

    private func refreshTeamTeeUI() {
        guard let g = GameManager.shared.currentGame else { return }
        guard let ttSeg = teamTeeSeg else { return }   // elements not yet installed

        let enabled = g.teamTeeSettings?.isEnabled == true
        ttSeg.isHidden = !enabled
        teamTeePeek?.isHidden = true
        teamTeeContainer?.isHidden = true

        guard enabled else { return }

        let result = TeamTeeEngine.recalculate(gameData: g)
        let total  = result?.runningTotal ?? 0
        let thru   = result?.holesCompleted ?? 0
        let peekText = thru > 0 ? "Team Tee: \(total) thru \(thru)" : "Team Tee: no holes completed yet"

        if teamTeeTabIndex == 0 {
            // Individual tab — show peek strip
            teamTeePeek?.text = peekText
            teamTeePeek?.isHidden = false
        } else {
            // Team Game tab — show team player rows
            teamTeeContainer?.isHidden = false
            rebuildTeamTeeContainer(result: result, game: g)
        }
    }

    private func rebuildTeamTeeContainer(result: TeamTeeResult?, game g: GameData) {
        guard let container = teamTeeContainer else { return }
        container.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let lastResult = result?.lastCompletedResult
        let activeSeats = result?.seats ?? []

        for seat in activeSeats {
            let name = g.playerNames[safe: seat] ?? "P\(seat + 1)"
            let netTotal = result?.netTotal(for: seat) ?? 0
            let counted  = lastResult?.countedSeats.contains(seat) ?? false

            let dotStr  = counted ? "●" : "○"
            let dotLbl  = UILabel()
            dotLbl.text = dotStr
            dotLbl.font = .systemFont(ofSize: 14)
            dotLbl.textColor = counted ? .systemGreen : .tertiaryLabel
            dotLbl.widthAnchor.constraint(equalToConstant: 18).isActive = true

            let nameLbl = UILabel()
            nameLbl.text = name
            nameLbl.font = .systemFont(ofSize: 14, weight: .medium)
            nameLbl.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let grossTotal: Int = {
                guard seat < g.scores.count else { return 0 }
                return result?.holeResults.compactMap { $0 }.compactMap { hr -> Int? in
                    let mp = hr.holeIndex
                    return (mp < g.scores[seat].count) ? g.scores[seat][mp] : nil
                }.reduce(0, +) ?? 0
            }()
            let strokes = grossTotal - netTotal

            let netLbl = UILabel()
            netLbl.text = strokes > 0 ? "\(netTotal) (−\(strokes))" : "\(netTotal)"
            netLbl.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
            netLbl.textColor = .secondaryLabel
            netLbl.textAlignment = .right

            let row = UIStackView(arrangedSubviews: [dotLbl, nameLbl, netLbl])
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 6
            row.layoutMargins = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            row.isLayoutMarginsRelativeArrangement = true
            container.addArrangedSubview(row)
        }

        // Team total footer
        let totalValue = result?.runningTotal ?? 0
        let thru = result?.holesCompleted ?? 0
        let footerLbl = UILabel()
        footerLbl.text = thru > 0 ? "Team Net: \(totalValue)  ·  \(thru) holes" : "Team Net: —"
        footerLbl.font = .systemFont(ofSize: 12, weight: .semibold)
        footerLbl.textColor = .secondaryLabel
        footerLbl.textAlignment = .right
        footerLbl.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        container.addArrangedSubview(footerLbl)
    }

    @IBAction func statsTapped(_ sender: UIButton) {
        let vc = StatsContainerViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }
    private func maybePromptForHoleStats() {
        guard let game = GameManager.shared.currentGame,
              !game.holeStatsPromptMuted else { return }
        guard !hasPromptedForThisHole else { return }

        hasPromptedForThisHole = true

        let ac = UIAlertController(
            title: "Add Hole Stats?",
            message: "Track Fairway, GIR, and Putts for this hole.",
            preferredStyle: .alert
        )

        ac.addAction(UIAlertAction(title: "Skip", style: .cancel))

        ac.addAction(UIAlertAction(title: "Add Stats", style: .default) { [weak self] _ in
            self?.holeStatsTapped(UIButton())
        })

        ac.addAction(UIAlertAction(title: "Don't Ask Again", style: .destructive) { _ in
            GameManager.shared.currentGame?.holeStatsPromptMuted = true
            GameManager.shared.saveCurrent()
        })

        present(ac, animated: true)
    }
    @IBAction func statsButtonTapped(_ sender: UIButton) {
        let vc = StatsContainerViewController()
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }
    private func updateHoleUI() {
        guard let game = GameManager.shared.currentGame, (0..<game.totalHoles).contains(currentHole) else { return }

        let fields = scoreFields.sorted { $0.tag < $1.tag }
        let seats = min(MAX_PLAYERS, fields.count, game.scores.count)

        for player in 0..<seats {
            let val = game.scores[player][currentHole]
            fields[player].text = val.map(String.init) ?? ""
        }

        if fields.count > seats {
            for i in seats..<fields.count {
                fields[i].text = ""
            }
        }

        // Optional:
        // holePlayingLabel.text = "Hole \(currentHole + 1)"
        // parLabel.text = "Par \(game.course.pars[currentHole])"
    }
    private func paintReRoll(_ g: GameData, hole h: Int) {
        let rollOn   = g.rollApplied[safe: h]   ?? false
        let rerollOn = (g.rerollApplied[safe: h] ?? false) && rollOn

        styleButton(rerollPushed,
                    isOn: rerollOn,
                    enabled: rollOn,
                    onTitle: "Re-Roll On",
                    offTitle: "Re-Roll",
                    onColor: .label,
                    offColor: .systemOrange)
    }
    private func styleButton(_ b: UIButton,
                             isOn: Bool,
                             enabled: Bool = true,
                             onTitle: String, offTitle: String,
                             onColor: UIColor, offColor: UIColor) {
        b.isEnabled = enabled
        b.isSelected = isOn

        if var cfg = b.configuration {
            cfg.baseBackgroundColor = isOn ? onColor : offColor
            cfg.baseForegroundColor = .white
            cfg.title = isOn ? onTitle : offTitle
            b.configuration = cfg
        } else {
            let selectedBg = UIColor(white: 0.22, alpha: 1)
            b.setBackgroundImage(.pixel(of: isOn ? selectedBg : offColor), for: .normal)
            b.setBackgroundImage(.pixel(of: isOn ? selectedBg : offColor), for: .selected)
            b.setTitle(isOn ? onTitle : offTitle, for: .normal)
            b.setTitle(isOn ? onTitle : offTitle, for: .selected)
            b.setTitleColor(.white, for: .normal)
            b.setTitleColor(.white, for: .selected)
        }
        b.tintColor = .white
    }

    // MARK: - POPS (handicap strokes per hole)

    // 0, 1, 2 (3+ if delta ≥ 36...), standard allocation:
    // pops = floor(delta/18) + ((delta % STANDARD_HOLES) >= strokeIndex ? 1 : 0)
   
    
    func indexFor(hole: Int, player: Int) -> Int {
        return hole * MAX_PLAYERS + player   // 9 players per hole
    }

    
    private func paintEverythingForCurrentHole() {
        refreshHeaderForCurrentHole()          // ← paints Hole/Par/SI/$
        refreshPlayerNameLabels()
        refreshWolfButtons()
        refreshProxButtons()
        refreshScoreFieldsForCurrentHole()
        refreshMoneyFieldsForCurrentHole()
        if GameManager.shared.currentGame?.tournamentGameType == "scramble" {
            playerRowCardViews.dropFirst().forEach { $0.isHidden = true }
            wolfButtons.sorted { $0.tag < $1.tag }.dropFirst().forEach { $0.isHidden = true }
            proxButtons.sorted { $0.tag < $1.tag }.dropFirst().forEach { $0.isHidden = true }
        }
        applyInactiveSlotVisibility()
    }
    
    private func setMoneyField(_ field: UITextField, to value: Int) {
        field.text = "\(abs(value))"
        field.textColor = value < 0 ? .systemRed : .label
        field.backgroundColor = moneyBgColor(for: Double(value))
    }


    private func refreshMoneyFieldsForCurrentHole() {
        guard let g = GameManager.shared.currentGame else { return }
        let h = g.hole
        if g.tournamentGameType == "scramble" {
            let field = playerMoneyFields.sorted { $0.tag < $1.tag }.first
            if let gross = g.scores[safe: 0].flatMap({ $0[safe: h] }) ?? nil,
               let f = field {
                let par = g.courseParToPass[safe: h % STANDARD_HOLES] ?? 4
                let diff = gross - par
                f.text = diff == 0 ? "E" : (diff > 0 ? "+\(diff)" : "\(diff)")
                f.textColor = diff < 0
                    ? UIColor(red: 0.08, green: 0.58, blue: 0.15, alpha: 1)
                    : (diff > 0 ? .systemRed : .label)
                f.backgroundColor = .clear
            } else {
                field?.text = "-"
                field?.textColor = .secondaryLabel
                field?.backgroundColor = .clear
            }
            playerMoneyFields.dropFirst().forEach { $0.text = ""; $0.backgroundColor = .clear }
            return
        }
        if g.resolvedGameType == .tournament || g.tournamentGameType == "stableford" {
            if showingStablefordPoints {
                refreshTournamentHolePoints(g: g, hole: h)
            } else {
                let payouts = GameManager.shared.computeHolePayout(
                    hole: h, umbePressed: g.isUmbrella, modeOverride: .sixPointScotch)
                let order = displayOrder
                let slots = min(playerMoneyFields.count, MAX_PLAYERS)
                for s in 0..<slots {
                    let seat = order[safe: s] ?? s
                    let val = seat < payouts.count ? Int(payouts[seat].rounded()) : 0
                    let isActive = g.playerActivated[safe: seat] ?? true
                    setMoneyField(playerMoneyFields[s], to: val)
                    playerMoneyFields[s].isEnabled = isActive
                    playerMoneyFields[s].alpha = isActive ? 1.0 : 0.4
                    playerMoneyFields[s].tag = seat
                }
            }
            return
        }
        // Hybrid Wolf+Stableford: show Stableford hole points when Pts tab is active
        if g.tournamentStablefordEnabled == true && showingStablefordPoints {
            refreshTournamentHolePoints(g: g, hole: h)
            return
        }
        let order = displayOrder
        let maxMoneySlots = g.resolvedGameType.supportsSevenPlayers ? WOLF_MAX_PLAYERS : MAX_PLAYERS
        let slots = min(playerMoneyFields.count, maxMoneySlots)
        for s in 0..<slots {
            let seat = order[safe: s] ?? s
            let raw: Double = (seat < g.playerMoney.count && h < g.playerMoney[seat].count) ? g.playerMoney[seat][h] : 0.0
            let whole = Int(raw.rounded())
            let isActive = g.playerActivated[safe: seat] ?? true
            setMoneyField(playerMoneyFields[s], to: whole)
            playerMoneyFields[s].isEnabled = isActive
            playerMoneyFields[s].alpha = isActive ? 1.0 : 0.4
            playerMoneyFields[s].tag = seat
        }
    }

    // Returns true when a 5th player is active in a Stableford round,
    // in which case slot 4 shows their individual score instead of the team total.
    // Handles both standalone Stableford (tournamentGameType nil) and connected Tee Games ("stableford").
    /// Slot index that should display the Stableford team-aggregate row, or nil when
    /// all slots are occupied by real players or the context isn't Stableford.
    /// Pure Stableford tournaments always expose the team slot; hybrid Wolf+Stableford
    /// tournaments expose it only when the Pts tab is active.
    private func stablefordTeamSlotIndex(for g: GameData) -> Int? {
        let isPureStableford = g.resolvedGameType == .tournament
        let isHybridPts = g.tournamentStablefordEnabled == true && showingStablefordPoints
        guard isPureStableford || isHybridPts else { return nil }
        let capacity = min(g.playerNames.count, g.playerActivated.count)
        let activeCount = (0..<capacity).filter {
            g.playerActivated[$0] &&
            !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        return activeCount < MAX_PLAYERS ? activeCount : nil
    }

    private func refreshTournamentHolePoints(g: GameData, hole: Int) {
        let order = displayOrder
        let capacity = min(g.playerNames.count, g.playerActivated.count)
        let activeCount = (0..<capacity).filter {
            g.playerActivated[$0] &&
            !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        let playerSlots = min(activeCount, playerMoneyFields.count, MAX_PLAYERS)
        for s in 0..<playerSlots {
            let seat    = order[safe: s] ?? s
            let hc      = g.hcPlayers[safe: seat] ?? 0
            let courseH = g.courseHoleIndex(for: hole)
            let par     = g.parForHole(courseH, player: seat)
            let si      = g.hcForHole(courseH, player: seat)
            let gross   = (seat < g.scores.count) ? g.scores[seat][hole] : nil
            let pts = GameManager.shared.stablefordPoints(
                grossScore: gross, par: par, playerHC: hc, strokeIndex: si,
                baseline: g.stablefordBaseline,
                mode: g.stablefordMode, modifiedTable: g.modifiedStablefordTable
            ) ?? 0
            setMoneyField(playerMoneyFields[s], to: pts)
            playerMoneyFields[s].tag = seat
            playerMoneyFields[s].isUserInteractionEnabled = true
        }
        // Team row appended immediately after all real players (if space remains)
        let teamSlot = playerSlots
        if teamSlot < playerMoneyFields.count {
            let teamPts = GameManager.shared.teamHoleScore(hole: hole, game: g)
            setMoneyField(playerMoneyFields[teamSlot], to: teamPts)
            playerMoneyFields[teamSlot].isUserInteractionEnabled = false
        }
        // Clear any extra slots beyond the team row (clamp start so lowerBound <= upperBound)
        let clearEnd = min(playerMoneyFields.count, MAX_PLAYERS)
        for s in min(teamSlot + 1, clearEnd)..<clearEnd {
            setMoneyField(playerMoneyFields[s], to: 0)
            playerMoneyFields[s].isUserInteractionEnabled = false
        }
    }

    private func refreshTournamentTotalPoints(g: GameData) {
        let order = displayOrder
        let capacity = min(g.playerNames.count, g.playerActivated.count)
        let activeCount = (0..<capacity).filter {
            g.playerActivated[$0] &&
            !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        let playerSlots = min(activeCount, totalMoneyLabels.count, MAX_PLAYERS)
        for i in 0..<playerSlots {
            let seat = order[safe: i] ?? i
            let pts = GameManager.shared.totalStablefordPoints(playerIndex: seat, game: g, upThrough: g.hole)
            setTotalMoneyLabel(totalMoneyLabels[i], Double(pts))
        }
        // Team total appended immediately after all real players (if space remains)
        let teamSlot = playerSlots
        if teamSlot < totalMoneyLabels.count {
            let teamTotal = GameManager.shared.runningTeamStablefordTotal(game: g, upThrough: g.hole)
            setTotalMoneyLabel(totalMoneyLabels[teamSlot], Double(teamTotal))
        }
        // Clear any extra slots beyond the team row (clamp start so lowerBound <= upperBound)
        let clearEnd = min(totalMoneyLabels.count, MAX_PLAYERS)
        for i in min(teamSlot + 1, clearEnd)..<clearEnd {
            setTotalMoneyLabel(totalMoneyLabels[i], 0)
        }
    }


    @objc private func scoreChanged(_ sender: UITextField) {
        sender.backgroundColor = .secondarySystemBackground
        let seat = sender.tag
        let val = Int(sender.text ?? "")          // nil if blank or non-numeric

        GameManager.shared.update { g in
            guard (0..<GameData.capacity).contains(seat),
                  (0..<GameData.holes).contains(g.hole) else { return }
            g.setScoreForCurrentHole(player: seat, val)
        }
        // Optional: if you show totals or derived UI, repaint here
        // refreshForCurrentHole()
    }

    private func paintBetButtons(_ g: GameData, hole h: Int) {
        let rollOn      = g.rollApplied[safe: h]   ?? false
        let rerollOn    = (g.rerollApplied[safe: h] ?? false) && rollOn
        let aloneOn     = g.aloneApplied[safe: h]  ?? false
        let reversedOn  = g.holeReversed[safe: h]  ?? false
        let pressLevel  = g.pressLevel[safe: h] ?? 0

        rollPushed.isSelected    = rollOn
        rerollPushed.isSelected  = rerollOn
        rerollPushed.isEnabled   = rollOn
        alonePushed.isSelected   = aloneOn
        reversePushed?.isSelected = reversedOn

        paintPressStepperView(pressLevel: pressLevel)
    }

    private func paintPressStepperView(pressLevel: Int) {
        guard let container = pressStepperContainer,
              let levelLabel = pressLevelLabel,
              let minusBtn = pressMinusButton else { return }

        let g = GameManager.shared.currentGame
        let pressStyle = g?.pressStyle ?? .additive
        let multiplierText: String
        if pressLevel == 0 {
            multiplierText = "–"
        } else if pressStyle == .additive {
            multiplierText = "\(pressLevel + 1)×"
        } else {
            multiplierText = "\(1 << pressLevel)×"
        }
        levelLabel.text    = multiplierText
        minusBtn.isEnabled = pressLevel > 0

        let bg: UIColor   = pressLevel == 0 ? .systemOrange : .black
        let fg: UIColor   = .white
        let minusFG       = pressLevel == 0 ? UIColor.white.withAlphaComponent(0.4) : .white

        let isTournament = g?.tournamentCode != nil
        let isMatchPlay  = g.map { $0.resolvedGameType.isMatchPlay } ?? false
        let onBack9      = (g?.hole ?? 0) >= 9
        let plusFG: UIColor = fg

        container.backgroundColor  = bg
        pressTitleLabel?.textColor = fg
        levelLabel.textColor       = fg
        minusBtn.tintColor         = minusFG
        pressPlusButton?.tintColor = plusFG

        // Pulse the + button on the back 9 when no press is active yet.
        let shouldPulse = !isTournament && !isMatchPlay && onBack9 && pressLevel == 0
        if let plusBtn = pressPlusButton {
            let key = "pressPlus.pulse"
            if shouldPulse && plusBtn.layer.animation(forKey: key) == nil {
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 1.0
                pulse.toValue   = 0.25
                pulse.duration  = 0.7
                pulse.autoreverses  = true
                pulse.repeatCount   = .infinity
                pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                plusBtn.layer.add(pulse, forKey: key)
            } else if !shouldPulse {
                plusBtn.layer.removeAnimation(forKey: key)
            }
        }
    }
    private func showFirstGameTipIfNeeded() {
        let key = "onboarding_first_game_v2"
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: key) { return }

        let ac = UIAlertController(
            title: "Ready to Score",
            message: """
Activate the golfers for this round in Player Setup, then set your stake and game type in Game Settings.

When scoring: set Prox if needed, choose the Wolf player, then tap Update Scores after each hole.
""",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Got It", style: .default) { _ in
            defaults.set(true, forKey: key)
        })
        ac.addAction(UIAlertAction(title: "Don’t Show Again", style: .destructive) { _ in
            defaults.set(true, forKey: key)
        })
        present(ac, animated: true)
    }

    // MARK: - New-day detection

    private func startNewDayPollingIfNeeded() {
        guard GameManager.shared.currentGame?.tournamentCode != nil else { return }
        newDayAlertShown = false
        newDayPollTimer?.invalidate()
        newDayPollTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkForTournamentDayAdvance()
        }
        // Check immediately as well
        checkForTournamentDayAdvance()
    }

    private func checkForTournamentDayAdvance() {
        guard !newDayAlertShown,
              let g = GameManager.shared.currentGame,
              let code = g.tournamentCode else { return }
        let knownDay = g.tournamentDay ?? 1
        let isOrganizer = g.tournamentIsOrganizer == true
        Task { [weak self] in
            guard let self,
                  let record = try? await SupabaseService.shared.fetchTournament(code: code) else { return }

            // Sync course for non-organizer groups whose course doesn't match the tournament's.
            if !isOrganizer,
               let courseName = record.courseName,
               let profile = CourseLibrary.shared.courses.first(where: {
                   $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                       .caseInsensitiveCompare(courseName.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
               }) {
                let currentCourseName = GameManager.shared.currentGame?.course.name ?? ""
                if currentCourseName.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(profile.name.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame {
                    GameManager.shared.update { g in
                        g.course = Course(id: profile.id, name: profile.name,
                                          pars: Array(profile.pars.prefix(STANDARD_HOLES)),
                                          holeHandicaps: Array(profile.hcs.prefix(STANDARD_HOLES)),
                                          teeSets: profile.teeSets ?? [])
                        let setCount = g.course.teeSets.count
                        for i in g.playerTeeSetIndex.indices where g.playerTeeSetIndex[i] > setCount {
                            g.playerTeeSetIndex[i] = 0
                        }
                        // Fix gameType for old-build groups that joined before it was persisted.
                        if g.tournamentGameType == "stableford" && g.gameType != .tournament {
                            g.gameType = .tournament
                        }
                    }
                    await MainActor.run { self.paintEverythingForCurrentHole() }
                }
            }

            // Check for day advance.
            guard let liveDay = record.currentDay, liveDay > knownDay else { return }
            await MainActor.run {
                guard !self.newDayAlertShown, self.presentedViewController == nil else { return }
                self.newDayAlertShown = true
                self.newDayPollTimer?.invalidate()
                self.newDayPollTimer = nil
                GameManager.shared.update { g in g.tournamentDay = liveDay }
                UserDefaults.standard.set(liveDay, forKey: "lastTournamentDay_\(code)")
                let ac = UIAlertController(
                    title: "Day \(liveDay) is Ready",
                    message: "The organizer has advanced to Day \(liveDay). Tap below to set up your group.",
                    preferredStyle: .alert
                )
                ac.addAction(UIAlertAction(title: "Set Up Group", style: .default) { [weak self] _ in
                    self?.dismiss(animated: true) {
                        NotificationCenter.default.post(name: .reloadUI, object: nil)
                    }
                })
                ac.addAction(UIAlertAction(title: "Later", style: .cancel))
                self.present(ac, animated: true)
            }
        }
    }

    @objc private func liveWolfTapped() {
        guard let g = GameManager.shared.currentGame else { return }
        let activeCount = (0..<g.activePlayerLimit).filter {
            (g.playerActivated[safe: $0] ?? false) &&
            !(g.playerNames[safe: $0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        if !g.resolvedGameType.supportsSevenPlayers && activeCount > MAX_PLAYERS {
            let ac = UIAlertController(
                title: "Go Live",
                message: "Live sessions support up to 5 players. You currently have \(activeCount) active players.",
                preferredStyle: .alert
            )
            ac.addAction(UIAlertAction(title: "OK", style: .default))
            present(ac, animated: true)
            return
        }
        if g.liveSessionId != nil {
            WolfActions.presentGoLive(from: self)
        } else {
            WolfActions.presentGoLiveOptions(from: self)
        }
    }

    @objc private func joinTapped() {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        let ud = UserDefaults.standard
        if let lastCode = ud.string(forKey: "lastTournamentCode"),
           GameManager.shared.currentGame?.tournamentCode == nil {
            let lastName = ud.string(forKey: "lastTournamentName") ?? lastCode
            sheet.addAction(UIAlertAction(
                title: "Rejoin \(lastName)\nCode: \(lastCode)",
                style: .default) { [weak self] _ in self?.attachToTournament(code: lastCode) })
        }
        sheet.addAction(UIAlertAction(
            title: "Tournament\nLink this round to a tournament leaderboard",
            style: .default) { [weak self] _ in self?.showTournamentJoinPrompt() })
        sheet.addAction(UIAlertAction(
            title: "Leaderboard (as scorer)\nGo Live and appear on an organizer's board",
            style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.presentGoLive(from: self)
        })
        sheet.addAction(UIAlertAction(
            title: "Watch a Group or Event Board\nView a group or event board in real time",
            style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.presentWatchLive(from: self)
        })
        let nassauAction = UIAlertAction(
            title: "Remote Match\nImport an invite to join a remote match",
            style: .default) { [weak self] _ in
            guard let self else { return }
            WolfActions.joinRemoteMatch(from: self)
        }
        nassauAction.setValue(UIColor(red: 0.10, green: 0.33, blue: 0.18, alpha: 1.0), forKey: "titleTextColor")
        sheet.addAction(nassauAction)
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    private func showTournamentJoinPrompt() {
        let ac = UIAlertController(
            title: "Join Tournament",
            message: "Enter the tournament code to link this round.",
            preferredStyle: .alert
        )
        ac.addTextField { tf in
            tf.placeholder = "Tournament code"
            tf.autocapitalizationType = .allCharacters
            tf.autocorrectionType = .no
            tf.returnKeyType = .done
        }
        ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ac.addAction(UIAlertAction(title: "Join", style: .default) { [weak self] _ in
            guard let self,
                  let raw = ac.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return }
            self.attachToTournament(code: raw.uppercased())
        })
        present(ac, animated: true)
    }

    private func attachToTournament(code: String) {
        if let existing = GameManager.shared.currentGame?.tournamentCode,
           !existing.isEmpty, existing != code {
            let warn = UIAlertController(
                title: "Replace Tournament?",
                message: "This round is already linked to \(existing). Replace it with \(code)?",
                preferredStyle: .alert
            )
            warn.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            warn.addAction(UIAlertAction(title: "Replace", style: .destructive) { [weak self] _ in
                self?.performTournamentAttach(code: code)
            })
            present(warn, animated: true)
            return
        }
        performTournamentAttach(code: code)
    }

    private func performTournamentAttach(code: String) {
        Task {
            do {
                let record = try await SupabaseService.shared.fetchTournament(code: code)
                await MainActor.run { self.confirmAndAttach(record: record) }
            } catch {
                await MainActor.run {
                    let ac = UIAlertController(
                        title: "Tournament Not Found",
                        message: "No tournament with code \"\(code)\" was found. Check the code and try again.",
                        preferredStyle: .alert
                    )
                    ac.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(ac, animated: true)
                }
            }
        }
    }

    private func gameTypeFor(record: TournamentRecord) -> GameType? {
        switch record.gameType {
        case "stableford": return .tournament
        case "wolf":
            switch record.wolfVariant {
            case "2pt":       return .wolf
            case "lowball":   return .wolfLowBall
            case "matchplay": return .matchPlay
            default:          return .sixPointScotch
            }
        default: return nil
        }
    }

    private func confirmAndAttach(record: TournamentRecord) {
        let typeName = gameTypeFor(record: record)?.displayName ?? record.gameType.capitalized
        let hasCommitted = GameManager.shared.currentGame?.holeCommitted.contains(true) == true

        if let conflict = GameManager.checkTournamentAttachConflict(record: record) {
            let ac = UIAlertController(
                title: "Different Tournament",
                message: "Your round at \(conflict.currentCourseName) doesn't match this tournament (\(conflict.description)). Start a new round? Your current round will be saved to Restore.",
                preferredStyle: .alert
            )
            ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            ac.addAction(UIAlertAction(title: "Start New Round", style: .default) { [weak self] _ in
                ResetSnapshotStore.shared.saveFromCurrentGame()
                GameManager.shared.startNewGame()
                self?.applyTournamentAttach(record: record)
            })
            present(ac, animated: true)
        } else {
            let message = hasCommitted
                ? "\(typeName) tournament. Your current players and scores will be kept."
                : "\(typeName) tournament. Your players will be carried over."
            let ac = UIAlertController(title: "Join \"\(record.name)\"?", message: message, preferredStyle: .alert)
            ac.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            ac.addAction(UIAlertAction(title: "Join", style: .default) { [weak self] _ in
                self?.applyTournamentAttach(record: record)
            })
            present(ac, animated: true)
        }
    }

    private func applyTournamentAttach(record: TournamentRecord) {
        GameManager.applyTournamentJoin(record: record)
        if GameManager.shared.currentGame?.resolvedGameType != .tournament {
            GameManager.shared.seedScoresWithParsForActivePlayers()
        }
        applyGameTypeUI()
        paintEverythingForCurrentHole()
        applyTournamentAttachPostJoin(record: record)
    }

    private func applyTournamentAttachPostJoin(record: TournamentRecord) {
        if record.gameType == "scramble" {
            // Snapshot active player names now — they drive the roster's player list on the
            // leaderboard. The leaderboard reads these from the roster's group_code field
            // (pipe-separated), populated by findOrCreateScrambleTeam. Without this step
            // only the team name (seat 0) would appear as a group of 1 in the leaderboard.
            let activePlayers = activePlayerNamesForTournament()
            let ac = UIAlertController(
                title: "Team Name",
                message: "Enter your team name for this Scramble tournament.",
                preferredStyle: .alert
            )
            ac.addTextField { tf in
                tf.placeholder = "e.g. Team Alpha"
                tf.autocapitalizationType = .words
                tf.autocorrectionType = .no
                tf.returnKeyType = .next
            }
            ac.addTextField { tf in
                tf.placeholder = "Starting hole (1–18)"
                tf.keyboardType = .numberPad
                tf.returnKeyType = .done
            }
            ac.addAction(UIAlertAction(title: "Skip", style: .cancel) { [weak self] _ in
                self?.showTournamentJoinedToast(name: record.name)
            })
            ac.addAction(UIAlertAction(title: "Register", style: .default) { [weak self] _ in
                guard let self else { return }
                let teamName = (ac.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !teamName.isEmpty else { self.showTournamentJoinedToast(name: record.name); return }
                let holeInput = Int(ac.textFields?[1].text ?? "") ?? 1
                let holeIndex = max(0, min(17, holeInput - 1))
                GameManager.shared.update { g in
                    g.hole = holeIndex
                    g.startHole = holeIndex
                }
                self.currentHole = holeIndex
                self.paintEverythingForCurrentHole()
                self.registerScrambleTeamAndFinish(
                    tournamentCode: record.code, teamName: teamName,
                    playerNames: activePlayers, tournamentName: record.name)
            })
            present(ac, animated: true)
        } else {
            showTournamentJoinedToast(name: record.name)
        }
    }

    // Returns the names of all currently active players in seat order — the same
    // set that drives the visible (non-greyed) scoring rows.
    private func activePlayerNamesForTournament() -> [String] {
        guard let g = GameManager.shared.currentGame else { return [] }
        return (0..<min(MAX_PLAYERS, g.playerActivated.count)).compactMap { seat -> String? in
            guard g.playerActivated[seat] else { return nil }
            let n = g.playerNames[safe: seat] ?? ""
            return n.isEmpty ? nil : n
        }
    }

    private func registerScrambleTeamAndFinish(tournamentCode: String, teamName: String,
                                                playerNames: [String], tournamentName: String) {
        Task {
            do {
                _ = try await SupabaseService.shared.findOrCreateScrambleTeam(
                    tournamentCode: tournamentCode, teamName: teamName, playerNames: playerNames)
                await MainActor.run {
                    GameManager.shared.update { g in
                        g.scrambleTeamName = teamName
                        g.playerNames[0]   = teamName
                    }
                    GameManager.shared.saveCurrent()
                    self.showTournamentJoinedToast(name: tournamentName)
                }
            } catch {
                await MainActor.run {
                    let ac = UIAlertController(
                        title: "Registration Failed",
                        message: "Couldn't register your team. You can continue — the team name will be set on your first score submission.",
                        preferredStyle: .alert
                    )
                    ac.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(ac, animated: true)
                }
            }
        }
    }

    private func showTournamentJoinedToast(name: String) {
        let toast = UIAlertController(
            title: "Joined!",
            message: "This round is now linked to \"\(name)\".",
            preferredStyle: .alert
        )
        toast.addAction(UIAlertAction(title: "OK", style: .default))
        present(toast, animated: true)
    }

    @objc private func moneyChanged(_ sender: UITextField) {
        let seat = sender.tag
        let amount = Double(sender.text ?? "") ?? 0.0
        GameManager.shared.update { g in
            g.setMoneyForCurrentHole(player: seat, amount: amount)
        }
    }


    private func setMoneyField(_ field: UITextField?, to value: Double) {
        guard let f = field else { return }
        let whole = Int(abs(value).rounded())
        f.text = integer0.string(from: NSNumber(value: whole)) ?? "\(whole)"
        f.textColor = value < 0 ? .systemRed : .label
    }
    private func setupToggleButton(_ b: UIButton?,
                                   onColor: UIColor,
                                   offColor: UIColor,
                                   onTitle: String,
                                   offTitle: String) {
        guard let b = b else { return }
        b.configuration = nil
        // Use a fixed dark charcoal for the "selected" state so white text is legible in both
        // light and dark mode. UIImage.pixel() renders a static bitmap — .label would be
        // black in light mode but the text (.systemBackground) becomes black in dark mode too.
        let selectedBg = UIColor(white: 0.22, alpha: 1)
        b.setBackgroundImage(.pixel(of: selectedBg), for: .selected)
        b.setBackgroundImage(.pixel(of: offColor),   for: .normal)
        b.setTitle(onTitle,  for: .selected)
        b.setTitle(offTitle, for: .normal)
        b.setTitleColor(.white, for: .normal)
        b.setTitleColor(.white, for: .selected)
        b.layer.cornerRadius = 10
        b.clipsToBounds = true
    }
    // MARK: - Unified bottom-controls layout
    // Called every viewDidLayoutSubviews pass. Creates steppers on first call, repositions everything every call.
    private func layoutBottomControls() {
        guard let sup = pressedPushed2.superview, pressedPushed2.frame != .zero else { return }

        let hInset:  CGFloat = 8
        let leading: CGFloat = sup.safeAreaInsets.left + hInset
        let totalW:  CGFloat = sup.bounds.width - leading - sup.safeAreaInsets.right - hInset
        let row1Y    = pressedPushed2.frame.minY

        // Separator line between score area and button controls
        if bottomSeparator == nil {
            let sep = UIView()
            sep.backgroundColor = .separator
            sup.addSubview(sep)
            bottomSeparator = sep
        }
        let sepH: CGFloat = 1.0 / UIScreen.main.scale
        bottomSeparator?.frame = CGRect(x: 0, y: row1Y - 6, width: sup.bounds.width, height: sepH)

        if bottomStackView == nil {
            let vStack = UIStackView()
            vStack.axis         = .vertical
            vStack.spacing      = 8
            vStack.distribution = .fill
            vStack.alignment    = .fill
            sup.addSubview(vStack)
            bottomStackView = vStack

            // ── Row 1: Alone | Re-Roll | Roll | ↺ ───────────────────────────
            let revBtn = UIButton()
            setupToggleButton(revBtn, onColor: .label, offColor: .systemOrange,
                              onTitle: "↺ On", offTitle: "↺")
            revBtn.addTarget(self, action: #selector(reversePushedTapped(_:)), for: .touchUpInside)
            reversePushed = revBtn
            let _revHole = max(0, min((GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES) - 1, GameManager.shared.currentGame?.hole ?? 0))
            revBtn.isSelected = GameManager.shared.currentGame?.holeReversed[safe: _revHole] ?? false
            let row1 = UIStackView(arrangedSubviews: [alonePushed, rerollPushed, rollPushed, revBtn])
            row1.axis = .horizontal; row1.spacing = 6; row1.distribution = .fillEqually
            row1.heightAnchor.constraint(equalToConstant: 44).isActive = true
            vStack.addArrangedSubview(row1)
            bottomRow1 = row1

            // ── Row 2: Press | Hammer side by side ───────────────────────────
            let (pc, ptlbl, plbl, pminus, pplus) = makeStepperView(
                title: "Press",
                minusAction: #selector(pressStepperMinusTapped),
                plusAction:  #selector(pressStepperPlusTapped)
            )
            pressStepperContainer = pc; pressTitleLabel = ptlbl; pressLevelLabel = plbl
            pressMinusButton = pminus; pressPlusButton = pplus
            ptlbl.text = "PERSISTENT PRESS"
            ptlbl.font = UIFont.systemFont(ofSize: 14, weight: .heavy)
            ptlbl.adjustsFontSizeToFitWidth = true
            ptlbl.minimumScaleFactor = 0.7
            addHelp(to: pc, title: "Press", message: "__press__") // message built dynamically in handleHelpLongPress
            let _initHole = max(0, min((GameManager.shared.currentGame?.totalHoles ?? STANDARD_HOLES) - 1, GameManager.shared.currentGame?.hole ?? 0))
            let _initPressLevel = GameManager.shared.currentGame?.pressLevel[safe: _initHole] ?? 0
            paintPressStepperView(pressLevel: _initPressLevel)
            pressedPushed2.isHidden = true

            let (hc, htlbl, hlbl, hminus, hplus) = makeStepperView(
                title: "Hammer / Dice Roll",
                minusAction: #selector(hammerStepperMinusTapped),
                plusAction:  #selector(hammerStepperPlusTapped)
            )
            hammerStepperContainer = hc; hammerTitleLabel = htlbl; hammerLevelLabel = hlbl
            hammerMinusButton = hminus; hammerPlusButton = hplus
            htlbl.text = "HAMMER / DICE ROLL"
            htlbl.font = UIFont.systemFont(ofSize: 12, weight: .heavy)
            htlbl.adjustsFontSizeToFitWidth = true
            htlbl.minimumScaleFactor = 0.75
            addHelp(to: hc, title: "Hammer", message: "__hammer__") // message built dynamically in handleHelpLongPress
            paintHammerUIForCurrentHole()
            hammerButton.isHidden = true; rejectHammerButton.isHidden = true

            let row2 = UIStackView(arrangedSubviews: [pc, hc])
            row2.axis = .horizontal; row2.spacing = 6; row2.distribution = .fillEqually
            row2.heightAnchor.constraint(equalToConstant: 48).isActive = true
            vStack.addArrangedSubview(row2)
            bottomRow2 = row2

            // ── Row 3: Live summary strip (Wolf · Skins · Nassau) ────────────
            let strip = makeLiveSummaryStrip()
            strip.heightAnchor.constraint(equalToConstant: 40).isActive = true
            vStack.addArrangedSubview(strip)
            liveSummaryStrip = strip
            strip.isHidden = true  // temporarily hidden

            // ── Row 3.5: Team Tee Game — segmented control + peek + player rows ─
            let ttSeg = UISegmentedControl(items: ["Individual", "Team Game"])
            ttSeg.selectedSegmentIndex = 0
            ttSeg.addTarget(self, action: #selector(teamTeeTabChanged(_:)), for: .valueChanged)
            ttSeg.isHidden = true
            vStack.addArrangedSubview(ttSeg)
            teamTeeSeg = ttSeg

            let peekLbl = UILabel()
            peekLbl.font = .systemFont(ofSize: 12)
            peekLbl.textColor = .secondaryLabel
            peekLbl.textAlignment = .center
            peekLbl.isHidden = true
            vStack.addArrangedSubview(peekLbl)
            teamTeePeek = peekLbl

            let ttContainer = UIStackView()
            ttContainer.axis = .vertical
            ttContainer.spacing = 2
            ttContainer.isHidden = true
            vStack.addArrangedSubview(ttContainer)
            teamTeeContainer = ttContainer

            // ── Row 4: Update Scores (full width) ────────────────────────────
            var usCfg = UIButton.Configuration.filled()
            usCfg.title = "Update Scores"
            usCfg.baseBackgroundColor = UIColor(red: 0.10, green: 0.33, blue: 0.18, alpha: 1.0)
            usCfg.baseForegroundColor = .white
            usCfg.cornerStyle = .medium
            usCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
                var a = attrs; a.font = UIFont.systemFont(ofSize: 17, weight: .semibold); return a
            }
            UpdateScores.backgroundColor = .clear
            UpdateScores.configuration = usCfg
            UpdateScores.heightAnchor.constraint(equalToConstant: 40).isActive = true
            vStack.addArrangedSubview(UpdateScores)

            // ── Row 5: Game Results (gold) | stepper | $2.00 ─────────────────
            minusPointDollars.isHidden = true
            plusPointDollars.isHidden  = true

            let stepper = UIStepper()
            stepper.minimumValue = 1
            stepper.maximumValue = 100
            stepper.stepValue    = 1
            stepper.value        = 2.0
            stepper.addTarget(self, action: #selector(dollarStepperChanged(_:)), for: .valueChanged)
            dollarStepper = stepper

            var grCfg = UIButton.Configuration.plain()
            grCfg.background.backgroundColor = UIColor(red: 0.910, green: 0.851, blue: 0.541, alpha: 1) // #E8D98A
            grCfg.background.cornerRadius = 8
            grCfg.baseForegroundColor = UIColor(red: 0.165, green: 0.133, blue: 0, alpha: 1) // #2A2200
            grCfg.title = "Game Results"
            grCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 11),
                    maximumPointSize: 15,
                    compatibleWith: self?.traitCollection)
                return a
            }
            gameResultsButton.backgroundColor = .clear
            gameResultsButton.configuration = grCfg
            gameResultsButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
            gameResultsButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            capButtonDynamicType(gameResultsButton)
            gameDollarsField.maximumContentSizeCategory = .accessibilityMedium
            gameDollarsField.adjustsFontSizeToFitWidth = true
            gameDollarsField.minimumScaleFactor = 0.6
            gameDollarsField.widthAnchor.constraint(equalToConstant: 80).isActive = true
            let row5 = UIStackView(arrangedSubviews: [gameResultsButton, stepper, gameDollarsField])
            row5.axis = .horizontal; row5.spacing = 8; row5.distribution = .fill
            row5.alignment = .center
            row5.heightAnchor.constraint(equalToConstant: 40).isActive = true
            vStack.addArrangedSubview(row5)

            // ── Row 6: Hole Stats | Text ──────────────────────────────────────
            var hsCfg = UIButton.Configuration.plain()
            hsCfg.baseForegroundColor = .label
            hsCfg.background.backgroundColor = UIColor.systemGray4
            hsCfg.background.cornerRadius = 8
            hsCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 11),
                    maximumPointSize: 15,
                    compatibleWith: self?.traitCollection)
                return a
            }
            hsCfg.title = "Hole Stats"
            let holeStatsBtn = UIButton(configuration: hsCfg)
            holeStatsBtn.addTarget(self, action: #selector(holeStatsTapped(_:)), for: .touchUpInside)
            capButtonDynamicType(holeStatsBtn)

            var thCfg = UIButton.Configuration.plain()
            thCfg.background.backgroundColor = UIColor(red: 0.475, green: 0.340, blue: 0.115, alpha: 1) // brown from storyboard
            thCfg.background.cornerRadius = 8
            thCfg.baseForegroundColor = .systemBackground
            thCfg.title = "Text"
            thCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 11),
                    maximumPointSize: 15,
                    compatibleWith: self?.traitCollection)
                return a
            }
            textHubButton.backgroundColor = .clear
            textHubButton.configuration = thCfg
            capButtonDynamicType(textHubButton)

            let row6 = UIStackView(arrangedSubviews: [holeStatsBtn, textHubButton])
            row6.axis = .horizontal; row6.spacing = 6; row6.distribution = .fillEqually
            row6.heightAnchor.constraint(equalToConstant: 32).isActive = true
            vStack.addArrangedSubview(row6)

            // ── Row 7: Live Wolf | Join Tournament ────────────────────────────────
            var lwCfg = UIButton.Configuration.plain()
            lwCfg.baseForegroundColor = .label
            lwCfg.background.backgroundColor = UIColor.systemGray4
            lwCfg.background.cornerRadius = 8
            lwCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 11),
                    maximumPointSize: 15,
                    compatibleWith: self?.traitCollection)
                return a
            }
            lwCfg.title = "Go Live"
            let liveWolfBtn = UIButton(configuration: lwCfg)
            liveWolfBtn.addTarget(self, action: #selector(liveWolfTapped), for: .touchUpInside)
            capButtonDynamicType(liveWolfBtn)
            liveWolfGridButton = liveWolfBtn

            var tnCfg = UIButton.Configuration.plain()
            tnCfg.baseForegroundColor = .label
            tnCfg.background.backgroundColor = UIColor.systemGray4
            tnCfg.background.cornerRadius = 8
            tnCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak self] attrs in
                var a = attrs
                a.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: UIFont.systemFont(ofSize: 11),
                    maximumPointSize: 15,
                    compatibleWith: self?.traitCollection)
                return a
            }
            tnCfg.title = "Watch a Game"
            let tournamentBtn = UIButton(configuration: tnCfg)
            tournamentBtn.addTarget(self, action: #selector(joinTapped), for: .touchUpInside)
            capButtonDynamicType(tournamentBtn)

            let row7 = UIStackView(arrangedSubviews: [liveWolfBtn, tournamentBtn])
            row7.axis = .horizontal; row7.spacing = 6; row7.distribution = .fillEqually
            row7.heightAnchor.constraint(equalToConstant: 32).isActive = true
            vStack.addArrangedSubview(row7)

            // Strip labels are nil during viewDidLoad refresh calls; populate now that they exist
            refreshLiveSummaryStrip()

            // Apply game-type visibility (rows 1+2, nassauButton) now that the rows exist.
            // applyGameTypeUI() fires in viewWillAppear but bottomRow1/2 were nil then.
            UpdateScores.isHidden = false
            applyGameTypeUI()
        }

        // Measure the stack from its actual visible rows so this never drifts out of sync.
        // systemLayoutSizeFitting collapses hidden arranged subviews automatically, so any
        // row that shows or hides (match play, team tee, live summary strip) is counted correctly.
        let stackHeight = bottomStackView?.systemLayoutSizeFitting(
            CGSize(width: totalW, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height ?? 268

        bottomStackView?.frame = CGRect(x: leading, y: row1Y, width: totalW, height: stackHeight)
        sup.bringSubviewToFront(bottomStackView!)
    }

    @objc private func pressStepperPlusTapped() {
        GameManager.shared.update { g in
            if g.pressLevel.count != STANDARD_HOLES       { g.pressLevel       = Array(repeating: 0,   count: STANDARD_HOLES) }
            if g.pressBaseDollars.count != STANDARD_HOLES { g.pressBaseDollars = Array(repeating: 0.0, count: STANDARD_HOLES) }
            if g.gameHoleDollarsArray.count != STANDARD_HOLES { g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }
            if g.holeBaseAmount.count != STANDARD_HOLES   { g.holeBaseAmount   = Array(repeating: 2.0, count: STANDARD_HOLES) }
            func roundToHalf(_ x: Double) -> Double { (x * 2).rounded() / 2.0 }
            let count = min(STANDARD_HOLES, g.gameHoleDollarsArray.count)
            let h     = max(0, min(g.hole, count - 1))
            let end   = min(h < 9 ? 9 : STANDARD_HOLES, count)
            let isAdditive = g.pressStyle == .additive
            for i in h..<end {
                if g.pressLevel[i] == 0 {
                    // Capture the pure base (holeBaseAmount is never contaminated by multipliers)
                    let pb = g.holeBaseAmount[i]
                    g.pressBaseDollars[i] = pb <= 0 ? 2.0 : pb
                }
                g.pressLevel[i] += 1
                let origBase = g.pressBaseDollars[i] == 0 ? 2.0 : g.pressBaseDollars[i]
                let newStake = isAdditive
                    ? origBase * Double(g.pressLevel[i] + 1)
                    : origBase * Double(1 << g.pressLevel[i])
                if i == h {
                    // Use recompute so hole-scoped multipliers stack on top correctly
                    g.recomputeHoleAmount(hole: i)
                } else {
                    g.gameHoleDollarsArray[i] = roundToHalf(max(1.0, newStake))
                }
            }
            g.pressInitiatedHole = h
        }
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
    }

    @objc private func pressStepperMinusTapped() {
        GameManager.shared.update { g in
            if g.pressLevel.count != STANDARD_HOLES       { g.pressLevel       = Array(repeating: 0,   count: STANDARD_HOLES) }
            if g.pressBaseDollars.count != STANDARD_HOLES { g.pressBaseDollars = Array(repeating: 0.0, count: STANDARD_HOLES) }
            if g.gameHoleDollarsArray.count != STANDARD_HOLES { g.gameHoleDollarsArray = Array(repeating: 2.0, count: STANDARD_HOLES) }
            if g.holeBaseAmount.count != STANDARD_HOLES   { g.holeBaseAmount   = Array(repeating: 2.0, count: STANDARD_HOLES) }
            func roundToHalf(_ x: Double) -> Double { (x * 2).rounded() / 2.0 }
            let count = min(STANDARD_HOLES, g.gameHoleDollarsArray.count)
            let h     = max(0, min(g.hole, count - 1))
            guard (g.pressLevel[safe: h] ?? 0) > 0 else { return }
            let end = min(h < 9 ? 9 : STANDARD_HOLES, count)
            let isAdditive = g.pressStyle == .additive
            for i in h..<end {
                if g.pressLevel[i] > 0 { g.pressLevel[i] -= 1 }
                let origBase = g.pressBaseDollars[i] == 0 ? 2.0 : g.pressBaseDollars[i]
                let newStake = isAdditive
                    ? origBase * Double(g.pressLevel[i] + 1)
                    : (g.pressLevel[i] == 0 ? origBase : origBase * Double(1 << g.pressLevel[i]))
                if i == h {
                    g.recomputeHoleAmount(hole: i)
                } else {
                    g.gameHoleDollarsArray[i] = roundToHalf(max(1.0, newStake))
                }
            }
            g.pressInitiatedHole = nil
        }
        refreshForCurrentHole()
        paintEverythingForCurrentHole()
    }

    // Simple/direct painting (no UIButton.Configuration)
    private func refreshProxButtons() {
        guard let g = GameManager.shared.currentGame else { return }
        let hole = max(0, min(g.totalHoles - 1, g.hole))
        let winner = (0..<g.proxWinnerPerHole.count).contains(hole) ? g.proxWinnerPerHole[hole] : nil
        let order = displayOrder
        let isTournament = g.resolvedGameType == .tournament || g.tournamentCode != nil

        let teamSlot = stablefordTeamSlotIndex(for: g)
        for (slot, b) in proxButtons.enumerated() {
            if let ts = teamSlot, slot == ts {
                b.isHidden = true
                continue
            }
            b.isHidden = false
            let seat = order[safe: slot] ?? slot
            b.tag = seat
            let isSeatActive = g.playerActivated[safe: seat] ?? true
            let isOn = (winner == seat)
            b.backgroundColor = isOn ? .label : UIColor(red: 0.165, green: 0.478, blue: 0.294, alpha: 1.0)
            if #available(iOS 15.0, *), var cfg = b.configuration {
                cfg.baseForegroundColor = isOn ? .systemBackground : .white
                b.configuration = cfg
            } else {
                b.setTitleColor(isOn ? .systemBackground : .white, for: .normal)
            }
            b.layer.cornerRadius = 10
            b.layer.masksToBounds = true
            b.alpha = isSeatActive ? 1.0 : 0.4
        }
    }
    // MARK: - Debug Tests
    private enum AppSettingsKeys {
        static let holeStatsPromptMuted = "holeStatsPromptMuted"
    }

    enum AppSettings {
        static var holeStatsPromptMuted: Bool {
            get { UserDefaults.standard.bool(forKey: AppSettingsKeys.holeStatsPromptMuted) }
            set { UserDefaults.standard.set(newValue, forKey: AppSettingsKeys.holeStatsPromptMuted) }
        }
    }
    @IBAction func testPasteParsingTapped(_ sender: UIButton) {
        let sharedText = """
        WolfMore Remote Round

        Copy this code into WolfMore:

        eyJwYXJzIjpbNCw0LDQsNCw0LDQsNCw0LDQsNCw0LDQsNCw0LDQsNCw0LDRdLCJoY3MiOlsxLDIsMyw0LDUsNiw3LDgsOSwxMCwxMSwxMiwxMywxNCwxNSwxNiwxNywxOF0sInNjb3JlcyI6WzMsNCw0LDQsNCw0LDQsNCw0LDQsNCw0LDQsNCw0LDQsNCw0XSwiZmFpcndheXMiOltudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbF0sInBsYXllck5hbWUiOiJCdWNreSIsImNvdXJzZU5hbWUiOiJXb2xmTW9yZSIsImdpcnMiOltudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbF0sInB1dHRzIjpbbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGwsbnVsbCxudWxsLG51bGxdfQ==
        """

        let lines = sharedText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let code = lines.last ?? sharedText

        print("Extracted code:", code.prefix(50))

        if let round = RemoteRoundCodec.decode(code) {
            print("✅ Parsed player:", round.playerName)
        } else {
            print("❌ Failed to parse pasted share text")
        }
    }

    // MARK: - 7-Player Extra Row Layout

    private func buildExtraScoringRowsIfNeeded() {
        guard !extraScoringRowsBuilt else { return }

        // Wait until storyboard rows have their final frames (after applyStoryboardShiftIfNeeded)
        guard scoreFields.count == 5,
              let row4Score  = scoreFields[safe: 4],
              let row4Money  = playerMoneyFields[safe: 4],
              let row4Total  = totalMoneyLabels[safe: 4],
              let row4Name   = playerNameLabels[safe: 4],
              row4Score.frame != .zero,
              let sup = row4Score.superview else { return }

        let row4Wolf = wolfButtons[safe: 4]   // w4 — use as x/size template for w5/w6
        let row4Prox = proxButtons[safe: 4]   // p4

        extraScoringRowsBuilt = true
        let offY: CGFloat = -300  // offscreen until relayoutScoringPage positions them

        for seat in 5..<WOLF_MAX_PLAYERS {
            // Score field — copy exact visual style from row4Score
            let sf = UITextField()
            sf.tag = seat
            sf.frame = CGRect(x: row4Score.frame.minX, y: offY,
                              width: row4Score.frame.width, height: row4Score.frame.height)
            sf.keyboardType = .numberPad
            sf.clearsOnBeginEditing = true  // storyboard slots 0-4 have this via IB; must set explicitly here
            sf.inputAccessoryView = makeDoneToolbar()
            sf.addTarget(self, action: #selector(scoreEdited(_:)), for: .editingDidEnd)
            sf.addTarget(self, action: #selector(scoreChanged(_:)), for: .editingChanged)
            sf.backgroundColor = row4Score.backgroundColor
            sf.textColor = row4Score.textColor
            sf.textAlignment = row4Score.textAlignment
            sf.font = row4Score.font
            sf.borderStyle = row4Score.borderStyle
            sf.layer.cornerRadius = row4Score.layer.cornerRadius
            sup.addSubview(sf)
            scoreFields.append(sf)

            // Money field — copy exact visual style from row4Money
            let mf = UITextField()
            mf.tag = seat
            mf.frame = CGRect(x: row4Money.frame.minX, y: offY,
                              width: row4Money.frame.width, height: row4Money.frame.height)
            mf.textAlignment = row4Money.textAlignment
            mf.adjustsFontSizeToFitWidth = true
            mf.minimumFontSize = 9
            mf.font = row4Money.font
            mf.textColor = row4Money.textColor
            mf.backgroundColor = row4Money.backgroundColor
            mf.borderStyle = row4Money.borderStyle
            mf.layer.cornerRadius = row4Money.layer.cornerRadius
            mf.isUserInteractionEnabled = false
            mf.accessibilityTraits = .staticText
            sup.addSubview(mf)
            playerMoneyFields.append(mf)

            // Name label
            let nl = UILabel()
            nl.tag = seat
            nl.frame = CGRect(x: row4Name.frame.minX, y: offY,
                              width: row4Name.frame.width, height: row4Name.frame.height)
            nl.font = row4Name.font
            nl.adjustsFontSizeToFitWidth = true
            nl.minimumScaleFactor = 0.6
            nl.lineBreakMode = .byTruncatingTail
            nl.numberOfLines = 1
            nl.isUserInteractionEnabled = true
            let lp = UILongPressGestureRecognizer(target: self, action: #selector(playerRowLongPressed(_:)))
            lp.minimumPressDuration = 0.6
            nl.addGestureRecognizer(lp)
            sup.addSubview(nl)
            playerNameLabels.append(nl)

            // Total label
            let tl = UILabel()
            tl.tag = seat
            tl.frame = CGRect(x: row4Total.frame.minX, y: offY,
                              width: row4Total.frame.width, height: row4Total.frame.height)
            tl.font = row4Total.font
            tl.textAlignment = row4Total.textAlignment
            tl.adjustsFontSizeToFitWidth = true
            tl.minimumScaleFactor = 0.6
            sup.addSubview(tl)
            totalMoneyLabels.append(tl)

            // Wolf button (w5 / w6) — copy storyboard configuration from row4Wolf so
            // font (10pt plain) and title match exactly; styleWolfButtons() updates colors.
            let wb = UIButton(type: .custom)
            wb.tag = seat
            if let r = row4Wolf {
                wb.frame = CGRect(x: r.frame.minX, y: offY, width: r.frame.width, height: r.frame.height)
                if #available(iOS 15.0, *) {
                    wb.configuration = r.configuration  // preserves 10pt plain style + "W" title
                } else {
                    wb.setTitle("W", for: .normal)
                    wb.titleLabel?.font = UIFont.systemFont(ofSize: 10)
                }
            } else {
                wb.frame = CGRect(x: 186, y: offY, width: 36, height: 34)
                if #available(iOS 15.0, *) {
                    var cfg = UIButton.Configuration.plain()
                    cfg.title = "W"
                    cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                        var out = a; out.font = UIFont.systemFont(ofSize: 10); return out
                    }
                    wb.configuration = cfg
                } else {
                    wb.setTitle("W", for: .normal)
                    wb.titleLabel?.font = UIFont.systemFont(ofSize: 10)
                }
            }
            wb.addTarget(self, action: #selector(wolfButtonTapped(_:)), for: .touchUpInside)
            sup.addSubview(wb)
            if seat == 5 { w5 = wb } else { w6 = wb }

            // Prox button (p5 / p6) — same approach as wolf: copy row4Prox config or
            // set 10pt font explicitly so the "P" matches storyboard buttons.
            let pb = UIButton(type: .custom)
            pb.tag = seat
            if let r = row4Prox {
                pb.frame = CGRect(x: r.frame.minX, y: offY, width: r.frame.width, height: r.frame.height)
                if #available(iOS 15.0, *) {
                    pb.configuration = r.configuration  // preserves 10pt plain style + "P" title
                } else {
                    pb.setTitle("P", for: .normal)
                    pb.titleLabel?.font = UIFont.systemFont(ofSize: 10)
                }
            } else {
                pb.frame = CGRect(x: 150, y: offY, width: 36, height: 34)
                if #available(iOS 15.0, *) {
                    var cfg = UIButton.Configuration.plain()
                    cfg.title = "P"
                    cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                        var out = a; out.font = UIFont.systemFont(ofSize: 10); return out
                    }
                    pb.configuration = cfg
                } else {
                    pb.setTitle("P", for: .normal)
                    pb.titleLabel?.font = UIFont.systemFont(ofSize: 10)
                }
            }
            pb.addTarget(self, action: #selector(proxButtonTapped(_:)), for: .touchUpInside)
            sup.addSubview(pb)
            if seat == 5 { p5 = pb } else { p6 = pb }

            // Row card (background stripe)
            let card = UIView()
            card.backgroundColor = UIColor.secondarySystemGroupedBackground
            card.layer.cornerRadius = 8
            card.layer.borderWidth = 0.5
            card.layer.borderColor = UIColor.separator.cgColor
            card.frame = CGRect(x: 0, y: offY - 6, width: sup.bounds.width, height: row4Name.frame.height + 12)
            sup.insertSubview(card, at: 0)
            playerRowCardViews.append(card)
        }

        // Style the new wolf/prox buttons now that w5/w6, p5/p6 are set
        styleWolfButtons()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isAdjustingScrollState,
              !scrollView.isScrollEnabled,
              scrollView.contentOffset != .zero else { return }
        isAdjustingScrollState = true
        scrollView.setContentOffset(.zero, animated: false)
        isAdjustingScrollState = false
    }

    private func relayoutScoringPage() {
        guard let g = GameManager.shared.currentGame,
              g.resolvedGameType.supportsSevenPlayers,
              extraScoringRowsBuilt else { return }

        let activeCount = (0..<WOLF_MAX_PLAYERS).filter { seat in
            (g.playerActivated[safe: seat] ?? false) &&
            !(g.playerNames[safe: seat] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count

        guard activeCount >= 6 else {
            for slot in 5..<scoreFields.count { moveRowOffscreen(slot: slot) }
            // Same overflow check as the 6+ path so landscape scrolls with any player count.
            if let sv = gameContentScrollView, let bottomStack = bottomStackView,
               bottomStack.frame != .zero {
                let tabBarH: CGFloat = (liveTabBar?.isHidden == false)
                    ? (liveTabBarHeightConstraint?.constant ?? 44) : 0
                let usableBottom  = view.safeAreaLayoutGuide.layoutFrame.maxY - tabBarH
                let contentBottom = bottomStack.frame.maxY + 8
                let needsScroll   = contentBottom > usableBottom
                let bottomInset   = sv.bounds.height - usableBottom
                sv.contentInset  = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
                sv.contentSize   = CGSize(width: sv.bounds.width,
                                          height: needsScroll ? contentBottom : sv.bounds.height)
                if sv.isScrollEnabled != needsScroll {
                    sv.isScrollEnabled = needsScroll
                    if !needsScroll { sv.setContentOffset(.zero, animated: false) }
                }
            }
            return
        }

        guard let row0Score = scoreFields[safe: 0],
              let row4Score = scoreFields[safe: 4],
              row0Score.frame != .zero,
              row4Score.frame != .zero,
              let bottomStack = bottomStackView else { return }

        let originalRowH = (row4Score.frame.minY - row0Score.frame.minY) / 4  // e.g. ~44pt
        let row0Y = row0Score.frame.minY

        // How much space can the bottom stack give up?
        let safeBottom = view.safeAreaLayoutGuide.layoutFrame.maxY
        let stackH = bottomStack.frame.height > 0 ? bottomStack.frame.height : 268
        let stackBaseY = pressedPushed2.frame.minY  // reset each pass by layoutBottomControls
        let availablePush = max(0, safeBottom - (stackBaseY + stackH))

        // How much extra height do we need for the extra rows?
        let extraNeeded = CGFloat(activeCount - 5) * originalRowH
        let actualPush = min(extraNeeded, availablePush)

        // Resulting row pitch after push; clamp to minimum 36pt
        let newBandH = 5 * originalRowH + actualPush
        let newRowH = max(36, newBandH / CGFloat(activeCount))

        let needsCompression = newRowH < originalRowH

        if needsCompression {
            // Reposition ALL rows (0..activeCount-1) at compressed pitch
            for i in 0..<activeCount {
                let newY = row0Y + CGFloat(i) * newRowH
                repositionRow(slot: i, y: newY, h: row0Score.frame.height)
            }
        } else {
            // Only move extra rows; storyboard rows 0-4 stay at their shifted positions
            for i in 5..<activeCount {
                let newY = row0Y + CGFloat(i) * originalRowH
                repositionRow(slot: i, y: newY, h: row0Score.frame.height)
            }
        }

        // Push the bottom stack down so it starts below the last row
        let lastRowBottom = row0Y + CGFloat(activeCount) * newRowH + 8
        bottomStack.frame.origin.y = lastRowBottom
        bottomSeparator?.frame.origin.y = lastRowBottom - 6

        // Enable scrolling when 7-player content overflows above the tab bar.
        if let sv = gameContentScrollView {
            let tabBarH: CGFloat = (liveTabBar?.isHidden == false)
                ? (liveTabBarHeightConstraint?.constant ?? 44) : 0
            let usableBottom  = view.safeAreaLayoutGuide.layoutFrame.maxY - tabBarH
            let contentBottom = lastRowBottom + stackH + 8
            let needsScroll   = contentBottom > usableBottom
            let bottomInset   = sv.bounds.height - usableBottom
            sv.contentInset   = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
            sv.contentSize    = CGSize(width: sv.bounds.width,
                                       height: needsScroll ? contentBottom : sv.bounds.height)
            if sv.isScrollEnabled != needsScroll {
                sv.isScrollEnabled = needsScroll
                if !needsScroll { sv.setContentOffset(.zero, animated: false) }
            }
        }
    }

    private func repositionRow(slot i: Int, y: CGFloat, h: CGFloat) {
        func setY(_ v: UIView?, _ newY: CGFloat, dh: CGFloat = 0) {
            guard let v else { return }
            var f = v.frame; f.origin.y = newY + dh; v.frame = f
        }
        if i < scoreFields.count       { setY(scoreFields[i],       y) }
        if i < playerMoneyFields.count { setY(playerMoneyFields[i], y) }
        if i < playerNameLabels.count  { setY(playerNameLabels[i],  y) }
        if i < totalMoneyLabels.count  { setY(totalMoneyLabels[i],  y) }
        if i < wolfButtons.count       { setY(wolfButtons[i],       y) }
        if i < proxButtons.count       { setY(proxButtons[i],       y) }
        if i < playerRowCardViews.count { setY(playerRowCardViews[i], y, dh: -6) }
    }

    private func moveRowOffscreen(slot i: Int) {
        let offY: CGFloat = -300
        func setY(_ v: UIView?) { guard let v else { return }; var f = v.frame; f.origin.y = offY; v.frame = f }
        if i < scoreFields.count       { setY(scoreFields[i]) }
        if i < playerMoneyFields.count { setY(playerMoneyFields[i]) }
        if i < playerNameLabels.count  { setY(playerNameLabels[i]) }
        if i < totalMoneyLabels.count  { setY(totalMoneyLabels[i]) }
        if i < wolfButtons.count       { setY(wolfButtons[i]) }
        if i < proxButtons.count       { setY(proxButtons[i]) }
        if i < playerRowCardViews.count { setY(playerRowCardViews[i]) }
    }

    // Returns a human-readable match status string from Team A's perspective,
    // used when publishing live match status for the event summary.
    private func liveMatchStatusString(g: GameData, throughHole: Int) -> String {
        if g.resolvedGameType == .bestBall {
            return liveBestBallStatusString(g: g, throughHole: throughHole)
        }
        let teamASeats = (g.matchPlayTeamA ?? []).filter { $0 < MAX_PLAYERS }
        let rawTeamB   = (g.matchPlayTeamB ?? []).filter { $0 < MAX_PLAYERS }
        let teamBSeats = rawTeamB.isEmpty
            ? (0..<min(g.playerNames.count, MAX_PLAYERS)).filter { !teamASeats.contains($0) && !(g.playerNames[$0].trimmingCharacters(in: .whitespaces).isEmpty) }
            : rawTeamB
        let refSeat = teamASeats.first ?? 0

        func shortNames(_ seats: [Int]) -> String {
            let names = seats.compactMap { seat -> String? in
                guard seat < g.playerNames.count else { return nil }
                let n = g.playerNames[seat].trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return nil }
                return n.components(separatedBy: " ").first
            }
            return names.isEmpty ? "?" : names.joined(separator: "/")
        }
        let aNames = shortNames(teamASeats)
        let bNames = shortNames(teamBSeats)

        var wins = 0, losses = 0
        for h in 0...throughHole {
            guard g.holeCommitted[safe: h] == true else { continue }
            let p = g.playerMoney[safe: refSeat]?[safe: h] ?? 0.0
            if p > 0.001 { wins += 1 } else if p < -0.001 { losses += 1 }
        }
        let diff = wins - losses
        let played = (0...throughHole).filter { g.holeCommitted[safe: $0] == true }.count
        let remaining = g.totalHoles - played

        // Clinched early — lead exceeds holes remaining
        if diff > 0 && diff > remaining {
            let score = remaining == 0 ? "\(diff)" : "\(diff)&\(remaining)"
            return "\(aNames) won \(score) · Final"
        }
        if diff < 0 && abs(diff) > remaining {
            let score = remaining == 0 ? "\(abs(diff))" : "\(abs(diff))&\(remaining)"
            return "\(bNames) won \(score) · Final"
        }
        if remaining == 0 {
            if diff == 0 { return "Halved · Final" }
            let score = "\(abs(diff))"
            return diff > 0 ? "\(aNames) won \(score) · Final" : "\(bNames) won \(score) · Final"
        }
        if diff == 0 { return "All Square · thru \(played)" }
        if diff > 0 && diff == remaining { return "\(aNames) Dormie" }
        if diff < 0 && abs(diff) == remaining { return "\(bNames) Dormie" }
        if diff > 0 {
            return "\(aNames) \(diff) UP vs \(bNames) · thru \(played)"
        } else {
            return "\(bNames) \(abs(diff)) UP vs \(aNames) · thru \(played)"
        }
    }

    private func liveBestBallStatusString(g: GameData, throughHole: Int) -> String {
        let activeSeats = (0..<MAX_PLAYERS).filter {
            $0 < g.playerActivated.count && g.playerActivated[$0] &&
            !g.playerNames[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let teamASeats = (g.matchPlayTeamA ?? []).filter { activeSeats.contains($0) }
        let rawB = (g.matchPlayTeamB ?? []).filter { activeSeats.contains($0) }
        let teamBSeats = rawB.isEmpty ? activeSeats.filter { !teamASeats.contains($0) } : rawB

        func shortNames(_ seats: [Int]) -> String {
            let names = seats.compactMap { seat -> String? in
                guard seat < g.playerNames.count else { return nil }
                let n = g.playerNames[seat].trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return nil }
                return n.components(separatedBy: " ").first
            }
            return names.isEmpty ? "?" : names.joined(separator: "/")
        }

        let baseHC = activeSeats.compactMap { g.hcPlayers[safe: $0] }.min() ?? 0

        func bbPops(hcDelta: Int, si: Int) -> Int {
            let d = max(0, hcDelta)
            if d <= STANDARD_HOLES { return si <= d ? 1 : 0 }
            return 1 + (si <= d - STANDARD_HOLES ? 1 : 0)
        }

        func teamBestNetToPar(_ team: [Int]) -> Int {
            var total = 0
            for h in 0...throughHole {
                guard g.holeCommitted[safe: h] == true else { continue }
                let courseH = h % STANDARD_HOLES
                let par = g.courseParToPass[safe: courseH] ?? 4
                let si  = max(1, g.courseHCToPass[safe: courseH] ?? STANDARD_HOLES)
                let bestNet = team.compactMap { seat -> Int? in
                    let gross = (seat < g.scores.count && h < g.scores[seat].count)
                        ? (g.scores[seat][h] ?? 99) : 99
                    guard gross < 99 else { return nil }
                    let rawDelta = (g.hcPlayers[safe: seat] ?? 0) - baseHC
                    let hcDelta  = g.isNineHoleMatch ? Int((Double(rawDelta) / 2.0).rounded()) : rawDelta
                    return gross - bbPops(hcDelta: hcDelta, si: si)
                }.min()
                if let n = bestNet { total += n - par }
            }
            return total
        }

        let aTP = teamBestNetToPar(teamASeats)
        let bTP = teamBestNetToPar(teamBSeats)
        let played = (0...throughHole).filter { g.holeCommitted[safe: $0] == true }.count

        return MatchStatusFormatter.teamStrokeStatus(
            .init(aDiff: aTP - bTP, played: played, total: g.totalHoles,
                  aLabel: shortNames(teamASeats), bLabel: shortNames(teamBSeats))
        )
    }

    private func liveDualMatchStatusString(g: GameData, throughHole: Int) -> String {
        let a1 = (g.matchPlayTeamA  ?? []).filter { $0 < MAX_PLAYERS }
        let b1 = (g.matchPlayTeamB  ?? []).filter { $0 < MAX_PLAYERS }
        let a2 = (g.matchPlayTeamA2 ?? []).filter { $0 < MAX_PLAYERS }
        let b2 = (g.matchPlayTeamB2 ?? []).filter { $0 < MAX_PLAYERS }

        func shortNames(_ seats: [Int]) -> String {
            let names = seats.compactMap { seat -> String? in
                guard seat < g.playerNames.count else { return nil }
                let n = g.playerNames[seat].trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return nil }
                return n.components(separatedBy: " ").first
            }
            return names.isEmpty ? "?" : names.joined(separator: "/")
        }

        func holeDiff(refSeat: Int) -> Int {
            var wins = 0, losses = 0
            for h in 0...throughHole {
                guard g.holeCommitted[safe: h] == true else { continue }
                let p = g.playerMoney[safe: refSeat]?[safe: h] ?? 0.0
                if p > 0.001 { wins += 1 } else if p < -0.001 { losses += 1 }
            }
            return wins - losses
        }

        let played    = (0...throughHole).filter { g.holeCommitted[safe: $0] == true }.count
        let remaining = g.totalHoles - played
        let m1 = MatchStatusFormatter.MatchScoreLine(
            diff: holeDiff(refSeat: a1.first ?? 0), played: played, remaining: remaining,
            aLabel: shortNames(a1), bLabel: shortNames(b1))
        let m2 = MatchStatusFormatter.MatchScoreLine(
            diff: holeDiff(refSeat: a2.first ?? 0), played: played, remaining: remaining,
            aLabel: shortNames(a2), bLabel: shortNames(b2))
        return MatchStatusFormatter.dualMatchStatus(m1: m1, m2: m2)
    }
}
   

