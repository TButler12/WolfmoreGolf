import UIKit

// Shared helpers for player-handicap UITextField configuration.
// Plus handicap convention: "+2" displayed → stored as −2 (negative Int).
// Valid range: −10 to 54 (shown to user as +10 to 54).
enum HandicapField {

    static let range = -10...54

    // −2 → "+2", 0 → "0", 14 → "14"
    static func displayString(for value: Int) -> String {
        value < 0 ? "+\(-value)" : "\(value)"
    }

    // "+2" → -2, "12" → 12, "-2" → -2. Returns nil if unparseable or out of range.
    static func parseValue(from text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let v: Int?
        if t.hasPrefix("+") {
            v = Int(t.dropFirst()).map { -$0 }
        } else {
            v = Int(t)
        }
        guard let v, range.contains(v) else { return nil }
        return v
    }

    // Attaches .numberPad and a +/− · Done toolbar to a UITextField.
    static func configure(_ tf: UITextField) {
        tf.keyboardType = .numberPad
        let bar = UIToolbar()
        bar.sizeToFit()
        bar.items = [
            UIBarButtonItem(title: "+/−", image: nil,
                            primaryAction: UIAction { [weak tf] _ in
                                guard let tf else { return }
                                HandicapField.toggleSign(in: tf)
                            }, menu: nil),
            .flexibleSpace(),
            UIBarButtonItem(title: "Done", image: nil,
                            primaryAction: UIAction { [weak tf] _ in
                                tf?.resignFirstResponder()
                            }, menu: nil),
        ]
        tf.inputAccessoryView = bar
    }

    // "2" ↔ "+2". No-op on empty or "0".
    static func toggleSign(in tf: UITextField) {
        var text = tf.text ?? ""
        if text.hasPrefix("+") {
            text = String(text.dropFirst())
        } else if !text.isEmpty, text != "0" {
            text = "+" + text
        }
        tf.text = text
        tf.sendActions(for: .editingChanged)
    }
}
