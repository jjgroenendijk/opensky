// Chooses what each loaded actor looks at and eases its head there: a given target,
// such as the player in a conversation or a scene's `HTID` alias, else the default target
// the social pass picked. See docs/skyrim/animation/head-tracking.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import simd

/// One loaded actor that can turn its head.
public struct HeadTrackingSubject {
    public let key: ReferenceKey
    public let playback: ActorAnimationPlayback
    /// The drawn transform: the actor's skeleton frame to world space.
    public let worldFromActor: float4x4
    /// The race has `DATA` flag 0x8000, so the actor looks along its path.
    public let tracksPath: Bool

    public init(
        key: ReferenceKey, playback: ActorAnimationPlayback, worldFromActor: float4x4,
        tracksPath: Bool = false
    ) {
        self.key = key
        self.playback = playback
        self.worldFromActor = worldFromActor
        self.tracksPath = tracksPath
    }
}

/// What `HeadTrackingCoordinator` reads from the running world.
public protocol HeadTrackingWorld: AnyObject {
    /// Living, drawn actors with a skeleton.
    var headTrackingSubjects: [HeadTrackingSubject] { get }
    /// Where `key`'s eyes are in world space, the player included. Nil when not loaded.
    func headPosition(of key: ReferenceKey) -> SIMD3<Float>?
    /// What a script asked of `key`'s head.
    func scriptLook(of key: ReferenceKey) -> HeadScriptLook
    /// The path `key` walks now. Nil when it does not walk.
    func pathAhead(of key: ReferenceKey) -> HeadPathAhead?
}

extension HeadTrackingWorld {
    public func scriptLook(of _: ReferenceKey) -> HeadScriptLook {
        .none
    }

    public func pathAhead(of _: ReferenceKey) -> HeadPathAhead? {
        nil
    }
}

public final class HeadTrackingCoordinator {
    /// Eye height in the skeleton frame, before the actor's scale.
    static let eyeHeight: Float = 120

    weak var world: (any HeadTrackingWorld)?
    public let settings: HeadTrackingSettings
    public var isEnabled = true {
        didSet {
            guard !isEnabled else { return }
            for subject in world?.headTrackingSubjects ?? [] {
                subject.playback.headLook = .forward
            }
        }
    }

    private struct HeldTarget {
        let target: ReferenceKey
        let until: Float?
        let isDialogue: Bool
    }

    private var targets: [ReferenceKey: HeldTarget] = [:]
    /// The stranger each warning actor holds its eye on.
    private var warnings: [ReferenceKey: ReferenceKey] = [:]
    /// A warned stranger that left, in the lowest look slot until its time is up.
    private var leftStrangers: [ReferenceKey: HeldTarget] = [:]
    /// Actors whose clip sent `HeadTrackingOff`: they look ahead until `HeadTrackingOn`.
    public private(set) var heldForward: Set<ReferenceKey> = []
    private var clock: Float = 0
    /// Heads still turning toward their goal; the rest wait out the dead zone.
    private var turning: Set<ReferenceKey> = []
    /// Each actor's default target, held until the social pass picks another or clears it.
    public private(set) var defaultTargets: [ReferenceKey: ReferenceKey] = [:]
    public private(set) var looks: [ReferenceKey: HeadLook] = [:]
    /// The script look-away timer of each actor that looks at a script target.
    public private(set) var scriptTimers: [ReferenceKey: Float] = [:]
    private var scriptTargets: [ReferenceKey: ReferenceKey] = [:]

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

    /// Makes `actor` look at `target`, or with nil hands it back to the default. With
    /// `seconds`, the target lets go on its own. In `dialogue` the speaker glances by the
    /// dialogue settings.
    public func setLookTarget(
        _ target: ReferenceKey?, for actor: ReferenceKey, seconds: Float? = nil,
        dialogue: Bool = false
    ) {
        guard let target else {
            targets[actor] = targets[actor].flatMap(handedOver)
            return
        }
        targets[actor] = HeldTarget(
            target: target, until: seconds.map { clock + $0 }, isDialogue: dialogue
        )
    }

    /// A stranger that `actor` warns beats every other look target. With `seconds` it has
    /// left: it is held that long in the lowest slot, where any other target beats it.
    /// See docs/skyrim/ai/aggro-radius.md.
    public func setWarningLookTarget(
        _ target: ReferenceKey, for actor: ReferenceKey, seconds: Float?
    ) {
        warnings[actor] = seconds == nil ? target : nil
        leftStrangers[actor] = seconds.map {
            HeldTarget(target: target, until: clock + $0, isDialogue: false)
        }
    }

    /// A dialogue target that ends becomes the default target for the hold time.
    private func handedOver(_ held: HeldTarget) -> HeldTarget? {
        guard held.isDialogue, settings.holdDefault > 0 else { return nil }
        return HeldTarget(
            target: held.target, until: clock + settings.holdDefault, isDialogue: false
        )
    }

    public func setDefaultLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey) {
        defaultTargets[actor] = target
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

    public func headTurn(of actor: ReferenceKey) -> Float {
        looks[actor]?.yaw ?? 0
    }

    /// The graph's `LookAtOutOfRange`: only a race with graph head tracking has it, and only
    /// while nothing holds the actor's head still.
    public func isLookOutOfRange(angle: Float, before: Bool, for actor: ReferenceKey) -> Bool {
        guard
            isEnabled, !settings.isDisabled, !heldForward.contains(actor), let world,
            !world.scriptLook(of: actor).isOff,
            world.headTrackingSubjects.contains(where: { $0.key == actor && $0.tracksPath })
        else { return false }
        return HeadTrackingCore.isOutOfReach(angle: angle, before: before)
    }

    public func talksWithPlayer(_ actor: ReferenceKey) -> Bool {
        targets[actor].map { $0.isDialogue && $0.target == .player } ?? false
    }

    public func tick(deltaTime: Float) {
        clock += max(deltaTime, 0)
        for (actor, held) in targets where held.until.map({ $0 <= clock }) ?? false {
            targets[actor] = handedOver(held)
        }
        leftStrangers = leftStrangers.filter { $0.value.until.map { $0 > clock } ?? true }
        guard isEnabled, let world else { return }
        var nextLooks: [ReferenceKey: HeadLook] = [:]
        for subject in world.headTrackingSubjects {
            let script = world.scriptLook(of: subject.key)
            noteScriptTarget(script.target, of: subject.key)
            let target = script.isOff ? nil : chosenTarget(
                of: subject, script: script.target, deltaTime: deltaTime
            )
            let point = target.flatMap(world.headPosition(of:))
                ?? (script.isOff ? nil : pathPoint(of: subject, in: world))
            let aim = point.flatMap { look(of: subject, toward: $0) }
            let goal = aim.map { withGlance($0, subject: subject.key) } ?? .forward
            let step = HeadTrackingCore.turn(
                (looks[subject.key] ?? .forward, turning.contains(subject.key) || aim == nil),
                toward: goal,
                deltaTime: deltaTime, settings: settings
            )
            if step.isTurning {
                turning.insert(subject.key)
            } else {
                turning.remove(subject.key)
            }
            subject.playback.headLook = step.look
            nextLooks[subject.key] = step.look
        }
        looks = nextLooks
        scriptTimers = scriptTimers.filter { nextLooks[$0.key] != nil }
        scriptTargets = scriptTargets.filter { nextLooks[$0.key] != nil }
        turning.formIntersection(nextLooks.keys)
    }

    private func withGlance(_ aim: HeadLook, subject: ReferenceKey) -> HeadLook {
        let timing = targets[subject]?.isDialogue == true ? settings.dialogue : settings.idle
        let seed: UInt32 = switch subject {
        case let .plugin(_, objectID): objectID
        case let .generated(number): UInt32(truncatingIfNeeded: number)
        }
        let spread = Float(seed % 1000) / 1000 * timing.resetPosition
        let glance = HeadTrackingCore.glance(at: clock + spread, seed: seed, timing: timing)
        guard glance != .forward else { return aim }
        return HeadTrackingCore.limited(
            HeadLook(yaw: aim.yaw + glance.yaw, pitch: aim.pitch + glance.pitch),
            settings: settings
        )
    }

    /// A script target that `ClearLookAt` removed becomes the default target for the
    /// hold time, unless another target is already held.
    private func noteScriptTarget(_ target: ReferenceKey?, of actor: ReferenceKey) {
        if target == nil, let old = scriptTargets[actor], targets[actor] == nil {
            targets[actor] = handedOver(HeldTarget(target: old, until: nil, isDialogue: true))
        }
        scriptTargets[actor] = target
    }

    private func chosenTarget(
        of subject: HeadTrackingSubject, script: ReferenceKey?, deltaTime: Float
    ) -> ReferenceKey? {
        guard !heldForward.contains(subject.key), !settings.isDisabled else { return nil }
        let held = targets[subject.key]
        let isDialogue = held?.isDialogue == true
        let choice = HeadLookTargets(
            warning: warnings[subject.key],
            dialogue: isDialogue ? held?.target : nil,
            script: script,
            fallback: (isDialogue ? nil : held?.target)
                ?? defaultTargets[subject.key].flatMap { $0 == subject.key ? nil : $0 }
                ?? leftStrangers[subject.key]?.target
        )
        guard choice.warning == nil, choice.dialogue == nil, script != nil else {
            scriptTimers[subject.key] = nil
            return choice.chosen(looksAway: false)
        }
        let looksAway = HeadTrackingCore.stepScriptTimer(
            &scriptTimers[subject.key], deltaTime: deltaTime, settings: settings
        )
        return choice.chosen(looksAway: looksAway)
    }

    /// The point on its path a walking actor looks at, raised to its eye height.
    private func pathPoint(
        of subject: HeadTrackingSubject, in world: any HeadTrackingWorld
    ) -> SIMD3<Float>? {
        guard
            subject.tracksPath, !heldForward.contains(subject.key),
            let path = world.pathAhead(of: subject.key),
            let point = HeadTrackingCore.pathLookPoint(path, settings: settings)
        else { return nil }
        let eye = subject.worldFromActor * SIMD4(0, 0, Self.eyeHeight, 1)
        return point + SIMD3(0, 0, eye.z - subject.worldFromActor.columns.3.z)
    }

    private func look(of subject: HeadTrackingSubject, toward point: SIMD3<Float>) -> HeadLook? {
        let local = subject.worldFromActor.inverse * SIMD4(point, 1)
        return HeadTrackingCore.look(
            from: SIMD3(0, 0, Self.eyeHeight), at: SIMD3(local.x, local.y, local.z),
            settings: settings
        )
    }
}
