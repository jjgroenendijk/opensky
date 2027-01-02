// The touch controls over the game (docs/opensky/ui/touch-controls.md). In the world the
// left thumb gets a stick and every other finger looks around. Over a menu the fingers go
// to the menu, with a column of buttons beside it.

import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlay
import OpenSkyRendering
import OpenSkyScriptingInterface
import UIKit

final class TouchControlsView: UIView {
    private enum Role {
        case stick, look, menu
    }

    /// The camera counts mouse points; a finger has less room than a mouse.
    private static let lookScale: Float = 2
    /// A touch left of this share of the width is the stick.
    private static let stickSide: CGFloat = 0.42

    var onGraphics: (() -> Void)?

    private let run: GameRun
    private let menuInput: TouchMenuInput
    private var roles: [ObjectIdentifier: Role] = [:]
    private var stick: TouchStick?
    private let stickView = TouchStickView()
    private let worldButtons = WorldButtonsView()
    private let menuButtons = MenuButtonsView()
    private var shownMenu: MenuIdentifier?
    private var isSprinting = false

    init(run: GameRun, menuInput: TouchMenuInput) {
        self.run = run
        self.menuInput = menuInput
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        for layer in [worldButtons, menuButtons, stickView] as [UIView] {
            addSubview(layer)
        }
        stickView.isHidden = true
        worldButtons.onPress = { [weak self] in self?.press($0) }
        worldButtons.onRelease = { [weak self] in self?.release($0) }
        worldButtons.onDrag = { [weak self] in self?.look(by: $0) }
        worldButtons.onGraphics = { [weak self] in self?.onGraphics?() }
        menuButtons.onCommand = { [run] in run.apply($0, $1) }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        worldButtons.frame = bounds
        menuButtons.frame = bounds
        // The notch and the home indicator take the same room on every side they can be on.
        worldButtons.safeInsets = safeAreaInsets
        menuButtons.safeInsets = safeAreaInsets
    }

    /// Shows the buttons of the menu on top, or of the world.
    func refresh() {
        let top = run.menuMode.topMenu
        worldButtons.isHidden = top != nil
        menuButtons.isHidden = top == nil
        guard top != shownMenu else { return }
        shownMenu = top
        releaseAll()
        menuButtons.buttons = top.map { TouchMenuPlan(menu: $0).buttons } ?? []
    }

    /// Lets every finger go, as when a menu opens under it.
    func releaseAll() {
        roles = [:]
        endStick()
        menuInput.cancelAll()
        worldButtons.releaseAll()
    }

    // MARK: - Fingers

    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        for touch in touches {
            let place = touch.location(in: self)
            let role: Role
            if run.menuMode.isMenuMode {
                role = .menu
                menuInput.began(Self.number(touch), at: Self.point(place), in: size)
            } else if stick == nil, place.x < bounds.width * Self.stickSide {
                role = .stick
                stick = TouchStick(centre: Self.point(place))
                showStick()
            } else {
                role = .look
            }
            roles[ObjectIdentifier(touch)] = role
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        for touch in touches {
            let place = touch.location(in: self)
            switch roles[ObjectIdentifier(touch)] {
            case .stick:
                stick?.move(to: Self.point(place))
                run.touchMove = stick?.value ?? .zero
                showStick()
            case .look:
                let last = touch.previousLocation(in: self)
                look(by: CGPoint(x: place.x - last.x, y: place.y - last.y))
            case .menu: menuInput.moved(Self.number(touch), to: Self.point(place), in: size)
            case nil: break
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) {
        for touch in touches {
            switch roles.removeValue(forKey: ObjectIdentifier(touch)) {
            case .stick: endStick()
            case .menu: menuInput.ended(Self.number(touch), in: size)
            case .look, nil: break
            }
        }
    }

    override func touchesCancelled(_: Set<UITouch>, with _: UIEvent?) {
        releaseAll()
    }

    private var size: SIMD2<Float> {
        SIMD2(Float(bounds.width), Float(bounds.height))
    }

    private static func point(_ place: CGPoint) -> SIMD2<Float> {
        SIMD2(Float(place.x), Float(place.y))
    }

    private static func number(_ touch: UITouch) -> Int {
        ObjectIdentifier(touch).hashValue
    }

    // MARK: - Play

    private func look(by delta: CGPoint) {
        guard !run.menuMode.isMenuMode, delta != .zero else { return }
        run.cameraInput.addLook(
            right: Float(delta.x) * Self.lookScale, up: Float(-delta.y) * Self.lookScale
        )
        run.noteInputEvent(GameInputAction.lookHelpEvent)
    }

    /// Sprint stays on until the stick is let go, because both thumbs are busy then.
    private func press(_ action: GameInputAction) {
        if let event = action.helpEvent {
            run.noteInputEvent(event)
        }
        if action == .sprint {
            setSprinting(!isSprinting)
        } else {
            run.dispatcher.apply(action, .press)
        }
    }

    private func release(_ action: GameInputAction) {
        guard action != .sprint, action.sendsRelease || action == .jump else { return }
        run.dispatcher.apply(action, .release)
    }

    private func setSprinting(_ sprints: Bool) {
        guard sprints != isSprinting else { return }
        isSprinting = sprints
        worldButtons.setOn(sprints, .sprint)
        // A menu drops what the world holds, so this never reaches a menu as a key.
        run.cameraInput.setSprint(false)
        if sprints {
            run.dispatcher.apply(.sprint, .press)
        }
    }

    private func endStick() {
        stick = nil
        stickView.isHidden = true
        run.touchMove = .zero
        setSprinting(false)
    }

    private func showStick() {
        guard let stick else { return }
        stickView.isHidden = false
        stickView.show(stick)
    }
}
