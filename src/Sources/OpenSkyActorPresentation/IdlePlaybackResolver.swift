// Turns a chosen IDLE into what to play: the clip its `ENAM` event reaches in
// the behavior graph, or a clip named after the event, plus the ANIO prop the
// graph loads for it. See docs/skyrim/animation/idle-runtime.md.

import Foundation
public import OpenSkyBehavior
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyWorldInterface
import Synchronization

/// Caches decoded behavior files and prop bones for the session.
nonisolated public final class IdlePlaybackResolver {
    let files: any GameFileSource
    private let animatedObjects: TypedRecordStore<AnimatedObject>
    /// The event names the response files changed, for the clips' object events.
    private let eventChanges: ResponseEventChanges
    /// One per project folder, because referenced behavior names are relative.
    private var indexes: [String: BehaviorEventClipIndex] = [:]
    private var plans: [IdlePlanKey: IdlePlaybackPlan] = [:]
    private var propBones: [String: String?] = [:]
    private var skeletonBones: [String: [String]] = [:]
    /// The animation data of each project folder, read once.
    var motionProjects: [String: [IdleMotionProject]] = [:]

    public init(
        files: any GameFileSource, animatedObjects: TypedRecordStore<AnimatedObject>,
        eventChanges: ResponseEventChanges = [:]
    ) {
        self.files = files
        self.eventChanges = eventChanges
        self.animatedObjects = animatedObjects
    }

    func index(project: String) -> BehaviorEventClipIndex {
        if let index = indexes[project] {
            return index
        }
        let files = files
        let index = BehaviorEventClipIndex { name in
            guard
                let path = Self.behaviorPath(name, project: project),
                let data = attempt({ try files.contents(forPath: path) }),
                let file = attempt({ try HKXFile(data: data) })
            else { return nil }
            return attempt { try HKXObjectGraph(file: file) }
        }
        indexes[project] = index
        return index
    }

    public func plan(
        for idle: ResolvedRecord<IdleAnimation>, from position: BehaviorStatePosition? = nil,
        variant: Int = 0, variables: [String: Float] = [:]
    ) -> IdlePlaybackPlan {
        let key = IdlePlanKey(idle, from: position, variant: variant, variables: variables)
        if let cached = plans[key] {
            return cached
        }
        var plan = resolve(idle.record, from: position, roll: key.roll)
        if !variables.isEmpty, let event = plan.event, let behavior = idle.record.fileName {
            plan.blendedTravel = blendedTravel(
                event, behaviorFile: behavior, project: Self.projectFolder(of: behavior),
                variables: variables
            )
        }
        plans[key] = plan
        return plan
    }

    private func resolve(
        _ idle: IdleAnimation, from position: BehaviorStatePosition?, roll: Float
    ) -> IdlePlaybackPlan {
        guard let event = idle.animationEvent, !event.isEmpty else {
            return IdlePlaybackPlan(event: nil, path: .none(.noEvent), clipPath: nil, prop: .none)
        }
        let project = Self.projectFolder(of: idle.fileName)
        let index = index(project: project)
        index.roll = roll
        if
            let behavior = idle.fileName,
            let clip = index.clip(forEvent: event, behaviorFile: behavior, from: position)
        {
            return plan(event: event, clip: clip, project: project)
        }
        guard
            let named = Self.namedClipPaths(event: event, project: project)
                .first(where: files.exists)
        else {
            return IdlePlaybackPlan(
                event: event, path: .none(.eventNotInGraph), clipPath: nil, prop: .none
            )
        }
        var plan = IdlePlaybackPlan(event: event, path: .namedClip, clipPath: named, prop: .none)
        plan.animationObjects = animationObjects(clipPaths: [named], project: project)
        return plan
    }

    private func plan(
        event: String, clip: BehaviorEventClip, project: String
    ) -> IdlePlaybackPlan {
        let path = Self.normalized(project + clip.animationName)
        let followUps = clip.followUps.map { segment in
            IdlePlanSegment(
                clipPath: Self.normalized(project + segment.animationName),
                loops: segment.loops, triggers: segment.triggers
            )
        }
        if let missing = ([path] + followUps.map(\.clipPath)).first(where: { !files.exists($0) }) {
            return IdlePlaybackPlan(
                event: event, path: .none(.clipMissing(missing)), clipPath: nil, prop: .none
            )
        }
        var plan = IdlePlaybackPlan(
            event: event,
            path: .graphEvent(behaviorFiles: clip.behaviorFiles),
            clipPath: path,
            prop: prop(payloads: clip.payloads, project: project),
            notify: clip.notify,
            loops: followUps.last?.loops ?? clip.loops,
            state: clip.stateName,
            triggers: clip.triggers,
            followUps: followUps,
            position: clip.position
        )
        plan.animationObjects = animationObjects(clipPaths: plan.clipPaths, project: project)
        plan.rootMotion = clip.generatorName.flatMap { rootMotion(generator: $0, project: project) }
        plan.leavingTriggers = clip.leavingTriggers
        return plan
    }

    /// The `ANIO`s the clips' annotations name. A clip whose bytes do not hold the
    /// vanilla event name, which is nearly every clip, is not decoded.
    private func animationObjects(clipPaths: [String], project: String) -> [IdleAnimationObject] {
        var texts: [String] = []
        for path in clipPaths {
            guard
                let data = attempt({ try files.contents(forPath: path) }),
                !eventChanges.isEmpty || data.range(of: Data("nimObj".utf8)) != nil,
                let graph = attempt({ try HKXObjectGraph.decode(data) }),
                let clips = attempt({ try HKASplineCompressedAnimation.animations(in: graph) })
            else { continue }
            texts += clips.flatMap(\.annotations).map(\.text)
        }
        return AnimationObjectEvent.editorIDs(in: eventChanges.engineEvents(texts))
            .map { editorID in
                IdleAnimationObject(
                    editorID: editorID,
                    prop: prop(payloads: [editorID], project: project),
                    unloadEvent: animatedObjects.record(editorID: editorID)?.record.unloadEvent
                )
            }
    }

    /// Clips named after an event no transition takes. The second form is the clip of the
    /// `MT_<stem>` state in `idlebehavior.hkx`, for events such as `idle_A_sway_fastTrans`.
    static func namedClipPaths(event: String, project: String) -> [String] {
        var stem = event.lowercased()
        if stem.hasSuffix("trans") {
            stem.removeLast("trans".count)
        }
        return [
            normalized(project + "animations\\" + event + ".hkx"),
            normalized(project + "animations\\male\\mt_" + stem + ".hkx")
        ]
    }

    /// The first payload that names an ANIO record.
    private func prop(payloads: [String], project: String) -> IdleProp {
        for payload in payloads {
            guard let object = animatedObjects.record(editorID: payload) else { continue }
            guard
                let model = object.record.model?.path,
                files.exists(Self.normalized("meshes\\" + model))
            else { return .modelMissing(editorID: payload) }
            guard let bone = parentBone(of: Self.normalized("meshes\\" + model)) else {
                return .noBone(editorID: payload)
            }
            let skeletonBone = Self.skeletonBone(bone, in: bones(of: project))
            return .attached(editorID: payload, modelPath: model, bone: skeletonBone)
        }
        return .none
    }

    private func parentBone(of path: String) -> String? {
        if let cached = propBones[path] {
            return cached
        }
        let bone = attempt { try NIFFile(data: files.contents(forPath: path)) }
            .flatMap(NIFStringExtraData.parentBone(in:))
        propBones[path] = bone
        return bone
    }

    private func bones(of project: String) -> [String] {
        if let cached = skeletonBones[project] {
            return cached
        }
        let path = project + "character assets\\skeleton.hkx"
        let bones = attempt {
            try HKASkeleton.skeletons(in: HKXFile(data: files.contents(forPath: path)))
        }?
            .flatMap(\.boneNames) ?? []
        skeletonBones[project] = bones
        return bones
    }

    /// Some props name `NPC R Hand` where the skeleton has `NPC R Hand [RHnd]`.
    static func skeletonBone(_ parent: String, in bones: [String]) -> String {
        guard !bones.contains(parent) else { return parent }
        let prefix = parent.lowercased() + " ["
        return bones.first { $0.lowercased().hasPrefix(prefix) } ?? parent
    }

    /// `meshes\actors\character\` for `Actors\Character\Behaviors\0_Master.hkx`:
    /// clip and behavior names are relative to the folder above `Behaviors`.
    static func projectFolder(of behaviorFile: String?) -> String {
        let lower = (behaviorFile ?? "").lowercased()
        guard let range = lower.range(of: "behaviors\\", options: .backwards) else {
            return "meshes\\actors\\character\\"
        }
        return "meshes\\" + lower[..<range.lowerBound]
    }

    /// A root DNAM path is relative to `meshes`; a referenced behavior is
    /// relative to its project folder.
    static func behaviorPath(_ name: String, project: String) -> String? {
        let lower = name.lowercased()
        guard lower.hasSuffix(".hkx") else { return nil }
        return normalized(lower.hasPrefix("actors\\") ? "meshes\\" + lower : project + lower)
    }

    /// Lowercased, with `..` segments folded.
    static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.lowercased().replacingOccurrences(of: "/", with: "\\")
            .split(separator: "\\")
        {
            switch part {
            case "..": _ = parts.popLast()
            case ".": continue
            default: parts.append(part)
            }
        }
        return parts.joined(separator: "\\")
    }
}

/// One idle's plan request from where the actor's graph is. Equal by record identity.
nonisolated public struct IdlePlanKey: Hashable, Sendable {
    public let idle: ResolvedRecord<IdleAnimation>
    public let position: BehaviorStatePosition?
    /// Which of `variants` rolls picks a random-start machine's state.
    public let variant: Int
    /// Graph variables by name that weigh the event's blenders, such as a dragon's
    /// `TweenEntryDirection`; empty for a plan that needs no blended travel.
    public let variables: [String: Float]

    /// Few enough that the plan cache stays small; 12 splits evenly into 2, 3, 4, and 6.
    static let variants = 12

    public init(
        _ idle: ResolvedRecord<IdleAnimation>,
        from position: BehaviorStatePosition? = nil,
        variant: Int = 0,
        variables: [String: Float] = [:]
    ) {
        self.idle = idle
        self.position = position
        self.variant = variant
        self.variables = variables
    }

    /// The roll in 0..<1 the variant stands for, centred in its slot.
    public var roll: Float {
        (Float(min(max(variant, 0), Self.variants - 1)) + 0.5) / Float(Self.variants)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.idle.id == rhs.idle.id && lhs.position == rhs.position && lhs.variant == rhs.variant
            && lhs.variables == rhs.variables
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(idle.id)
        hasher.combine(position)
        hasher.combine(variant)
        hasher.combine(variables)
    }
}

public typealias IdlePlanLoader = AssetLoader<IdlePlanKey, IdlePlaybackPlan>

extension AssetLoader where Key == IdlePlanKey, Value == IdlePlaybackPlan {
    /// The loaded plan, or why it failed. Both are nil while the plan loads.
    func plan(for key: IdlePlanKey) -> (plan: IdlePlaybackPlan?, failure: String?) {
        switch state(of: key) {
        case let .ready(plan): (plan, nil)
        case .loading: (nil, nil)
        case let .failed(failure): (nil, failure.reason)
        }
    }
}

nonisolated extension IdlePlaybackResolver {
    /// The plan decode a worker runs. The resolver and its graph caches live on the worker.
    public static func planLoad(
        files: any GameFileSource,
        animatedObjects: TypedRecordStore<AnimatedObject>,
        eventChanges: ResponseEventChanges = [:]
    ) -> @Sendable (IdlePlanKey) throws -> IdlePlaybackPlan {
        let box = IdlePlaybackResolverBox(
            IdlePlaybackResolver(
                files: files, animatedObjects: animatedObjects, eventChanges: eventChanges
            )
        )
        return { key in
            box.resolver
                .withLock {
                    $0.plan(
                        for: key.idle, from: key.position, variant: key.variant,
                        variables: key.variables
                    )
                }
        }
    }
}

nonisolated private final class IdlePlaybackResolverBox: Sendable {
    let resolver: Mutex<IdlePlaybackResolver>

    init(_ resolver: sending IdlePlaybackResolver) {
        self.resolver = Mutex(resolver)
    }
}
