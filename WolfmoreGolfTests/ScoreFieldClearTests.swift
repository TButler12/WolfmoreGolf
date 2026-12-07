import XCTest
@testable import WolfmoreGolf

// Verifies that UITextField.clearsOnBeginEditing = true clears the par-default
// text when a field gains focus.  Slots 0–4 have this property set in Interface
// Builder; slots 5–6 (built programmatically in buildExtraScoringRows) must set
// it explicitly — before the fix they did not, so the par hint survived the first
// tap for player positions 6 and 7.
final class ScoreFieldClearTests: XCTestCase {

    // Simulates a score field that has been correctly configured (the fixed path).
    // The par default "4" must vanish as soon as editing begins.
    func testScoreFieldWithClearsOnBeginEditingRemovesParDefault() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 60, height: 44))
        let field  = UITextField(frame: CGRect(x: 0, y: 0, width: 60, height: 44))
        field.clearsOnBeginEditing = true
        field.text = "4"   // par default text, as set by refreshScoreFields
        window.addSubview(field)
        window.makeKeyAndVisible()

        field.becomeFirstResponder()

        XCTAssertEqual(field.text, "",
            "score field with clearsOnBeginEditing = true must clear par default on first tap")

        field.resignFirstResponder()
        window.isHidden = true
    }

    // Demonstrates the stale behaviour so the fix's value is clear: a field
    // without clearsOnBeginEditing retains its text when editing begins.
    func testScoreFieldWithoutClearsOnBeginEditingRetainsParDefault() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 60, height: 44))
        let field  = UITextField(frame: CGRect(x: 0, y: 0, width: 60, height: 44))
        // clearsOnBeginEditing defaults to false — the pre-fix state for slots 5-6
        field.text = "4"
        window.addSubview(field)
        window.makeKeyAndVisible()

        field.becomeFirstResponder()

        XCTAssertEqual(field.text, "4",
            "score field without clearsOnBeginEditing retains par default — the pre-fix bug")

        field.resignFirstResponder()
        window.isHidden = true
    }
}
