import UIKit

enum RemoteMatchRouter {
    static func isBestBall(_ match: MatchRecord) -> Bool {
        match.games?.contains("best_ball_v1") == true
    }

    static func viewController(for match: MatchRecord) -> UIViewController {
        if isBestBall(match) {
            let vc = LiveBestBallViewController()
            vc.match = match
            return vc
        }
        let vc = LiveNassauViewController()
        vc.match = match
        return vc
    }

    static func open(_ match: MatchRecord, from nav: UINavigationController) {
        nav.pushViewController(viewController(for: match), animated: true)
    }
}
