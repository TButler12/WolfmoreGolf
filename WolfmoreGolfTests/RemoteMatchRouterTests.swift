import XCTest
@testable import WolfmoreGolf

final class RemoteMatchRouterTests: XCTestCase {

    func testBestBallMatch_routesToLiveBestBall() {
        let vc = RemoteMatchRouter.viewController(for: makeMatch(games: ["best_ball_v1", "pairing_v2"]))
        XCTAssertTrue(vc is LiveBestBallViewController, "Expected LiveBestBallViewController for best_ball_v1")
    }

    func testNassauMatch_routesToLiveNassau() {
        let vc = RemoteMatchRouter.viewController(for: makeMatch(games: ["nassau"]))
        XCTAssertTrue(vc is LiveNassauViewController, "Expected LiveNassauViewController for nassau tag")
    }

    func testNilGames_routesToLiveNassau() {
        let vc = RemoteMatchRouter.viewController(for: makeMatch(games: nil))
        XCTAssertTrue(vc is LiveNassauViewController, "Expected LiveNassauViewController when games is nil")
    }

    func testEmptyGames_routesToLiveNassau() {
        let vc = RemoteMatchRouter.viewController(for: makeMatch(games: []))
        XCTAssertTrue(vc is LiveNassauViewController, "Expected LiveNassauViewController when games is empty")
    }

    func testIsBestBall_withBestBallTag_returnsTrue() {
        XCTAssertTrue(RemoteMatchRouter.isBestBall(makeMatch(games: ["best_ball_v1"])))
    }

    func testIsBestBall_withNassauTag_returnsFalse() {
        XCTAssertFalse(RemoteMatchRouter.isBestBall(makeMatch(games: ["nassau"])))
    }

    func testIsBestBall_withNilGames_returnsFalse() {
        XCTAssertFalse(RemoteMatchRouter.isBestBall(makeMatch(games: nil)))
    }

    // MARK: - Helpers

    private func makeMatch(games: [String]?) -> MatchRecord {
        var dict: [String: Any] = ["id": "test-id", "code": "TESTXX", "status": "active"]
        if let games { dict["games"] = games }
        let data = try! JSONSerialization.data(withJSONObject: dict)
        return try! JSONDecoder().decode(MatchRecord.self, from: data)
    }
}
