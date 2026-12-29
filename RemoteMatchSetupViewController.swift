import UIKit

// Container sheet for creating Remote Nassau, Remote Best Ball, or a Pick a Pro Tournament.
// Embeds the type-specific setup VCs as children; swapping is lossless
// (each child retains its state when hidden and re-shown).
final class RemoteMatchSetupViewController: UIViewController {

    private let nassauVC:   RemoteNassauSetupViewController
    private let bestBallVC: RemoteBestBallSetupViewController? // nil when < 2 players
    private let pickAProVC: PickAProCreateViewController
    private var activeChild: UIViewController?

    private let segmentedControl = UISegmentedControl(items: ["Nassau 1v1", "Best Ball Nassau 2v2", "Pick a Pro"])
    private let contentView = UIView()

    init(nassauVC: RemoteNassauSetupViewController,
         bestBallVC: RemoteBestBallSetupViewController?,
         pickAProVC: PickAProCreateViewController) {
        self.nassauVC   = nassauVC
        self.bestBallVC = bestBallVC
        self.pickAProVC = pickAProVC
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Start Remote Match"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Cancel", style: .plain, target: self, action: #selector(cancelTapped))

        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(segmentedControl)

        contentView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentView)

        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            contentView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        switchTo(nassauVC)
    }

    @objc private func segmentChanged() {
        switch segmentedControl.selectedSegmentIndex {
        case 0:
            switchTo(nassauVC)
        case 1:
            guard let bb = bestBallVC else {
                segmentedControl.selectedSegmentIndex = 0
                let alert = UIAlertController(
                    title: "Need 2 Players",
                    message: "Start a round with at least 2 players to create a Best Ball match.",
                    preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
                return
            }
            switchTo(bb)
        default:
            switchTo(pickAProVC)
        }
    }

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    private func switchTo(_ child: UIViewController) {
        guard child !== activeChild else { return }

        activeChild?.willMove(toParent: nil)
        activeChild?.view.removeFromSuperview()
        activeChild?.removeFromParent()

        addChild(child)
        contentView.addSubview(child.view)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: contentView.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            child.view.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        child.didMove(toParent: self)
        activeChild = child
    }
}
