// The perception and combat half of the M16 real-data gate: a small world both
// runtimes share, over vanilla constants at a position the real mover produced.
// The synthetic `NPCAIAcceptanceChain` also drives navigation over invented
// geometry, which this gate does not need. It never reads the install itself.

@testable import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
@testable import OpenSkyProgressionInterface
import simd

@MainActor
final class NPCAIRealDataFight {
    let detection: DetectionSettings
    lazy var perception = PerceptionRuntime(settings: detection, world: self)
    private let combatSettings: CombatSettings
    private(set) lazy var combat = CombatLoopRuntime(settings: combatSettings, world: self)
    let actor: ReferenceKey

    var actorFeet: SIMD3<Float>
    var playerFeet = SIMD3<Float>()
    var blockSight = false
    var health: Float = 1
    /// The actor's combat style; nil fights on the base settings.
    var style: CombatStyleTuning?

    private(set) var packageResumes: [ReferenceKey] = []
    private(set) var visitedPhases: Set<CombatBehaviorPhase> = []
    private(set) var stepCount = 0
    private var hostility: [ReferenceKey: ActorHostility] = [:]

    init(
        detection: DetectionSettings,
        combat settings: CombatSettings,
        actor: ReferenceKey,
        actorFeet: SIMD3<Float>
    ) {
        self.actor = actor
        self.actorFeet = actorFeet
        self.detection = detection
        combatSettings = settings
        combat.behaviorSettings = .quick
    }

    var phase: CombatBehaviorPhase? {
        combat.phase(of: actor)
    }

    var detectionState: DetectionState {
        perception.state(observer: actor, target: .player).state
    }

    func setHostile(_ hostile: Bool) {
        combat.setHostility(hostile ? .hostile : .neutral, on: actor)
    }

    /// One fixed step of both clocks, combat first so perception describes the
    /// world the fight left behind — the same order the app advances them in.
    func frame() {
        stepCount += 1
        combat.advance(by: CombatLoopRuntime.fixedStepSeconds)
        perception.advance(by: CombatLoopRuntime.fixedStepSeconds)
        if let phase {
            visitedPhases.insert(phase)
        }
    }

    @discardableResult
    func run(frames: Int, until: () -> Bool) -> Bool {
        for _ in 0 ..< frames {
            if until() {
                return true
            }
            frame()
        }
        return until()
    }
}

extension NPCAIRealDataFight: PerceptionWorld {
    func perceptionObservers() -> [PerceptionObserver] {
        [PerceptionObserver(
            key: actor, feet: actorFeet, facing: 0, isExterior: false, name: "Resident"
        )]
    }

    func perceptionTargets() -> [PerceptionTarget] {
        [PerceptionTarget(key: .player, feet: playerFeet, gait: .run, name: "Player")]
    }

    func perceptionGroups() -> [PerceptionGroup] {
        combat.perceptionGroups
    }

    func perceptionHasLineOfSight(from _: SIMD3<Float>, to _: SIMD3<Float>) -> Bool {
        !blockSight
    }
}

extension NPCAIRealDataFight: NoCasterCombatWorld {
    var combatPlayer: MeleeAttacker {
        MeleeAttacker(key: .player, feet: playerFeet, facing: 0)
    }

    func combatActors() -> [CombatActorObservation] {
        [CombatActorObservation(key: actor, feet: actorFeet, name: "Resident")]
    }

    var combatGroups: any CombatGroupWorld {
        PerceivedCombatGroups(perception: perception)
    }

    func combatHostility(of key: ReferenceKey) -> ActorHostility {
        hostility[key] ?? .neutral
    }

    @discardableResult
    func setCombatHostility(_ value: ActorHostility, on key: ReferenceKey) -> Bool {
        guard hostility[key] != value else { return false }
        hostility[key] = value
        return true
    }

    @discardableResult
    func applyCombatDamage(_: Float, to _: ReferenceKey) -> Bool {
        true
    }

    func combatBlock(of _: ReferenceKey) -> MeleeBlockKind? {
        nil
    }

    func combatAwareness(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> CombatAwareness {
        let pair = perception.state(observer: observer, target: target)
        return CombatAwareness(state: pair.state, lastKnownPosition: pair.lastKnownPosition)
    }

    func combatHealthFraction(of _: ReferenceKey) -> Float {
        health
    }

    func combatWeapon(of _: ReferenceKey) -> MeleeWeaponProfile {
        .unarmed
    }

    func combatStyle(of key: ReferenceKey) -> CombatStyleTuning? {
        key == actor ? style : nil
    }

    /// No navmesh here, so the actor walks straight at whatever it was told to
    /// go to. The corridor half of the gate is the mover's own step over the
    /// real navmesh, which ran before this one and is asserted there.
    @discardableResult
    func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
        guard key == actor else { return false }
        actorFeet = point
        return true
    }

    func stopCombatMovement(of _: ReferenceKey) {}

    func resumeCombatPackage(for key: ReferenceKey) {
        packageResumes.append(key)
    }

    @discardableResult
    func raiseCombatEvent(_: String, on _: ReferenceKey?) -> Bool {
        false
    }

    @discardableResult
    func playCombatClip(_: CombatActorClip, on _: ReferenceKey) -> Bool {
        true
    }

    func writeCombatVariable(_: BehaviorVariableValue, named _: String) {}

    var combatTransients: CombatTransientCounts {
        .none
    }

    @discardableResult
    func trimCombatTransients(to _: CombatTransientLimits) -> CombatTransientCounts {
        CombatTransientCounts()
    }

    func despawnCombatTransients() {}

    func setCombatMusicActive(_: Bool) {}
}
