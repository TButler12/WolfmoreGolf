import XCTest
@testable import WolfmoreGolf

#if DEBUG

@MainActor
final class PremiumManagerDebugTests: XCTestCase {

    private let counterKey = PremiumManager.Feature.remoteNassau.usageKey

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: counterKey)
        UserDefaults.standard.removeObject(forKey: "debugForcePremium")
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: counterKey)
        UserDefaults.standard.removeObject(forKey: "debugForcePremium")
        super.tearDown()
    }

    // With Force Premium ON, canUse must return true even when the counter is at the free limit.
    func testCanUse_forcePremiumOn_returnsTrueAtLimit() {
        UserDefaults.standard.set(PremiumManager.Feature.remoteNassau.freeLimit, forKey: counterKey)
        PremiumManager.shared.debugForcePremiumActive = true
        XCTAssertTrue(PremiumManager.shared.canUse(.remoteNassau),
                      "canUse should return true when force premium is active, even at the free limit")
    }

    // With Force Premium ON, recordUse must NOT increment the counter.
    // This prevents the counter from being silently exhausted during premium debug sessions,
    // which would cause the paywall to fire the moment the override is turned off.
    func testRecordUse_forcePremiumOn_doesNotIncrementCounter() {
        UserDefaults.standard.set(0, forKey: counterKey)
        PremiumManager.shared.debugForcePremiumActive = true
        PremiumManager.shared.recordUse(.remoteNassau)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: counterKey), 0,
                       "recordUse must not increment the counter when force premium is ON")
    }

    // With Force Premium OFF and counter at limit, canUse must return false (paywall fires).
    func testCanUse_forcePremiumOff_returnsFalseAtLimit() {
        UserDefaults.standard.set(PremiumManager.Feature.remoteNassau.freeLimit, forKey: counterKey)
        PremiumManager.shared.debugForcePremiumActive = false
        XCTAssertFalse(PremiumManager.shared.canUse(.remoteNassau),
                       "canUse should return false when force premium is OFF and counter is at limit")
    }

    // With Force Premium OFF and counter below limit, canUse must return true.
    func testCanUse_forcePremiumOff_returnsTrueBelowLimit() {
        UserDefaults.standard.set(0, forKey: counterKey)
        PremiumManager.shared.debugForcePremiumActive = false
        XCTAssertTrue(PremiumManager.shared.canUse(.remoteNassau),
                      "canUse should return true when force premium is OFF and counter is below limit")
    }

    // With Force Premium OFF, recordUse increments the counter normally.
    func testRecordUse_forcePremiumOff_incrementsCounter() {
        UserDefaults.standard.set(0, forKey: counterKey)
        PremiumManager.shared.debugForcePremiumActive = false
        PremiumManager.shared.recordUse(.remoteNassau)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: counterKey), 1,
                       "recordUse must increment the counter when force premium is OFF")
    }
}

#endif
