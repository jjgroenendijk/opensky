// The Toggle POV key and the mouse wheel: a tap or a hold switches between first and third
// person, and the third-person zoom glides between its closest and farthest distance. See
// docs/skyrim/camera/player-camera.md#camera-modes.

import Foundation

nonisolated public struct PointOfViewToggle: Equatable, Sendable {
    /// `f1st3rdSwitchDelay`: a hold this long in first person goes to third person at once.
    public static let switchHoldSeconds: Float = 0.25
    /// The zoom range: -0.2 is the closest third-person camera, 1 the farthest.
    public static let closestZoom: Float = -0.2
    public static let farthestZoom: Float = 1
    /// How far one wheel step moves the target zoom.
    public static let wheelStep: Float = 0.075
    /// How far the zoom glides toward its target each second.
    public static let zoomSpeed: Float = 0.8
    /// While the key is held in third person, look up and down zooms by this share of the
    /// look input, and look left and right orbits by this many times the input a second.
    public static let holdZoomRate: Float = 0.05
    public static let holdOrbitRate: Float = 3
    /// The camera distance at zoom 0 and zoom 1.
    public static let nearDistance: Float = 155
    public static let farDistance: Float = 600
    /// The same two on a flying mount, in the air and on the ground.
    public static let flyingNearDistance: Float = 1200
    public static let flyingFarDistance = farDistance * 4

    public enum View: String, Equatable, Sendable {
        case firstPerson, thirdPerson
    }

    public enum Change: Equatable, Sendable {
        case none, toThirdPerson, toFirstPerson
    }

    /// The zoom the camera shows, and the zoom it glides to.
    public private(set) var zoom: Float
    public private(set) var targetZoom: Float
    /// The zoom kept from the last time in third person, restored after a tap.
    public private(set) var savedZoom: Float
    /// Seconds the key has been down, or nil while it is up.
    public private(set) var heldSeconds: Float?
    /// The view the key went down in.
    private var heldFrom: View?
    /// The zoom change made while the key was held in third person. A release goes back to
    /// first person only when it is exactly 0.
    private var heldZoomChange: Float = 0
    /// The hold already switched to third person, so the release does nothing.
    private var holdSwitched = false
    /// The zoom glides to the closest, then the view becomes first person.
    public private(set) var isGoingToFirstPerson = false

    /// The zoom a new game starts with, 155 units from the pivot.
    public static let newGameZoom: Float = 0

    /// A new game starts at its own zoom. A load gives the save's target zoom, which the
    /// camera shows at once, and the zoom saved for a tap.
    public init(targetZoom: Float = newGameZoom, savedZoom: Float = newGameZoom) {
        zoom = Self.clamped(targetZoom)
        self.targetZoom = zoom
        self.savedZoom = Self.clamped(savedZoom)
    }

    /// The camera's distance from its pivot. On a flying mount it is farther away.
    public static func distance(zoom: Float, onFlyingMount: Bool = false) -> Float {
        let near = onFlyingMount ? flyingNearDistance : nearDistance
        let far = onFlyingMount ? flyingFarDistance : farDistance
        return near + zoom * (far - near)
    }

    public var isHeld: Bool {
        heldSeconds != nil
    }

    public mutating func press(in view: View) {
        heldSeconds = 0
        heldFrom = view
        heldZoomChange = 0
        holdSwitched = false
    }

    /// The key went up. A tap in first person goes to third person and glides out to the
    /// saved zoom; a release in third person with no zoom change glides in to first person.
    public mutating func release(in view: View) -> Change {
        defer {
            heldSeconds = nil
            heldFrom = nil
        }
        guard heldSeconds != nil, heldFrom == view, !holdSwitched else { return .none }
        switch view {
        case .firstPerson:
            zoom = Self.closestZoom
            targetZoom = savedZoom
            return .toThirdPerson
        case .thirdPerson:
            guard heldZoomChange == 0 else { return .none }
            goToFirstPerson()
            return .none
        }
    }

    /// The key went up and nothing may switch the view, as on a mount.
    public mutating func letGo() {
        heldSeconds = nil
        heldFrom = nil
    }

    /// One frame. `look` is the frame's look input, right and up; `standingStill` is true
    /// while the player's movement speed is 0. Returns the view change and the orbit turn,
    /// in radians, the camera takes around the player.
    public mutating func advance(
        in view: View, look: SIMD2<Float>, standingStill: Bool, dt: Float
    ) -> (change: Change, orbit: Float) {
        var change = Change.none
        var orbit: Float = 0
        if var held = heldSeconds {
            held += max(dt, 0)
            heldSeconds = held
            if
                view == .firstPerson, heldFrom == .firstPerson, !holdSwitched,
                held >= Self.switchHoldSeconds
            {
                holdSwitched = true
                zoom = Self.closestZoom
                targetZoom = Self.closestZoom
                change = .toThirdPerson
            } else if view == .thirdPerson, heldFrom == .thirdPerson, standingStill {
                let before = targetZoom
                targetZoom = Self.clamped(targetZoom + Self.holdZoomRate * look.y)
                heldZoomChange += targetZoom - before
                if look.y != 0 {
                    zoom = targetZoom
                }
                orbit = Self.holdOrbitRate * look.x * max(dt, 0)
            }
        }
        let step = Self.zoomSpeed * max(dt, 0)
        zoom = abs(targetZoom - zoom) <= step ? targetZoom : zoom +
            (targetZoom > zoom ? step : -step)
        if isGoingToFirstPerson, zoom <= Self.closestZoom {
            isGoingToFirstPerson = false
            change = .toFirstPerson
        }
        return (change, orbit)
    }

    /// The mouse wheel, positive steps zooming in. In first person, zooming out goes to
    /// third person at the closest zoom; in third person, zooming in at the closest zoom
    /// goes to first person at once.
    public mutating func wheel(steps: Float, in view: View) -> Change {
        guard steps != 0 else { return .none }
        switch view {
        case .firstPerson:
            guard steps < 0 else { return .none }
            zoom = Self.closestZoom
            targetZoom = Self.closestZoom
            return .toThirdPerson
        case .thirdPerson:
            if steps > 0, targetZoom <= Self.closestZoom, heldZoomChange == 0 {
                isGoingToFirstPerson = false
                return .toFirstPerson
            }
            let before = targetZoom
            targetZoom = Self.clamped(targetZoom - Self.wheelStep * steps)
            if heldFrom == .thirdPerson {
                heldZoomChange += targetZoom - before
            }
            return .none
        }
    }

    private mutating func goToFirstPerson() {
        savedZoom = targetZoom
        targetZoom = Self.closestZoom
        isGoingToFirstPerson = true
    }

    private static func clamped(_ zoom: Float) -> Float {
        min(max(zoom, closestZoom), farthestZoom)
    }
}
