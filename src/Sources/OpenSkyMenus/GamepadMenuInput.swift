// Gamepad buttons to menu events. The install's control map, context "Menu Mode", binds
// Accept to A (0x1000), Cancel to B (0x2000), the D-pad to Up, Down, Left, and Right, and
// the left stick (0x000b) to move; "Item Menus" binds XButton to X and YButton to Y.

public import OpenSkyMenusInterface
import simd

/// One frame of every connected gamepad together, read by the app.
nonisolated public struct GamepadSnapshot: Equatable, Sendable {
    public var pressed: Set<GamepadButton>
    /// The left stick, -1 to 1; positive y is up.
    public var leftStick: SIMD2<Float>
    /// The right stick, -1 to 1; positive y is up.
    public var rightStick: SIMD2<Float>
    /// The raw travel of the left (x) and right (y) triggers, 0 to 1.
    public var triggers: SIMD2<Float>

    public init(
        pressed: Set<GamepadButton> = [],
        leftStick: SIMD2<Float> = .zero,
        rightStick: SIMD2<Float> = .zero,
        triggers: SIMD2<Float> = .zero
    ) {
        self.pressed = pressed
        self.leftStick = leftStick
        self.rightStick = rightStick
        self.triggers = triggers
    }

    /// The map's `Zoom In` on the right trigger against `Zoom Out` on the left, -1 to 1.
    public var mapZoom: Float {
        GamepadGameplayInput.triggerValue(triggers.y)
            - GamepadGameplayInput.triggerValue(triggers.x)
    }

    /// Holds buttons down for this frame, a trigger with its full travel.
    public mutating func press(_ buttons: Set<GamepadButton>) {
        pressed.formUnion(buttons)
        if buttons.contains(.leftTrigger) {
            triggers.x = 1
        }
        if buttons.contains(.rightTrigger) {
            triggers.y = 1
        }
    }

    /// Two gamepads at once: every pressed button, and each stick pushed furthest.
    public func merged(with other: Self) -> Self {
        Self(
            pressed: pressed.union(other.pressed),
            leftStick: Self.further(leftStick, other.leftStick),
            rightStick: Self.further(rightStick, other.rightStick),
            triggers: simd_max(triggers, other.triggers)
        )
    }

    private static func further(_ first: SIMD2<Float>, _ second: SIMD2<Float>) -> SIMD2<Float> {
        simd_length(second) > simd_length(first) ? second : first
    }
}

/// Turns gamepad snapshots into the menu events the keyboard also sends. Menu mode
/// repeats a held direction for both devices (`MenuKeyRepeat`).
nonisolated public struct GamepadMenuInput: Sendable {
    /// How far the stick must lean to move, and how far back it must come to stop.
    static let stickPress: Float = 0.5
    static let stickRelease: Float = 0.3

    private var heldButtons: Set<GamepadButton> = []
    private var heldDirection: MenuInputEvent.Direction?

    public init() {}

    /// The events since the last snapshot.
    public mutating func events(for snapshot: GamepadSnapshot) -> [MenuInputEvent] {
        var events: [MenuInputEvent] = []
        let newButtons = snapshot.pressed.subtracting(heldButtons)
        heldButtons = snapshot.pressed
        for button in GamepadButton.allCases where newButtons.contains(button) {
            if let mapped = Self.menuButton(button) {
                events.append(.button(mapped))
            }
        }
        let direction = direction(of: snapshot)
        if direction != heldDirection {
            if let old = heldDirection {
                events.append(.release(old))
            }
            if let direction {
                events.append(.move(direction))
            }
            heldDirection = direction
        }
        return events
    }

    private static func menuButton(_ button: GamepadButton) -> MenuInputEvent.Button? {
        switch button {
        case .a: .accept
        case .b: .cancel
        case .x: .xButton
        case .y: .yButton
        case .leftTrigger: .leftEquip
        case .rightTrigger: .equip
        default: nil
        }
    }

    /// The D-pad wins over the stick. The stick keeps its direction until it
    /// falls below `stickRelease`, so a stick resting near the edge does not flicker.
    private func direction(of snapshot: GamepadSnapshot) -> MenuInputEvent.Direction? {
        let pad: [(GamepadButton, MenuInputEvent.Direction)] = [
            (.dpadUp, .up), (.dpadDown, .down), (.dpadLeft, .left), (.dpadRight, .right)
        ]
        if let found = pad.first(where: { snapshot.pressed.contains($0.0) }) {
            return found.1
        }
        let stick = snapshot.leftStick
        if let held = heldDirection, Self.lean(stick, toward: held) >= Self.stickRelease {
            return held
        }
        let horizontal = abs(stick.x) > abs(stick.y)
        let lean = horizontal ? abs(stick.x) : abs(stick.y)
        guard lean >= Self.stickPress else { return nil }
        if horizontal {
            return stick.x > 0 ? .right : .left
        }
        return stick.y > 0 ? .up : .down
    }

    private static func lean(_ stick: SIMD2<Float>, toward direction: MenuInputEvent.Direction)
        -> Float
    {
        switch direction {
        case .up: stick.y
        case .down: -stick.y
        case .left: -stick.x
        case .right: stick.x
        }
    }
}
