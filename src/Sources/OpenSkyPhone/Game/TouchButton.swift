// A round button that reports when its finger goes down, moves, and comes up. The finger
// may slide off it, so the player can aim while the button is held.

import UIKit

final class TouchButton: UIView {
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    /// How far the finger moved since the last report.
    var onDrag: ((CGPoint) -> Void)?
    private(set) var isDown = false

    var isOn = false {
        didSet { showState() }
    }

    init(title: String, symbol: String, diameter: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        layer.cornerRadius = diameter / 2
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        let image = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: diameter * 0.36)
        ))
        image.tintColor = .white.withAlphaComponent(0.85)
        image.contentMode = .center
        image.frame = bounds
        image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(image)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
        showState()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func release() {
        guard isDown else { return }
        isDown = false
        showState()
        onUp?()
    }

    override func accessibilityActivate() -> Bool {
        onDown?()
        onUp?()
        return true
    }

    override func touchesBegan(_: Set<UITouch>, with _: UIEvent?) {
        guard !isDown else { return }
        isDown = true
        showState()
        onDown?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        guard let touch = touches.first else { return }
        let (place, last) = (touch.location(in: nil), touch.previousLocation(in: nil))
        onDrag?(CGPoint(x: place.x - last.x, y: place.y - last.y))
    }

    override func touchesEnded(_: Set<UITouch>, with _: UIEvent?) {
        release()
    }

    override func touchesCancelled(_: Set<UITouch>, with _: UIEvent?) {
        release()
    }

    private func showState() {
        let alpha = isDown || isOn ? 0.45 : 0.2
        backgroundColor = UIColor(white: isDown || isOn ? 0.8 : 0.1, alpha: alpha)
    }
}
