// Turns one finger on an open menu into the events a mouse and keys would send. A tap
// clicks, and a drag scrolls, steps, or holds the button, by the kind of menu
// (docs/opensky/ui/touch-controls.md).

public import OpenSkyMenusInterface
import simd

/// How an open menu takes a finger.
nonisolated public enum TouchMenuStyle: Equatable, Sendable {
    /// A list: a drag moves the selection.
    case list
    /// A list with an item beside it: a drag on the item turns it.
    case items
    /// Lists with sliders, and a character that looks at the finger.
    case sliders
    case map
    /// Every sideways move turns the pick.
    case lock
    /// The finger holds the button down from start to end, as on a loading screen.
    case hold
    /// A film, which a tap skips.
    case film
}

nonisolated public enum TouchMenuAction: Equatable, Sendable {
    case pointer(MenuPointerEvent.Phase, SIMD2<Float>)
    case input(MenuInputEvent)
    /// Wheel steps, positive towards the top of a list.
    case scroll(Float)
    /// The share of the view the finger moved over the map, x to the right and y down.
    case panMap(SIMD2<Float>)
}

nonisolated public struct TouchMenuGesture: Equatable, Sendable {
    /// A finger that moves less than this many points is a tap.
    static let tapSlop: Float = 10
    /// The points of one step through a list.
    static let listStep: Float = 34
    static let sideStep: Float = 60
    /// Wheel steps for each point of a drag.
    static let scrollRate: Float = 1 / 34
    /// The 3D item and the character stand right of this share of the width.
    static let itemSide: Float = 0.45
    /// A second tap this near to the first one activates the row.
    static let repeatReach: Float = 30

    private enum Drag: Equatable {
        case undecided, vertical, sideways, holding, map, lock
    }

    public let start: SIMD2<Float>
    private let style: TouchMenuStyle
    private let viewSize: SIMD2<Float>
    private var last: SIMD2<Float>
    private var drag = Drag.undecided
    /// The points dragged since the last step.
    private var rest: Float = 0

    public init(style: TouchMenuStyle, start: SIMD2<Float>, viewSize: SIMD2<Float>) {
        self.style = style
        self.start = start
        self.viewSize = viewSize
        last = start
    }

    public var isDragging: Bool {
        drag != .undecided
    }

    /// A style that holds the button presses at once; the others wait for the drag.
    public mutating func begin() -> [TouchMenuAction] {
        guard style == .hold else { return [] }
        drag = .holding
        return [.pointer(.pressed, start)]
    }

    public mutating func move(to point: SIMD2<Float>) -> [TouchMenuAction] {
        var actions: [TouchMenuAction] = []
        if drag == .undecided {
            guard simd_distance(point, start) >= Self.tapSlop else { return [] }
            actions = startDrag(towards: point - start)
            last = start
        }
        let delta = point - last
        last = point
        return actions + follow(delta, at: point)
    }

    /// `previousTap` is where this menu was last tapped.
    public mutating func end(previousTap: SIMD2<Float>?) -> [TouchMenuAction] {
        switch drag {
        case .undecided: tap(previousTap: previousTap)
        case .holding: [.pointer(.released, last)]
        case .vertical, .sideways, .map, .lock: []
        }
    }

    private mutating func startDrag(towards delta: SIMD2<Float>) -> [TouchMenuAction] {
        let isSideways = abs(delta.x) > abs(delta.y)
        let isOnItem = start.x > viewSize.x * Self.itemSide
        switch style {
        case .map: drag = .map
        case .lock: drag = .lock
        case .items where isOnItem, .sliders where isOnItem || isSideways:
            drag = .holding
            return [.pointer(.moved, start), .pointer(.pressed, start)]
        case .list, .items, .sliders: drag = isSideways ? .sideways : .vertical
        case .hold, .film: drag = .holding
        }
        // The wheel goes to the list under the cursor.
        return style == .items ? [.pointer(.moved, start)] : []
    }

    private mutating func follow(
        _ delta: SIMD2<Float>, at point: SIMD2<Float>
    ) -> [TouchMenuAction] {
        switch drag {
        case .undecided: []
        case .vertical where style == .items: [.scroll(delta.y * Self.scrollRate)]
        // The list follows the finger: a drag upwards shows the rows further down.
        case .vertical: steps(delta.y, of: Self.listStep, back: .up, forward: .down)
        case .sideways: steps(delta.x, of: Self.sideStep, back: .left, forward: .right)
        case .holding:
            [
                .input(.pointer(deltaX: delta.x, deltaY: delta.y)), .pointer(.moved, point)
            ]
        case .map: [.panMap(delta / simd_max(viewSize, SIMD2(1, 1)))]
        case .lock: [.input(.pointer(deltaX: delta.x, deltaY: 0))]
        }
    }

    private mutating func steps(
        _ delta: Float, of length: Float,
        back: MenuInputEvent.Direction, forward: MenuInputEvent.Direction
    ) -> [TouchMenuAction] {
        rest += delta
        let count = (rest / length).rounded(.towardZero)
        rest -= count * length
        // The content moves with the finger, so the selection goes the other way.
        let direction = count > 0 ? back : forward
        return (0 ..< Int(abs(count))).flatMap { _ in
            [TouchMenuAction.input(.move(direction)), .input(.release(direction))]
        }
    }

    /// The cursor comes first, because a row takes a click only under the cursor. An item
    /// list only selects at the first tap, so the player can read a card before using it.
    private func tap(previousTap: SIMD2<Float>?) -> [TouchMenuAction] {
        let click: [TouchMenuAction] = [
            .pointer(.moved, start), .pointer(.pressed, start), .pointer(.released, start)
        ]
        switch style {
        case .film: return [.input(.activate)]
        case .lock: return []
        case .items:
            let repeats = previousTap.map { simd_distance($0, start) < Self.repeatReach }
            return repeats == true ? click : [.pointer(.moved, start)]
        case .list, .sliders, .hold, .map: return click
        }
    }
}

/// Two fingers on the map or on an item.
nonisolated public struct TouchPinch: Equatable, Sendable {
    /// Wheel steps for a doubled distance between the fingers.
    static let stepsPerDoubling: Float = 6
    private var first: SIMD2<Float>
    private var second: SIMD2<Float>

    public init(_ first: SIMD2<Float>, _ second: SIMD2<Float>) {
        self.first = first
        self.second = second
    }

    /// Wheel steps, positive when the fingers move apart, and degrees to the right.
    public mutating func move(
        _ first: SIMD2<Float>, _ second: SIMD2<Float>
    ) -> (zoom: Float, turn: Float) {
        let old = self.second - self.first
        let new = second - first
        self.first = first
        self.second = second
        let lengths = (simd_length(old), simd_length(new))
        guard lengths.0 > 1, lengths.1 > 1 else { return (0, 0) }
        let cross = old.x * new.y - old.y * new.x
        let angle = atan2(cross, simd_dot(old, new)) * 180 / .pi
        return (log2(lengths.1 / lengths.0) * Self.stepsPerDoubling, -angle)
    }
}
