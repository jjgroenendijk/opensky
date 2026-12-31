// Chooses what each loaded actor looks at and hands the point to its behaviour graph,
// which turns the head and the eyes. Past the reach of the head the body turns too.
// See docs/skyrim/animation/head-tracking.md and body-turn.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// One loaded actor that can look at something.
public struct HeadTrackingSubject {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    /// Where its eyes are, in world space.
    public let eye: SIMD3<Float>
    /// The race has `DATA` flag 0x8000: the graph turns the head, and the actor looks along
    /// its path. Any other race gets no turn at all.
    public let usesGraph: Bool
    /// From front to back, scaled.
    public let bodyLength: Float
    public let look: HeadLookFacts

    public init(
        key: ReferenceKey, feet: SIMD3<Float>, eye: SIMD3<Float>, usesGraph: Bool = true,
        bodyLength: Float = 0, look: HeadLookFacts = .none
    ) {
        self.key = key
        self.feet = feet
        self.eye = eye
        self.usesGraph = usesGraph
        self.bodyLength = bodyLength
        self.look = look
    }
}

/// What `HeadTrackingCoordinator` reads from the running world, and asks of it.
public protocol HeadTrackingWorld: AnyObject {
    /// Living, drawn actors with a skeleton.
    var headTrackingSubjects: [HeadTrackingSubject] { get }
    /// Where `key`'s eyes are in world space, the player included. Nil when not loaded.
    func headPosition(of key: ReferenceKey) -> SIMD3<Float>?
    func isDoor(_ key: ReferenceKey) -> Bool
    /// The path `key` walks now. Nil when it does not walk.
    func pathAhead(of key: ReferenceKey) -> HeadPathAhead?
    /// A scene that begins or ends takes the target of `Actor.SetLookAt` away.
    func dropScriptLook(of key: ReferenceKey)
    /// An actor that is no longer loaded loses its look with pathing.
    func dropBodyLook(of key: ReferenceKey)
    /// Turns the graph's head tracking on toward `point`, or off with nil.
    func steerHead(of key: ReferenceKey, toward point: SIMD3<Float>?)
    /// The graph bool `LookAtOutOfRange`.
    func isLookOutOfReach(of key: ReferenceKey) -> Bool
    func bodyTurnFacts(of key: ReferenceKey) -> BodyTurnFacts
    /// Turns the body and answers the radians left, or nil when there is no body to turn.
    func turnBody(of key: ReferenceKey, toward point: SIMD3<Float>, within: Float) -> Float?
    func releaseBody(of key: ReferenceKey)
}

public final class HeadTrackingCoordinator {
    /// The body stops this close to its target.
    static let facedAngle: Float = 5 * .pi / 180

    weak var world: (any HeadTrackingWorld)?
    public let settings: HeadTrackingSettings
    public var isEnabled = true {
        didSet {
            guard !isEnabled else { return }
            lookingActors = []
            for subject in world?.headTrackingSubjects ?? [] {
                world?.steerHead(of: subject.key, toward: nil)
            }
        }
    }

    private(set) var slots: [ReferenceKey: HeadLookSlots] = [:]
    /// Actors whose clip sent `HeadTrackingOff`: they look ahead until `HeadTrackingOn`.
    public private(set) var heldForward: Set<ReferenceKey> = []
    private(set) var clock: Float = 0
    /// The actors whose head had a target at the last tick.
    private var lookingActors: Set<ReferenceKey> = []
    /// Where each actor stood at the last tick, which gives its real speed.
    private var lastFeet: [ReferenceKey: SIMD3<Float>] = [:]
    private var endedTalks: Set<ReferenceKey> = []
    /// Whether the scene action of each actor lets its body turn.
    private var sceneFacings: [ReferenceKey: Bool] = [:]
    private var turningBodies: Set<ReferenceKey> = []
    /// The actors that a look with pathing holds.
    private var pathedBodies: Set<ReferenceKey> = []

    /// `settings` gives the persisted head tracking switch.
    public init(
        world: (any HeadTrackingWorld)? = nil,
        settings: PlayerSettingsStore? = nil,
        tracking: HeadTrackingSettings = .vanilla
    ) {
        self.settings = tracking
        self.world = world
        if let settings {
            isEnabled = settings.bool(.characterHeadTracking)
        }
    }

    public func setLook(
        _ target: ReferenceKey, in slot: HeadLookSlot, for actor: ReferenceKey, seconds: Float?
    ) {
        slots[actor, default: HeadLookSlots()].set(
            target, in: slot, until: seconds.map { clock + $0 }
        )
    }

    public func clearLook(_ slot: HeadLookSlot, for actor: ReferenceKey) {
        if slot == .dialogue, talksWithPlayer(actor) {
            endedTalks.insert(actor)
        }
        slots[actor]?.clear(slot)
    }

    public func setDefaultLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey) {
        slots[actor, default: HeadLookSlots()].fallback = target
    }

    public func defaultLookTarget(of actor: ReferenceKey) -> ReferenceKey? {
        slots[actor]?.fallback
    }

    public func picksDefaultTarget(_ actor: ReferenceKey) -> Bool {
        slots[actor]?.picksDefault(at: clock) ?? true
    }

    public func takeEndedTalks() -> Set<ReferenceKey> {
        defer { endedTalks = [] }
        return endedTalks
    }

    public func setSceneFacing(_ turns: Bool, for actor: ReferenceKey) {
        sceneFacings[actor] = turns
    }

    /// A clip's `HeadTrackingOff` holds the head forward, so an attack aims where the body
    /// faces; `HeadTrackingOn` lets it turn again.
    public func setHeadTracking(_ enabled: Bool, for actor: ReferenceKey) {
        if enabled {
            heldForward.remove(actor)
        } else {
            heldForward.insert(actor)
        }
    }

    /// The filled slot that wins for `actor`, with its target.
    public func lookTarget(of actor: ReferenceKey) -> (slot: HeadLookSlot?, target: ReferenceKey)? {
        guard let slots = slots[actor] else { return nil }
        if let slot = slots.highest, let target = slots.target(in: slot) {
            return (slot, target)
        }
        return slots.fallback.map { (nil, $0) }
    }

    public func isLookOutOfRange(for actor: ReferenceKey) -> Bool {
        isEnabled && !settings.ini.isDisabled && !heldForward.contains(actor)
            && world?.isLookOutOfReach(of: actor) == true
    }

    public func hasLookTarget(_ actor: ReferenceKey) -> Bool {
        lookingActors.contains(actor)
    }

    public func talksWithPlayer(_ actor: ReferenceKey) -> Bool {
        slots[actor]?.target(in: .dialogue) == .player
    }

    public func holdsBody(_ actor: ReferenceKey) -> Bool {
        pathedBodies.contains(actor)
    }

    public func tick(deltaTime: Float) {
        clock += max(deltaTime, 0)
        guard isEnabled, let world else { return }
        let subjects = world.headTrackingSubjects
        for subject in subjects {
            step(subject, deltaTime: deltaTime, in: world)
        }
        forget(allBut: Set(subjects.map(\.key)), in: world)
    }

    /// A dead or departed actor loses all its slots.
    private func forget(
        allBut present: Set<ReferenceKey>, in world: any HeadTrackingWorld
    ) {
        for key in pathedBodies.subtracting(present).sorted() {
            world.dropBodyLook(of: key)
        }
        slots = slots.filter { present.contains($0.key) }
        lastFeet = lastFeet.filter { present.contains($0.key) }
        sceneFacings = sceneFacings.filter { present.contains($0.key) }
        turningBodies.formIntersection(present)
        lookingActors.formIntersection(present)
        pathedBodies.formIntersection(present)
    }

    private func step(
        _ subject: HeadTrackingSubject, deltaTime: Float, in world: any HeadTrackingWorld
    ) {
        let key = subject.key
        let speed = lastFeet[key].map {
            deltaTime > 0 ? simd_distance($0, subject.feet) / deltaTime : 0
        } ?? 0
        lastFeet[key] = subject.feet
        var state = slots[key] ?? HeadLookSlots()
        if state.isInScene != subject.look.isInScene, subject.look.targets[.script] != nil {
            world.dropScriptLook(of: key)
        }
        state.fill(subject.look, at: clock, hold: settings.holdDefault) {
            world.headPosition(of: $0) != nil
        }
        guard !subject.look.isOff, !heldForward.contains(key) else {
            slots[key] = state
            lookingActors.remove(key)
            world.steerHead(of: key, toward: nil)
            stepBody(of: subject, at: nil, in: world)
            return
        }
        let chosen = state.choose(subject.look, deltaTime: deltaTime, settings: settings)
        slots[key] = state
        let target = settings.ini.isDisabled ? nil : chosen.flatMap { target in
            target == key || world.isDoor(target) ? nil : target
        }
        if target == nil {
            lookingActors.remove(key)
        } else {
            lookingActors.insert(key)
        }
        if subject.usesGraph {
            let point = target.flatMap(world.headPosition(of:)).map { glancing($0, by: subject) }
            world.steerHead(
                of: key, toward: point ?? pathPoint(of: subject, speed: speed, in: world)
            )
        }
        stepBody(of: subject, at: target, in: world)
    }

    /// The look point moved by the glance the settings ask for; vanilla settings never do.
    private func glancing(
        _ point: SIMD3<Float>, by subject: HeadTrackingSubject
    ) -> SIMD3<Float> {
        let timing = talksWithPlayer(subject.key) ? settings.dialogue : settings.idle
        let seed: UInt32 = switch subject.key {
        case let .plugin(_, objectID): objectID
        case let .generated(number): UInt32(truncatingIfNeeded: number)
        }
        let spread = Float(seed % 1000) / 1000 * timing.resetPosition
        let glance = HeadTrackingCore.glance(at: clock + spread, seed: seed, timing: timing)
        return HeadTrackingCore.turned(point, about: subject.eye, by: glance)
    }

    /// The point on its path a walking actor looks at, raised to its eye height.
    private func pathPoint(
        of subject: HeadTrackingSubject, speed: Float, in world: any HeadTrackingWorld
    ) -> SIMD3<Float>? {
        guard
            let path = world.pathAhead(of: subject.key),
            let point = HeadTrackingCore.pathLookPoint(
                path, speed: speed, bodyLength: subject.bodyLength, settings: settings
            )
        else { return nil }
        return point + SIMD3(0, 0, subject.eye.z - subject.feet.z)
    }
}

// MARK: - The body

extension HeadTrackingCoordinator {
    public func bodyMayTurn(_ actor: ReferenceKey, to target: ReferenceKey) -> Bool {
        guard
            let world, actor != .player, target != actor, !holdsBody(actor),
            let slot = HeadLookSlot.allCases.last(where: {
                slots[actor]?.target(in: $0) == target
            }) else { return false }
        return mayTurn(actor, to: target, in: slot, world: world)
    }

    private func mayTurn(
        _ actor: ReferenceKey, to target: ReferenceKey, in slot: HeadLookSlot,
        world: any HeadTrackingWorld
    ) -> Bool {
        let talks = talksWithPlayer(actor)
        guard !talks || target == .player else { return false }
        if slots[actor]?.isInScene == true, !talks, sceneFacings[actor] != true {
            return false
        }
        return world.bodyTurnFacts(of: actor).allowsTurn(in: slot, isPlayer: target == .player)
    }

    /// The body starts to turn once the target is out of the head's reach, and stops within
    /// 5 degrees of it. A look with pathing turns the body whatever the head can reach.
    private func stepBody(
        of subject: HeadTrackingSubject, at target: ReferenceKey?,
        in world: any HeadTrackingWorld
    ) {
        let key = subject.key
        if
            let pathed = subject.look.bodyTarget, pathed != key,
            let point = world.headPosition(of: pathed)
        {
            pathedBodies.insert(key)
            turningBodies.remove(key)
            if !world.bodyTurnFacts(of: key).isStuck {
                _ = world.turnBody(of: key, toward: point, within: Self.facedAngle)
            }
            return
        }
        if pathedBodies.remove(key) != nil {
            world.releaseBody(of: key)
        }
        let wasTurning = turningBodies.contains(key)
        guard
            let target, let slot = slots[key]?.highest,
            slots[key]?.target(in: slot) == target,
            wasTurning || subject.usesGraph && world.isLookOutOfReach(of: key),
            mayTurn(key, to: target, in: slot, world: world),
            let point = world.headPosition(of: target)
        else {
            if turningBodies.remove(key) != nil {
                world.releaseBody(of: key)
            }
            return
        }
        let left = world.turnBody(of: key, toward: point, within: Self.facedAngle).map(abs) ?? 0
        if left > Self.facedAngle {
            turningBodies.insert(key)
        } else {
            turningBodies.remove(key)
        }
    }
}
