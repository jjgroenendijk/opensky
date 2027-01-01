import OpenSkyActorPresentation
public import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CombatActorFactsAdapter` reads from the session.
@MainActor
public protocol CombatActorFactsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var cinematicCamera: any CinematicCameraPort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var mountWorld: any MountWorldPort { get }
    var perception: any PerceptionPort { get }
    var perks: any PerkPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatActorFactsAdapter {
    public let game: any CombatActorFactsHost
}

extension CombatActorFactsAdapter {
    var playerAttacker: MeleeAttacker? {
        guard let gameSession = game.gameSession else { return nil }
        let baseline = game.actorValues.runtime?.baseline(of: .player)
        var attacker = MeleeAttacker(
            key: .player,
            feet: gameSession.walkController.feetPosition,
            capsule: gameSession.walkController.capsule,
            facing: gameSession.freeFlyCamera.yaw,
            unarmedReach: baseline?.unarmedReach
        )
        attacker.isSwimming = gameSession.walkController.isSwimming
        attacker.refusesDraw = attacker.isSwimming && baseline?.drawsInWater == false
        attacker.inKillCamera = game.cinematicCamera.isPlaying
        let isSynced = gameSession.locomotion.graph?
            .variable(named: SyncedActionRefusal.syncedVariable)?.boolValue ?? false
        attacker.refusesActions = isSynced
        return attacker
    }

    func takesDamage(_ key: ReferenceKey) -> Bool {
        key != .player || game.actorValues.runtime?.godMode != true
    }

    var playerShooter: ProjectileShooter? {
        guard let gameSession = game.gameSession else { return nil }
        return ProjectileShooter(
            key: .player,
            origin: gameSession.freeFlyCamera.position,
            aim: gameSession.freeFlyCamera.forward,
            isFirstPerson: gameSession.movementMode != .thirdPerson,
            location: game.streamer.currentCellLocation
        )
    }

    public func residentActors() -> [CombatActorObservation] {
        game.actorWorld.combatActors()
    }

    public func residentActor(key: ReferenceKey) -> CombatActorObservation? {
        game.actorWorld.combatActor(key: key)
    }

    /// The nearest resident actor: the same selector the actor-value controls use.
    public func selectedActor() -> ReferenceKey? {
        game.actorWorld.nearestActorValueHolder()?.key
    }

    public func hostility(of key: ReferenceKey) -> ActorHostility {
        game.factions.hostility(of: key)
    }

    public func aggroRadius(of key: ReferenceKey) -> AggroRadius? {
        SensesReads(owner: self).aggroRadius(of: key)
    }

    @discardableResult
    public func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        game.factions.setHostility(hostility, on: key)
    }

    public func awareness(
        of observer: ReferenceKey,
        toward target: ReferenceKey
    ) -> CombatAwareness {
        SensesReads(owner: self).awareness(of: observer, toward: target)
    }

    public func actorValues(of key: ReferenceKey) -> ((Int32) -> Float?)? {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return nil }
        return { runtime.value(at: $0, on: holder) }
    }

    public func perkMultiplier(at entryPoint: PerkEntryPoint, on key: ReferenceKey) -> Float {
        game.perks.multiplier(at: entryPoint, on: key)
    }

    public func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        game.perks.modified(
            value,
            at: entryPoint,
            on: key,
            subjects: { _ in conditions.subjects },
            seams: conditions.seams
        )
    }

    public func perkChoices(
        at entryPoint: PerkEntryPoint,
        on key: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams: ConditionContext
    ) -> [PerkEntryPointChoice] {
        game.perks.choices(at: entryPoint, on: key, subjects: { _ in subjects }, seams: seams)
    }

    var isInInterior: Bool {
        game.streamer.interiorScene != nil
    }

    /// ZNAM after template inheritance, read through the load-order CSTY store.
    /// `packageStyle`, the running package's `CNAM`, comes before `ZNAM`. An actor with
    /// neither has the default style.
    public func combatStyle(
        of key: ReferenceKey, packageStyle: FormID? = nil
    ) -> CombatStyleTuning? {
        styleReader.combatStyle(of: key, packageStyle: packageStyle)
    }

    public func actorName(of key: ReferenceKey) -> String? {
        guard
            let holder = game.actorWorld.actorValueHolder(for: key),
            case let .actor(base) = holder.subject
        else { return nil }
        return game.actorWorld.displayName(of: key, base: base)
    }

    public func health(of key: ReferenceKey) -> (current: Float, maximum: Float)? {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return nil }
        return (runtime.current(of: holder).health, runtime.maximums(of: holder).health)
    }

    @discardableResult
    public func damageHealth(
        by amount: Float, of key: ReferenceKey,
        stages bridge: (any PapyrusWorldStateBridgePort)? = nil
    ) -> Bool {
        HealthDamage(owner: self).damageHealth(by: amount, of: key, stages: bridge)
    }

    public func baseActorValue(at index: Int32, of key: ReferenceKey) -> Float? {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return nil }
        return runtime.baseValue(at: index, on: holder)
    }

    public func damageActorValue(at index: Int32, by amount: Float, of key: ReferenceKey) {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return }
        runtime.damage(at: index, by: amount, on: holder)
    }

    public func ownsPerk(editorID: String, on key: ReferenceKey) -> Bool {
        PerkOwnership(owner: self).ownsPerk(editorID: editorID, on: key)
    }

    public func ownsPerkEntry(at entryPoint: PerkEntryPoint, on key: ReferenceKey) -> Bool {
        PerkOwnership(owner: self).ownsPerkEntry(at: entryPoint, on: key)
    }

    public func damageStamina(by amount: Float, of key: ReferenceKey) {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return }
        runtime.damage(.stamina, by: amount, on: holder)
    }

    public func payAttackStamina(_ cost: Float, of key: ReferenceKey) {
        guard let holder = game.actorWorld.actorValueHolder(for: key) else { return }
        game.actorValues.payAttackStamina(cost, on: holder)
    }

    public func referenceScale(of key: ReferenceKey) -> Float {
        let scale = game.worldState.component(ReferenceTransformOverride.self, for: key)?.scale
            ?? game.streamer.referenceEntry(key: key)?.placedActor?.scale ?? 1
        return scale.isFinite && scale > 0 ? scale : 1
    }

    public func pauseBowZoomStamina() {
        guard let runtime = game.actorValues.runtime else { return }
        runtime.pauseRegeneration(
            .stamina, on: .player, for: runtime.regeneration.bowZoomStaminaDelay
        )
    }

    public func level(of key: ReferenceKey) -> Int? {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: key)
        else { return nil }
        return runtime.baseline(of: holder).level
    }

    public func reaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction? {
        game.factions.reaction(of: observer, toward: target)
    }

    public func isHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool {
        game.factions.isHostile(observer, toward: target)
    }
}

extension CombatActorFactsAdapter {
    var styleReader: CombatStyleReader {
        CombatStyleReader(game: game)
    }
}

struct CombatStyleReader {
    let game: any CombatActorFactsHost

    /// The style set on the actor, else the running package's `CNAM`, else `ZNAM` after template
    /// inheritance, else the default object's style, read through the load-order CSTY store.
    func combatStyle(of key: ReferenceKey, packageStyle: FormID?) -> CombatStyleTuning? {
        guard
            case let .actor(base)? = game.actorWorld.actorValueHolder(for: key)?.subject,
            let resolver = game.combatRecords?.actorValueBaselines?
                .resolver,
            let records = game.combatRecords?.presentationRecords
        else { return nil }
        if
            let set = game.worldState.component(ReferenceCombatStyle.self, for: key),
            let style = records.combatStyles.record(set.style)
        {
            return CombatStyleTuning(style: style.record)
        }
        let link: FormID? = packageStyle ?? attempt {
            try resolver.templates
                .rolling(game.worldState.leveledRoll(
                    of: key, base: base, with: resolver.templates.leveling
                ))
                .resolveCombatStyle(base: base).value
        }
        let own = records.combatStyles.resolve(link, fromPlugin: resolver.pluginName)
        return (own ?? records.defaultCombatStyle).map { CombatStyleTuning(style: $0.record) }
    }
}

extension CombatActorFactsAdapter: CombatPerkReads {}

extension CombatActorFactsAdapter {
    var playerViewFOVYRadians: Float? {
        game.gameSession?.viewFOVYRadians
    }

    var playerViewAspect: Float? {
        game.gameSession?.renderer.drawableAspectRatio
    }

    var playerMount: ReferenceKey? {
        game.mountWorld.riddenMount
    }

    var playerLockedTarget: ReferenceKey? {
        game.mountWorld.riderLockedTarget
    }
}

extension CombatActorFactsAdapter {
    /// Reads an actor's aggro radius and awareness.
    struct SensesReads {
        let owner: CombatActorFactsAdapter

        func aggroRadius(of key: ReferenceKey) -> AggroRadius? {
            let game = owner.game
            guard let data = game.factions.profile(of: key)?.aiData, data.usesAggroRadiusBehavior
            else { return nil }
            return AggroRadius(
                warn: Float(data.warnDistance ?? 0),
                warnOrAttack: Float(data.warnOrAttackDistance ?? 0),
                attack: Float(data.attackDistance ?? 0),
                isOn: game.factions.aggroRadiusIsOn(of: key)
            )
        }

        func awareness(
            of observer: ReferenceKey,
            toward target: ReferenceKey
        ) -> CombatAwareness {
            let game = owner.game
            guard let runtime = game.perception.runtime else { return .unaware }
            let pair = runtime.state(observer: observer, target: target)
            return CombatAwareness(state: pair.state, lastKnownPosition: pair.lastKnownPosition)
        }
    }
}

extension CombatActorFactsAdapter {
    /// Which perks and perk entries an actor owns.
    struct PerkOwnership {
        let owner: CombatActorFactsAdapter
    }
}

extension CombatActorFactsAdapter.PerkOwnership {
    func ownsPerk(editorID: String, on key: ReferenceKey) -> Bool {
        guard
            let perk = owner.game.perks.runtime?.perks.perk(editorID: editorID),
            let owned = owner.game.perks.ownership(of: key)
        else { return false }
        return owned.contains(ReferenceKey(resolved: perk.id))
    }

    func ownsPerkEntry(at entryPoint: PerkEntryPoint, on key: ReferenceKey) -> Bool {
        guard
            let store = owner.game.perks.runtime?.perks,
            let owned = owner.game.perks.ownership(of: key)
        else { return false }
        return owned.contains { perk in
            store.perk(key: perk)?.effects.contains { $0.effect.entryPoint == entryPoint } ?? false
        }
    }
}

extension CombatActorFactsAdapter {
    /// Health damage, held at the actor's destruction stages.
    struct HealthDamage {
        let owner: CombatActorFactsAdapter
    }
}

extension CombatActorFactsAdapter.HealthDamage {
    func damageHealth(
        by amount: Float, of key: ReferenceKey,
        stages bridge: (any PapyrusWorldStateBridgePort)? = nil
    ) -> Bool {
        guard
            let runtime = owner.game.actorValues.runtime,
            let holder = owner.game.actorWorld.actorValueHolder(for: key)
        else { return false }
        let kept = key == .player ? owner.game.ragdoll.playerDeath.incomingDamageMult : 1
        runtime.damage(.health, by: amount * kept, on: holder)
        if amount > 0 {
            reachDestructionStages(key, holder: holder, runtime: runtime, bridge: bridge)
        }
        return true
    }

    /// An actor with `DEST` stages checks them after each hit, against base Health. A cap
    /// damage stage does not hold Health.
    private func reachDestructionStages(
        _ key: ReferenceKey, holder: ActorValueHolder, runtime: some ActorValueRuntimePort,
        bridge: (any PapyrusWorldStateBridgePort)?
    ) {
        guard
            let bridge,
            let index = ActorValueIdentity.index(named: "Health"),
            let base = runtime.baseValue(at: index, on: holder)
        else { return }
        bridge.reachActorDestructionStages(
            key, health: runtime.current(of: holder).health, baseHealth: base
        )
    }
}
