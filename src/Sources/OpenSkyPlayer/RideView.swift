// The view of a rider: straight behind the mount, with a zoom of its own, and the way back to
// the view from before the ride. See docs/skyrim/world/riding.md#the-camera-on-a-horse.

import Foundation
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

nonisolated public struct RideView: Sendable {
    /// After the ride the camera goes to the old view in this time, linear in time.
    public static let blendSeconds: Float = 0.5
    /// The widest the camera's yaw may stray from a moving horse's heading.
    public static let dragAngle: Float = .pi / 2

    struct Blend: Sendable {
        /// The last picture of the ride, which stands still.
        let start: FreeFlyCamera
        let target: CameraMovementMode
        var elapsed: Float = 0
    }

    /// What the player rides; nil on foot.
    public private(set) var kind: MountKind?
    private var zooms: [MountKind: PointOfViewToggle] = [:]
    /// Nil once something else chose the view after the ride.
    private var viewBefore: CameraMovementMode?
    private var lastPicture: FreeFlyCamera?
    private var heading: Float = 0
    private var headingWhileMoving: Float = 0
    private var blend: Blend?
    /// The mount's speed in the last frame.
    public private(set) var speed: Float = 0

    public init() {}

    /// The mount camera's own zoom, kept from one ride to the next; nil on foot.
    public var zoom: PointOfViewToggle? {
        get { kind.map { zooms[$0] ?? PointOfViewToggle() } }
        set {
            guard let kind, let newValue else { return }
            zooms[kind] = newValue
        }
    }

    /// Whether the end of the ride leaves the player in third person.
    public var staysInThirdPerson: Bool {
        viewBefore != .walk
    }

    public var isBlending: Bool {
        blend != nil
    }

    public mutating func begin(on kind: MountKind, heading: Float, from view: CameraMovementMode) {
        self.kind = kind
        speed = 0
        self.heading = heading
        headingWhileMoving = heading
        viewBefore = view
        blend = nil
        lastPicture = nil
    }

    /// Keeps the camera the last frame drew.
    public mutating func note(picture: FreeFlyCamera) {
        guard kind != nil else { return }
        lastPicture = picture
    }

    /// The camera's yaw after the mount's step. It keeps its world yaw over a moving horse and
    /// turns along with one that stands and with a dragon.
    public mutating func turn(yaw: Float, heading: Float, speed: Float) -> Float {
        self.speed = speed
        var offset = yaw - self.heading
        if kind == .horse, speed != 0 {
            offset = remainder(offset + headingWhileMoving - heading, 2 * Float.pi)
            offset = min(max(offset, -Self.dragAngle), Self.dragAngle)
            headingWhileMoving = heading
        }
        self.heading = heading
        return remainder(heading + offset, 2 * Float.pi)
    }

    /// The ride is over: the camera goes back, unless something else chose a view.
    public mutating func end(in view: CameraMovementMode) {
        kind = nil
        defer {
            viewBefore = nil
            lastPicture = nil
        }
        guard view == .thirdPerson, let viewBefore, let lastPicture else { return }
        blend = Blend(start: lastPicture, target: viewBefore)
    }

    /// Something outside the ride chose a view or a place, such as a fall as a ragdoll.
    public mutating func forget() {
        viewBefore = nil
        blend = nil
    }

    /// Runs the blend by one frame. The view to change to, once it is over.
    public mutating func advance(dt: Float) -> CameraMovementMode? {
        guard var running = blend else { return nil }
        running.elapsed += max(dt, 0)
        guard running.elapsed < Self.blendSeconds else {
            blend = nil
            return running.target
        }
        blend = running
        return nil
    }

    /// The picture between the ride's last one and the player's own camera `live`; nil without
    /// a blend. `eye` is the first-person eye.
    public func picture(live: FreeFlyCamera, eye: SIMD3<Float>) -> FreeFlyCamera? {
        guard let blend else { return nil }
        let share = min(blend.elapsed / Self.blendSeconds, 1)
        let goal = blend.target == .walk ? eye : live.position
        var picture = FreeFlyCamera(
            position: blend.start.position + (goal - blend.start.position) * share,
            yaw: blend.start.yaw + remainder(live.yaw - blend.start.yaw, 2 * Float.pi) * share,
            pitch: blend.start.pitch + (live.pitch - blend.start.pitch) * share
        )
        picture.roll = blend.start.roll + (live.roll - blend.start.roll) * share
        return picture
    }
}
