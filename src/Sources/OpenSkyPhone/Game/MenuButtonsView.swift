// The column of buttons beside an open menu. Menus are 16:9 and the phone is wider, so the
// column stands in the free band at the right.

import OpenSkyMenusInterface
import OpenSkyPlay
import OpenSkyScriptingInterface
import UIKit

final class MenuButtonsView: UIView {
    private static let diameter: CGFloat = 46
    private static let gap: CGFloat = 10

    var onCommand: ((TouchMenuButton.Command, GameInputPhase) -> Void)?
    var safeInsets = UIEdgeInsets.zero {
        didSet { setNeedsLayout() }
    }

    private var views: [TouchButton] = []

    var buttons: [TouchMenuButton] = [] {
        didSet {
            guard buttons != oldValue else { return }
            views.forEach { $0.removeFromSuperview() }
            views = buttons.map(makeView)
            setNeedsLayout()
        }
    }

    override func point(inside point: CGPoint, with _: UIEvent?) -> Bool {
        subviews.contains { $0.frame.contains(point) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: safeInsets)
        let step = Self.diameter + Self.gap
        let height = CGFloat(views.count) * step - Self.gap
        for (index, view) in views.enumerated() {
            view.center = CGPoint(
                x: safe.maxX - Self.diameter / 2,
                y: safe.midY - height / 2 + Self.diameter / 2 + CGFloat(index) * step
            )
        }
    }

    private func makeView(_ button: TouchMenuButton) -> TouchButton {
        let view = TouchButton(
            title: button.title, symbol: button.symbol, diameter: Self.diameter
        )
        view.onDown = { [weak self] in self?.onCommand?(button.command, .press) }
        view.onUp = { [weak self] in self?.onCommand?(button.command, .release) }
        addSubview(view)
        return view
    }
}
