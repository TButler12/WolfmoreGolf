import UIKit
import CoreImage

final class ClubEventQRViewController: UIViewController {

    private let code: String
    private let joinURL: String
    private var previousBrightness: CGFloat = UIScreen.main.brightness

    init(code: String) {
        self.code    = code.uppercased()
        self.joinURL = ShareLinks.joinClubEvent(code: code)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle   = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let titleLabel = UILabel()
        titleLabel.text = "Club Event Code"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center

        let subtitleLabel = UILabel()
        subtitleLabel.text = "Scorers: scan QR or enter code below"
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center

        let qrImage = makeQRImage(from: joinURL, size: 300)
        let iv = UIImageView(image: qrImage)
        iv.contentMode = .scaleAspectFit
        iv.widthAnchor.constraint(equalToConstant: 260).isActive = true
        iv.heightAnchor.constraint(equalToConstant: 260).isActive = true

        let codeLabel = UILabel()
        codeLabel.text = code
        codeLabel.font = .monospacedSystemFont(ofSize: 34, weight: .bold)
        codeLabel.textColor = .label
        codeLabel.textAlignment = .center
        codeLabel.isUserInteractionEnabled = true
        codeLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(codeTapped)))

        let hintLabel = UILabel()
        hintLabel.text = "Tap to copy"
        hintLabel.font = .preferredFont(forTextStyle: .caption1)
        hintLabel.textColor = .tertiaryLabel
        hintLabel.textAlignment = .center

        let closeBtn = UIButton(type: .system)
        var cfg = UIButton.Configuration.filled()
        cfg.title = "Done"
        cfg.baseBackgroundColor = .systemGray5
        cfg.baseForegroundColor = .label
        cfg.cornerStyle = .capsule
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 40, bottom: 12, trailing: 40)
        closeBtn.configuration = cfg
        closeBtn.addTarget(self, action: #selector(close), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, iv, codeLabel, hintLabel, closeBtn])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.setCustomSpacing(4, after: titleLabel)
        stack.setCustomSpacing(20, after: subtitleLabel)
        stack.setCustomSpacing(16, after: iv)
        stack.setCustomSpacing(2, after: codeLabel)
        stack.setCustomSpacing(28, after: hintLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        previousBrightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1.0
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIScreen.main.brightness = previousBrightness
    }

    // MARK: - Actions

    @objc private func codeTapped() {
        UIPasteboard.general.string = code
        let alert = UIAlertController(title: nil, message: "Code copied", preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
    }

    @objc private func close() { dismiss(animated: true) }

    // MARK: - QR generation

    private func makeQRImage(from string: String, size: CGFloat) -> UIImage? {
        guard let data = string.data(using: .ascii),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let raw = filter.outputImage else { return nil }
        let scale = size / raw.extent.width
        let scaled = raw.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let bg = CIImage(color: CIColor.white).cropped(to: scaled.extent)
        let composed = scaled.composited(over: bg)
        guard let cgImage = CIContext().createCGImage(composed, from: composed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
