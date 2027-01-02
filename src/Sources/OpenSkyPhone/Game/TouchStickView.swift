// The ring and the knob of the touch stick.

import OpenSkyMenus
import UIKit

final class TouchStickView: UIView {
    private let knob = UIView()

    init() {
        let side = CGFloat(TouchStick.radius * 2)
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
        layer.cornerRadius = side / 2
        layer.borderWidth = 2
        layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        knob.frame = CGRect(x: 0, y: 0, width: side / 2.4, height: side / 2.4)
        knob.layer.cornerRadius = knob.bounds.width / 2
        knob.backgroundColor = .white.withAlphaComponent(0.35)
        addSubview(knob)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func show(_ stick: TouchStick) {
        center = CGPoint(x: CGFloat(stick.centre.x), y: CGFloat(stick.centre.y))
        knob.center = CGPoint(
            x: bounds.midX + CGFloat(stick.knob.x), y: bounds.midY + CGFloat(stick.knob.y)
        )
    }
}
