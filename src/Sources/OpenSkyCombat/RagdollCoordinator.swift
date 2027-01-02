// The shell of death and ragdoll: owns the runtime and the ragdoll definitions,
// sweeps resident actors for zero health, and publishes the simulated poses.
// The runtime resolves through this coordinator. See docs/skyrim/physics/ragdoll.md.

public import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// Owns the ragdoll runtime and reads the world through `RagdollSessionWorld`.
public final class RagdollCoordinator {
    /// Decodes the ragdoll one skeleton `.nif` carries, at one scale.
    typealias DefinitionLoader = (
        _ skeletonMeshPath: String, _ skeleton: HKASkeleton, _ scale: Float
    ) -> RagdollDefinition?

    /// Reads the bodies of one carried model, at one scale; nil for one without any.
    typealias CarriedModelLoader = (_ modelPath: String, _ scale: Float) -> CarriedModelBody?

    /// Nil without game data. The readout then reports itself unavailable.
    public private(set) var runtime: RagdollRuntime?
    let world: any RagdollSessionWorld
    /// Whether the scene holds poses from this coordinator, so an empty frame clears them once.
    var hasPublishedPoses = false
    /// Whether the player body holds a ragdoll pose, so its end clears it once.
    var hasPublishedPlayerRagdoll = false
    let store: WorldStateStore
    private let loadDefinition: DefinitionLoader?
    private let loadCarriedModel: CarriedModelLoader?
    /// By path and scale; nil for a model without a body.
    private var carriedModels: [String: CarriedModelBody?] = [:]
    /// Keyed by path and scale: a definition bakes the scale into every pivot,
    /// so a giant and a Nord cannot share one.
    private var definitions: [String: RagdollDefinition] = [:]
    /// Keys that produced no ragdoll, so they are not decoded once per frame.
    private var unresolvableSkeletons: Set<String> = []
    /// The install's death settings.
    public let deathSettings: DeathSettings
    /// Seconds of simulated time since wiring, the clock of hits and deaths.
    var clock: Float = 0
    /// Each actor's last landed hit and when it landed.
    var recentHits: [ReferenceKey: (hit: CombatHitRecord, time: Float)] = [:]
    /// The push of a death in progress, read when the ragdoll spawns, which waits
    /// for the death graph's hand-off.
    var deathImpulses: [ReferenceKey: SIMD3<Float>] = [:]
    /// Each cut head of a resident body, falling or at rest.
    public internal(set) var severedHeads: [ReferenceKey: SeveredHead] = [:]
    /// The way each head flies that is cut but not drawn apart yet.
    var severedLaunches: [ReferenceKey: SIMD3<Float>] = [:]
    /// The weapons of the actors that may cut a head next.
    var weaponTracks: [ReferenceKey: WeaponTrack] = [:]
    /// Whether the scene holds cut-head poses, so an empty frame clears them once.
    var hasPublishedHeads = false
    /// The simulated bones each corpse was last drawn with, so a cut starts where the
    /// body lies even when its ragdoll is gone or restarts.
    var drawnRagdollBones: [ReferenceKey: [String: float4x4]] = [:]
    /// When each dead actor died, or was first seen dead.
    var deathTimes: [ReferenceKey: Float] = [:]
    var deathRandom = ConditionRandom()
    /// Essential and protected actors kneeling at zero health.
    var bleedout = BleedoutTracker()
    public internal(set) var deathEffects = DeathEffectCounts()
    /// The player's own zero health. The app steps it each world tick.
    public var playerDeath = PlayerDeath()
    /// Living actors on the ground after a knock or a paralysis.
    public internal(set) var knockdowns = KnockdownTracker()
    /// The actors whose knock state was not `standing` at the last step.
    var fallenActors: Set<ReferenceKey> = []
    /// Knockdown commands raised between frames, run with the next frame's.
    var queuedKnockdownCommands: [RagdollCommand] = []
    /// Residents whose record death was applied since they loaded.
    var placedDeathsApplied: Set<ReferenceKey> = []
    /// The record pose the next activation of an actor starts from.
    var storedPoses: [ReferenceKey: RagdollStoredPose] = [:]
    /// The speed each dying actor's bodies keep when no hit force pushes them.
    var deathDrifts: [ReferenceKey: SIMD3<Float>] = [:]
    /// Where each ragdoll last put its actor.
    var followedBodies: [ReferenceKey: RagdollBodyPlace] = [:]
    /// The corpses a Reanimate effect raises, until they live.
    var corpseRises: [ReferenceKey: CorpseRise] = [:]

    public init(store: WorldStateStore, world: any RagdollSessionWorld, data: RagdollSessionData?) {
        self.store = store
        self.world = world
        loadDefinition = data?.loadDefinition
        loadCarriedModel = data?.loadCarriedModel
        deathSettings = data?.deathSettings ?? .vanilla
        playerDeath = PlayerDeath(settings: deathSettings)
        if data != nil {
            runtime = RagdollRuntime(seam: self)
        }
    }

    /// One frame: zero-health actors die, `events` hand off, live ragdolls step.
    /// The caller drains `events` every frame, so no backlog builds up.
    /// - Returns: what changes outside, such as `.actorDied` for each actor that died.
    public func advance(
        events: [String], controls: RagdollGraphControls, delta: Float
    ) -> [RagdollCommand] {
        guard let runtime else { return [] }
        clock += max(delta.isFinite ? delta : 0, 0)
        if events.contains(RagdollGraphNames.getUpEnd) {
            knockdowns.endGetUp(of: .player)
        }
        runtime.retainRagdolls(in: world.residentRagdollCells)
        trackWeapons()
        let recoveries = recoverFromBleedout(delta: delta)
        applyPlacedDeaths(runtime: runtime)
        let murders = killZeroHealthActors(runtime: runtime)
        RagdollDeathEffects(owner: self).removeExcessDead(runtime: runtime)
        for key in runtime.pendingHandOffs.sorted() {
            runtime.handleGraphEvents(events, on: key)
        }
        // A graph-driven death spawns its ragdoll frames later; keep its push until then.
        deathImpulses = deathImpulses.filter { runtime.pendingHandOffs.contains($0.key) }
        deathDrifts = deathDrifts.filter { runtime.pendingHandOffs.contains($0.key) }
        runtime.blendDuration = controls.blendDuration
            ?? HKBRigidBodyRagdollControlsModifier.vanillaBlendDuration
        runtime.motor = controls.powered.map(RagdollMotor.init)
        runtime.contactEvent = controls.contactEvent
        runtime.advance(by: delta)
        RagdollDeathEffects(owner: self).advanceSeveredHeads(by: delta)
        advanceCorpseRises(delta: delta, runtime: runtime)
        let knocks = advanceKnockdowns(delta: delta, runtime: runtime)
        return recoveries + murders + knocks + followBodies(runtime: runtime)
    }

    /// Rebuilt each frame, so a corpse whose cell unloaded stops being drawn as
    /// a ragdoll once its instance is gone.
    public func publishPoses() -> [RagdollCommand] {
        guard let runtime else { return [] }
        var commands: [RagdollCommand] = []
        let heads = RagdollDeathEffects(owner: self).severedHeadPoses()
        if !heads.isEmpty || hasPublishedHeads {
            commands.append(.publishSeveredHeads(heads))
            hasPublishedHeads = !heads.isEmpty
        }
        let hasPlayer = runtime.world.isRagdolling(.player)
        if hasPlayer || hasPublishedPlayerRagdoll {
            let bones = hasPlayer ? simulatedBones(of: .player, in: runtime) ?? [:] : [:]
            commands.append(.publishPlayerRagdoll(bones))
            hasPublishedPlayerRagdoll = !bones.isEmpty
        }
        let actors = runtime.world.ragdolls.filter { $0.key != .player }
        guard !actors.isEmpty || hasPublishedPoses else { return commands }
        var poses: [UInt32: [String: float4x4]] = [:]
        for entry in actors {
            guard
                let reference = ragdollActor(for: entry.key)?.reference,
                let bones = simulatedBones(of: entry.key, in: runtime)
            else { continue }
            poses[reference.rawValue] = bones
        }
        hasPublishedPoses = !poses.isEmpty
        return commands + [.publishPoses(poses)]
    }

    private func simulatedBones(
        of key: ReferenceKey, in runtime: RagdollRuntime
    ) -> [String: float4x4]? {
        guard
            let instance = runtime.world.ragdolls.first(where: { $0.key == key })?.instance,
            let actor = ragdollActor(for: key),
            let animated = world.animatedPose(of: key)
        else { return nil }
        let bones = instance.blendedBoneMatrices(
            animated: animated, worldToActor: actor.actorToWorld.inverse,
            weight: knockdowns.ragdollWeight(of: key)
        )
        drawnRagdollBones[key] = bones
        return bones
    }

    public func isDownedEssential(_ key: ReferenceKey) -> Bool {
        bleedout.contains(key)
    }

    /// The dead player's body falls as an NPC's does, pushed by the killing hit.
    public func dropPlayerBody() {
        guard let runtime else { return }
        if
            let hit = RagdollDeathEffects(owner: self).recentHit(on: .player),
            let feet = world.playerFeetPosition
        {
            let resident = RagdollResident(key: .player, position: feet)
            deathImpulses[.player] = RagdollDeathEffects(owner: self).impulse(of: hit, on: resident)
        }
        runtime.startFall(of: .player)
    }

    /// A load or the main menu brings the player back: alive, off the floor, and with a
    /// graph out of its death states. A living player's graph keeps its state. No corpse
    /// goes on rising in the world that loads.
    public func resetForLoad() {
        let fell = runtime.map {
            $0.world.isRagdolling(.player) || $0.pendingHandOffs.contains(.player)
        } ?? false
        let wasDown = playerDeath.phase != .alive || fell
        playerDeath.reset()
        runtime?.removeRagdoll(.player)
        deathImpulses[.player] = nil
        knockdowns.clearState(of: .player)
        triedDeaths = []
        resumeDyingTimes()
        forgetRises()
        if wasDown {
            world.restartPlayerGraph()
        }
    }

    /// A sweep, not a hook, because health reaches zero from several places.
    /// `noteZeroHealth(of:)` is true only for the call that killed the actor,
    /// so each murder is reported once. The last hit names the killer and pushes the body.
    private func killZeroHealthActors(runtime: RagdollRuntime) -> [RagdollCommand] {
        var murders: [RagdollCommand] = []
        for resident in world.ragdollResidents {
            let key = resident.key
            let wasTried = triedDeaths.contains(key)
            guard !runtime.isDead(key), wasTried || world.hasZeroHealth(key) else { continue }
            // A death that had to wait has lost its hit, and names the player as the killer.
            let hit = wasTried ? nil : RagdollDeathEffects(owner: self).recentHit(on: key)
            let killer = wasTried ? .player : hit?.attacker
            let outcome = world.zeroHealthOutcome(of: key, killer: killer)
            if outcome != .held, outcome != .deferred {
                triedDeaths.remove(key)
            }
            switch outcome {
            case .deferred:
                continue
            case .bleedsOut:
                if bleedout.enter(key) {
                    murders.append(.enterBleedout(key))
                }
                continue
            case .dies:
                bleedout.remove(key)
            }
            let deathEffects = RagdollDeathEffects(owner: self)
            deathImpulses[key] = hit.map { deathEffects.impulse(of: $0, on: resident) }
            guard runtime.noteZeroHealth(of: key, killer: killer) else { continue }
            murders.append(.actorDied(key))
            deathEffects.applyDeathEffects(to: key)
        }
        return murders
    }

    /// An essential or protected actor kneels once its health share falls to its ratio,
    /// before its health reaches zero.
    private func kneelBelowThreshold(_ key: ReferenceKey) -> [RagdollCommand] {
        guard
            !bleedout.contains(key), let fraction = world.healthFraction(of: key),
            // A healthy actor skips the threshold lookup, which reads its records.
            fraction < 1,
            fraction <= world.bleedoutThreshold(of: key) ?? deathSettings.bleedoutThreshold,
            world.zeroHealthOutcome(
                of: key,
                killer: RagdollDeathEffects(owner: self).recentHit(on: key)?.attacker
            ) == .bleedsOut,
            bleedout.enter(key)
        else { return [] }
        return [.enterBleedout(key)]
    }

    /// An actor whose cell unloaded stands up at once, so it does not kneel forever.
    private func recoverFromBleedout(delta: Float) -> [RagdollCommand] {
        let resident = Set(world.ragdollResidents.map(\.key))
        let unloaded = bleedout.seconds.keys.filter { !resident.contains($0) }.sorted()
        for key in unloaded {
            bleedout.remove(key)
        }
        for key in bleedout.seconds.keys.sorted() {
            let ratio = world.bleedoutThreshold(of: key) ?? deathSettings.bleedoutThreshold
            let regen = deathSettings.bleedoutRefill(threshold: ratio, delta: delta)
            world.refillInBleedout(share: regen, seconds: delta, of: key)
        }
        let recovered = bleedout.advance(
            by: delta, settings: deathSettings,
            held: { world.blocksBleedoutRecovery(of: $0) },
            recovered: { key in
                let ratio = world.bleedoutThreshold(of: key) ?? deathSettings.bleedoutThreshold
                let share = world.healthFraction(of: key) ?? 0
                return share >= ratio + deathSettings.bleedoutRecoverMargin
            }
        )
        return (unloaded + recovered).map { .leaveBleedout($0) }
    }

    func definition(for pose: RagdollActorPose) -> RagdollDefinition? {
        let path = pose.skeletonMeshPath
        guard !path.isEmpty else { return nil }
        let cacheKey = "\(path)@\(pose.scale)"
        guard !unresolvableSkeletons.contains(cacheKey) else { return nil }
        if let cached = definitions[cacheKey] {
            return cached
        }
        guard let definition = loadDefinition?(path, pose.skeleton, pose.scale) else {
            unresolvableSkeletons.insert(cacheKey)
            return nil
        }
        definitions[cacheKey] = definition
        return definition
    }

    func carriedBody(of model: ResolvedAttachment, scale: Float) -> CarriedModelBody? {
        let cacheKey = "\(model.modelPath)@\(scale)"
        if let cached = carriedModels[cacheKey] {
            return cached
        }
        let body = loadCarriedModel?(model.modelPath, scale)
        carriedModels[cacheKey] = .some(body)
        return body
    }
}

extension RagdollCoordinator: RagdollWorldSeam {
    public func ragdollDefinition(of key: ReferenceKey) -> RagdollDefinition? {
        world.ragdollPose(of: key).flatMap(definition(for:))
    }

    public func closestHitNodes(of key: ReferenceKey, to point: SIMD3<Float>) -> [String] {
        guard
            let pose = world.ragdollPose(of: key),
            let bone = definition(for: pose)?.closestBone(
                to: point, animatedBoneMatrices: pose.animatedBoneMatrices,
                actorToWorld: pose.actorToWorld
            )
        else { return [] }
        var nodes: [String] = []
        var index = bone.boneIndex
        while pose.skeleton.bones.indices.contains(index), nodes.count < pose.skeleton.boneCount {
            nodes.append(pose.skeleton.bones[index].name)
            index = pose.skeleton.parentIndices.indices.contains(index)
                ? pose.skeleton.parentIndices[index] : -1
        }
        return nodes
    }

    public func bodyStrike(on key: ReferenceKey, along line: RaySegment) -> ActorBodyStrike? {
        guard let pose = world.ragdollPose(of: key) else { return nil }
        var nearest = definition(for: pose)?.firstHit(
            along: line, animatedBoneMatrices: pose.animatedBoneMatrices,
            actorToWorld: pose.actorToWorld
        )
        var node = nearest?.node
        var shield: ShieldStrike?
        for (model, nodeInActor) in pose.carriedModels {
            guard
                let hit = carriedBody(of: model, scale: pose.scale)?
                    .firstHit(along: line, nodeToWorld: pose.actorToWorld * nodeInActor),
                nearest.map({ hit.distance < $0.distance }) ?? true
            else { continue }
            nearest = hit
            node = model.bone
            shield = model.isShield ? ShieldStrike(material: hit.material) : nil
        }
        guard let nearest else { return nearestBody(of: pose, to: line) }
        return ActorBodyStrike(
            position: line.origin + line.direction * nearest.distance, normal: nearest.normal,
            shield: shield, node: node.flatMap(pose.struckNode)
        )
    }

    /// The centre of the body part nearest the middle of `line`, for a line that meets none.
    private func nearestBody(of pose: RagdollActorPose, to line: RaySegment) -> ActorBodyStrike? {
        guard
            let bone = definition(for: pose)?.closestBone(
                to: line.origin + line.direction * line.maximumDistance / 2,
                animatedBoneMatrices: pose.animatedBoneMatrices, actorToWorld: pose.actorToWorld
            ),
            let body = RagdollPose(
                matrix: pose.actorToWorld * pose.animatedBoneMatrices[bone.boneIndex]
                    * bone.bindBoneInverse
            )
        else { return nil }
        return ActorBodyStrike(
            position: body.position + body.orientation.act(bone.body.centerOfMass),
            normal: -line.direction, node: pose.struckNode(bone.boneName)
        )
    }

    public func ragdollActor(for key: ReferenceKey) -> RagdollActor? {
        guard
            let pose = world.ragdollPose(of: key),
            let definition = definition(for: pose)
        else { return nil }
        let stored = storedPoses[key]?.boneMatrices(
            animated: pose.animatedBoneMatrices, parents: pose.skeleton.parentIndices,
            definition: definition
        )
        return RagdollActor(
            key: key,
            cell: pose.cell,
            reference: pose.reference,
            definition: definition,
            animatedBoneMatrices: stored ?? pose.animatedBoneMatrices,
            actorToWorld: pose.actorToWorld,
            velocity: deathDrifts[key] ?? .zero,
            impulse: deathImpulses[key] ?? .zero
        )
    }

    /// Only the player has a graph, so every NPC death takes the fallback.
    @discardableResult
    public func raiseRagdollEvent(_ name: String, on key: ReferenceKey) -> Bool {
        guard key == .player else { return false }
        return world.raisePlayerGraphEvent(name)
    }

    public var ragdollStepWorld: DynamicStepWorld {
        world.ragdollStepWorld
    }

    public func writeDeathState(
        _ state: ActorDeathState,
        for key: ReferenceKey,
        in cell: CellSceneLocation
    ) {
        store.set(state, for: key, in: cell)
    }

    public func deathState(of key: ReferenceKey) -> ActorDeathState? {
        store.component(ActorDeathState.self, for: key)
    }

    @discardableResult
    public func beginDying(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Int {
        world.beginDying(key, killer: killer, manner: manner)
    }

    @discardableResult
    public func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int {
        world.finishDeath(of: key, killer: killer)
    }

    public func hasLoadedBody(_ key: ReferenceKey) -> Bool {
        key == .player || world.ragdollResidents.contains { $0.key == key }
    }

    public func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation? {
        world.unloadedActorHome(of: key)
    }

    public func storeDyingAngles(of key: ReferenceKey, in cell: CellSceneLocation) {
        guard var transform = store.component(ReferenceTransformOverride.self, for: key)
        else { return }
        transform.placement = PlacedReference.Placement(
            position: transform.position,
            rotation: SIMD3(transform.tilt.x, 0, transform.rotation.z)
        )
        store.set(transform, for: key, in: cell)
    }
}

/// What the ragdoll coordinator is built from. Without collision models nothing
/// can ragdoll, but deaths still record.
public struct RagdollSessionData {
    let loadDefinition: RagdollCoordinator.DefinitionLoader?
    let loadCarriedModel: RagdollCoordinator.CarriedModelLoader?
    let deathSettings: DeathSettings

    /// `materials` says how the bodies of a ragdoll float.
    public init(
        collisionModels: NIFCollisionLibrary?, materials: MaterialTypeIndex? = nil,
        deathSettings: DeathSettings = .vanilla
    ) {
        self.init(
            loadDefinition: collisionModels.map {
                RagdollDefinitionLoading.definitionLoader($0, materials: materials)
            },
            loadCarriedModel: collisionModels.map { library in
                { path, scale in
                    attempt { try library.model(path: path) }.flatMap {
                        CarriedModelBody(model: $0, scale: scale, materials: materials)
                    }
                }
            },
            deathSettings: deathSettings
        )
    }

    init(
        loadDefinition: RagdollCoordinator.DefinitionLoader?,
        loadCarriedModel: RagdollCoordinator.CarriedModelLoader? = nil,
        deathSettings: DeathSettings = .vanilla
    ) {
        self.loadDefinition = loadDefinition
        self.loadCarriedModel = loadCarriedModel
        self.deathSettings = deathSettings
    }
}

extension RagdollCoordinator {
    public func advancePlayerDeath(
        by delta: Float, health: PlayerHealthSample
    ) -> [PlayerDeathCommand] {
        playerDeath.advance(by: delta, health: health)
    }
}

/// Builds ragdoll definitions from the collision models and an actor's skeleton.
enum RagdollDefinitionLoading {
    static func definitionLoader(
        _ library: NIFCollisionLibrary, materials: MaterialTypeIndex? = nil
    ) -> RagdollCoordinator.DefinitionLoader {
        { path, skeleton, scale in
            guard
                let model = attempt({ try library.model(path: path) }),
                let bind = attempt({
                    try SkeletonPoseMath.worldMatrices(
                        skeleton: skeleton, localPoses: skeleton.referencePose
                    )
                })
            else { return nil }
            return RagdollDefinition(
                model: model, boneNames: skeleton.boneNames, bindMatrices: bind, scale: scale,
                materials: materials
            )
        }
    }
}

/// What a death leaves besides the fall: the killing hit's push, the dropped weapon, a
/// severed head, and the removal of old bodies.
struct RagdollDeathEffects {
    let owner: RagdollCoordinator
}
