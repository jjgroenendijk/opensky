// The buttons of play: the actions under the right thumb, sneak and sprint over the left
// one, and the menus behind one button at the top. The health, magicka, and stamina bars
// and the compass stay free.

import OpenSkyMenusInterface
import UIKit

final class WorldButtonsView: UIView {
    /// One button: its middle, in points from the corner it belongs to.
    private struct Spot {
        let action: GameInputAction
        let title: String
        let symbol: String
        let diameter: CGFloat
        let x: CGFloat
        let y: CGFloat
    }

    /// From the bottom right corner of the safe area.
    private static let right: [Spot] = [
        Spot(action: .attack, title: "Right hand", symbol: "r.circle", diameter: 78, x: 52, y: 88),
        Spot(action: .block, title: "Left hand", symbol: "l.circle", diameter: 66, x: 138, y: 72),
        Spot(action: .jump, title: "Jump", symbol: "arrow.up", diameter: 54, x: 36, y: 172),
        Spot(
            action: .activate, title: "Activate", symbol: "hand.tap", diameter: 60, x: 118, y: 150
        ),
        Spot(action: .shout, title: "Shout", symbol: "waveform", diameter: 54, x: 210, y: 84),
        Spot(
            action: .readyWeapon, title: "Ready weapon", symbol: "shield.lefthalf.filled",
            diameter: 48, x: 190, y: 150
        )
    ]
    /// From the bottom left corner of the safe area.
    private static let left: [Spot] = [
        Spot(
            action: .sneak, title: "Sneak", symbol: "figure.stairs", diameter: 48, x: 28, y: 190
        ),
        Spot(
            action: .sprint, title: "Sprint", symbol: "figure.run", diameter: 48, x: 88, y: 214
        )
    ]
    /// The row behind the menu button, from the top left corner.
    private static let menus: [GameInputAction] = [
        .pause, .journal, .inventory, .magic, .map, .skills, .favorites, .wait, .cameraMode,
        .quicksave
    ]
    private static let menuDiameter: CGFloat = 44
    private static let menuGap: CGFloat = 52

    var onPress: ((GameInputAction) -> Void)?
    var onRelease: ((GameInputAction) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onGraphics: (() -> Void)?
    var safeInsets = UIEdgeInsets.zero {
        didSet { setNeedsLayout() }
    }

    private struct PlacedButton {
        let spot: Spot
        let isRight: Bool
        let button: TouchButton
    }

    private var placed: [PlacedButton] = []
    private let opener = TouchButton(
        title: "Menus", symbol: "line.3.horizontal", diameter: menuDiameter
    )
    private var menuButtons: [TouchButton] = []

    init() {
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        for (spots, isRight) in [(Self.right, true), (Self.left, false)] {
            for spot in spots {
                let button = TouchButton(
                    title: spot.title, symbol: spot.symbol, diameter: spot.diameter
                )
                connect(button, to: spot.action)
                placed.append(PlacedButton(spot: spot, isRight: isRight, button: button))
            }
        }
        for action in Self.menus {
            let button = TouchButton(
                title: Self.menuTitle(action), symbol: Self.menuSymbol(action),
                diameter: Self.menuDiameter
            )
            connect(button, to: action)
            button.isHidden = true
            menuButtons.append(button)
        }
        addGraphicsButton()
        opener.onDown = { [weak self] in self?.switchMenus() }
        addSubview(opener)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var isHidden: Bool {
        didSet {
            if isHidden, !oldValue {
                showMenus(false)
            }
        }
    }

    /// A finger between the buttons belongs to the view below.
    override func point(inside point: CGPoint, with _: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    func setOn(_ isOn: Bool, _ action: GameInputAction) {
        placed.first { $0.spot.action == action }?.button.isOn = isOn
    }

    func releaseAll() {
        placed.forEach { $0.button.release() }
        menuButtons.forEach { $0.release() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: safeInsets)
        for item in placed {
            let x = item.isRight ? safe.maxX - item.spot.x : safe.minX + item.spot.x
            item.button.center = CGPoint(x: x, y: safe.maxY - item.spot.y)
        }
        let top = max(safe.minY, 12) + Self.menuDiameter / 2
        opener.center = CGPoint(x: safe.minX + Self.menuDiameter / 2, y: top)
        // Two rows, so the last button keeps clear of the compass.
        let columns = (menuButtons.count + 1) / 2
        for (index, button) in menuButtons.enumerated() {
            button.center = CGPoint(
                x: opener.center.x + CGFloat(index % columns) * Self.menuGap,
                y: top + CGFloat(index / columns + 1) * Self.menuGap
            )
        }
    }

    private static func menuSymbol(_ action: GameInputAction) -> String {
        switch action {
        case .pause: "pause"
        case .journal: "book.closed"
        case .inventory: "bag"
        case .magic: "wand.and.stars"
        case .map: "map"
        case .skills: "sparkles"
        case .favorites: "star"
        case .wait: "hourglass"
        case .cameraMode: "camera.rotate"
        default: "square.and.arrow.down"
        }
    }

    private static func menuTitle(_ action: GameInputAction) -> String {
        switch action {
        case .inventory: "Items"
        case .favorites: "Favourites"
        case .cameraMode: "Camera"
        case .quicksave: "Quick save"
        default: action.rawValue.capitalized
        }
    }

    private func connect(_ button: TouchButton, to action: GameInputAction) {
        button.onDown = { [weak self] in self?.onPress?(action) }
        button.onUp = { [weak self] in self?.onRelease?(action) }
        button.onDrag = { [weak self] in self?.onDrag?($0) }
        addSubview(button)
    }

    private func addGraphicsButton() {
        let button = TouchButton(
            title: "Graphics", symbol: "slider.horizontal.3", diameter: Self.menuDiameter
        )
        button.onUp = { [weak self] in self?.onGraphics?() }
        button.isHidden = true
        menuButtons.append(button)
        addSubview(button)
    }

    private func switchMenus() {
        showMenus(menuButtons.first?.isHidden == true)
    }

    private func showMenus(_ shown: Bool) {
        opener.isOn = shown
        for button in menuButtons {
            button.isHidden = !shown
        }
        placed.filter { !$0.isRight }.forEach { $0.button.isHidden = shown }
    }
}
