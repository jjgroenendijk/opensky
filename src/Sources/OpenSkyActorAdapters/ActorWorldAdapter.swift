// App side of `ActorValueCoordinator`: builds its runtime from the provider,
// steps regeneration on the world delta, publishes the HUD meters, and answers
// which actors are resident. The rules live in the coordinator
// (docs/opensky/core/coordinators.md).

import Foundation
public import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `ActorWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol ActorWorldHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var combat: any CombatPort { get }
    var hud: any HUDPort { get }
    var inventory: any InventoryPort { get }
    var journal: any JournalPort { get }
    var magic: any MagicPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
    var mapWorld: any MapWorldPort { get }
    var mounts: any MountPort { get }
}

/// What the breath and damaging-water steps read beside `ActorWorldHost`: the actor flags.
public protocol ActorBreathHost: AnyObject, SendableMetatype {
    var scripts: any ScriptPort { get }
    var audio: any AudioPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var packages: any PackagePort { get }
    var ragdoll: any RagdollPort { get }
    var storyWorld: any StoryWorldPort { get }
    var perks: any PerkPort { get }
}

/// What melee magnetism reads beside `ActorWorldHost`: whether a gamepad is on.
public protocol ActorGamepadHost: AnyObject, SendableMetatype {
    var menuRouter: any MenuRouterPort { get }
}

/// What dresses a teammate after a trade beside `ActorWorldHost`.
public protocol ActorDressHost: AnyObject, SendableMetatype {
    var inventoryWorld: any InventoryWorldPort { get }
}

/// What the actor names read beside `ActorWorldHost`: the quest alias display names.
public protocol ActorNamesHost: AnyObject, SendableMetatype {
    var messageWorld: any MessageWorldPort { get }
}

/// What the NPC stance reads beside `ActorWorldHost`: the actor graphs.
public protocol ActorStanceHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var vehicles: any VehiclePort { get }
}

/// Every host an `ActorWorldAdapter` reads, all one object.
public typealias ActorWorldHosts = ActorBreathHost & ActorDressHost & ActorGamepadHost &
    ActorNamesHost & ActorStanceHost & ActorWorldHost & EnabledActorsHost

/// Answers `ActorValueWorld` and the resident-actor reads from the streamer.
public final class ActorWorldAdapter {
    public let game: any ActorWorldHost
    let stance: any ActorStanceHost
    let gamepads: any ActorGamepadHost
    let dressing: any ActorDressHost
    let names: ActorDisplayNames
    let breathStep: ActorBreathStep
    let regeneration: ActorRegenerationReads
    let farAwayModels: ActorFarAwayModelStep
    let enabledActors: EnabledActorsStep
    /// `combatActors()` and what it was built from. A death, a move, or a residency
    /// change advances one of the revisions, so the next read builds it again.
    var actorList: (key: ActorListKey, actors: [CombatActorObservation])?

    public init(game: any ActorWorldHosts) {
        self.game = game
        stance = game
        gamepads = game
        dressing = game
        names = ActorDisplayNames(game: game)
        breathStep = ActorBreathStep(game: game)
        regeneration = ActorRegenerationReads(game: game)
        farAwayModels = ActorFarAwayModelStep(game: game)
        enabledActors = EnabledActorsStep(game: game)
    }

    // MARK: - Resident actors

    /// Nil when nothing resident answers to `key`, such as an actor evicted
    /// mid-swing.
    public func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        if key == .player {
            return .player
        }
        guard let placement = game.streamer.residentActorPlacement(key: key) else { return nil }
        return ActorValueHolder(
            key: key,
            subject: .actor(base: placement.base),
            cell: placement.cell
        )
    }

    /// Each pose is the NPC movement transform, then a stored override, then
    /// the placement.
    public func combatActors() -> [CombatActorObservation] {
        ActorRosterReads(owner: self).combatActors()
    }

    /// One resident actor from `combatActors()`, found by key in constant time.
    public func combatActor(key: ReferenceKey) -> CombatActorObservation? {
        let streamer = game.streamer
        guard let entry = streamer.residentActorEntry(key: key)
        else { return nil }
        return Observation(owner: self).observation(of: entry, in: streamer)
    }

    /// The FULL name of the actor `key` of `base` after template inheritance, its
    /// leveled template picked by its own roll, as the crosshair shows it.
    public func displayName(of key: ReferenceKey, base: FormID) -> String? {
        names.displayName(of: key, base: base)
    }

    public func questDisplayName(of key: ReferenceKey, baseName: String) -> String? {
        names.questDisplayName(of: key, baseName: baseName)
    }
}

extension ActorWorldAdapter: ActorValueWorld {
    public func regeneratingHolders() -> [ActorValueHolder] {
        var holders: [ActorValueHolder] = [.player]
        let streamer = game.streamer
        for entry in streamer.residentActorEntries() {
            guard
                let actor = entry.placedActor,
                game.worldState.component(ActorDeathState.self, for: entry.key)?.isDead != true
            else { continue }
            holders.append(ActorValueHolder(
                key: entry.key,
                subject: .actor(base: actor.base),
                cell: streamer.cellLocation(of: entry.key)
            ))
        }
        return holders
    }

    public func nearestActorValueHolder() -> ActorValueHolder? {
        let streamer = game.streamer
        guard
            let gameSession = game.gameSession,
            let entry = streamer.nearestActorEntry(to: gameSession.freeFlyCamera.position),
            let actor = entry.placedActor
        else { return nil }
        return ActorValueHolder(
            key: entry.key,
            subject: .actor(base: actor.base),
            cell: streamer.cellLocation(of: entry.key)
        )
    }

    public func isCasting(_ key: ReferenceKey) -> Bool {
        motion.isCasting(key)
    }

    public func isInCombat(_ key: ReferenceKey) -> Bool {
        motion.isInCombat(key)
    }

    public func isSneaking(_ key: ReferenceKey) -> Bool {
        // A rider does not sneak.
        stance.vehicles.core.mounts[key] == nil
            && stance.actorGraphWorld.graphs.isSneaking(key)
    }

    public func isSprinting(_ key: ReferenceKey) -> Bool {
        stance.actorGraphWorld.graphs.isSprinting(key)
    }

    public func playerSprintLoad() -> Float? {
        motion.playerSprintLoad()
    }

    public func setPlayerSprintAllowed(_ allowed: Bool) {
        motion.setPlayerSprintAllowed(allowed)
    }

    public func riddenHorse() -> ActorValueHolder? {
        ActorRosterReads(owner: self).riddenHorse()
    }

    public func isRiddenHorseSprinting() -> Bool {
        motion.isRiddenHorseSprinting()
    }

    public func setRiddenHorseSprintAllowed(_ allowed: Bool) {
        ActorRosterReads(owner: self).setRiddenHorseSprintAllowed(allowed)
    }

    public func playerCarriedWeight() -> Float? {
        ActorRosterReads(owner: self).playerCarriedWeight()
    }

    public func setPlayerOverencumbered(_ overencumbered: Bool) {
        motion.setPlayerOverencumbered(overencumbered)
    }
}

/// The inputs of `ActorWorldAdapter`'s per-reference names.
struct ReferenceNamesKey: Hashable {
    let rolls: UInt64
    let namesResolve: Bool
}

/// The inputs of one `ActorWorldAdapter.combatActors()` list.
struct ActorListKey: Hashable {
    let streamer: ObjectIdentifier
    let poses: UInt64
    let deltas: UInt64
    let namesResolve: Bool
}

extension ActorWorldAdapter: ActorWorldPort {}

/// The display-name caches of `ActorWorldAdapter`, one per session.
final class ActorDisplayNames {
    let game: any ActorWorldHosts
    /// NPC_ base raw FormID -> resolved FULL, or nil when none resolves.
    var baseNames: [LeveledActorRollKey: String?] = [:]
    /// Each reference's name, kept until a leveled roll is written or the strings load.
    var referenceNames: (key: ReferenceNamesKey, names: [ReferenceKey: String?])?

    init(game: any ActorWorldHosts) {
        self.game = game
    }

    func displayName(of key: ReferenceKey, base: FormID) -> String? {
        let namesKey = ReferenceNamesKey(
            rolls: game.worldState.revision(of: [.leveledRoll, .questDisplayName]),
            namesResolve: game.journal.strings != nil
        )
        if referenceNames?.key != namesKey {
            referenceNames = (namesKey, [:])
        }
        if let cached = referenceNames?.names[key] {
            return cached
        }
        let baseName = resolveDisplayName(of: key, base: base)
        let name = questDisplayName(of: key, baseName: baseName ?? "") ?? baseName
        referenceNames?.names[key] = .some(name)
        return name
    }

    /// Asks only for a reference that carries a name, so most reads stay cheap.
    func questDisplayName(of key: ReferenceKey, baseName: String) -> String? {
        guard game.worldState.component(QuestDisplayName.self, for: key) != nil else { return nil }
        return game.messageWorld.questDisplayName(of: key, baseName: baseName)
    }

    func resolveDisplayName(of key: ReferenceKey, base: FormID) -> String? {
        guard
            let templates = game.actorRecords?
                .actorValueBaselines?.resolver?.templates,
            let strings = game.journal.strings
        else { return nil }
        let roll = game.worldState.leveledRoll(of: key, base: base, with: templates.leveling)
        let rollKey = LeveledActorRollKey(base: base, roll: roll)
        if let cached = baseNames[rollKey] {
            return cached
        }
        let name = attempt { try templates.rolling(roll).resolveName(base: base) }
            .flatMap { strings.resolve($0.value) }
            .flatMap { $0.isEmpty ? nil : $0 }
        baseNames[rollKey] = .some(name)
        return name
    }
}

/// The player's combat, casting, sprint, and load reads of `ActorWorldAdapter`.
struct ActorPlayerMotion {
    let game: any ActorWorldHost

    func isCasting(_ key: ReferenceKey) -> Bool {
        game.magic.caster?.isCasting(key) == true
    }

    func isInCombat(_ key: ReferenceKey) -> Bool {
        guard let loop = game.combat.loop else { return false }
        return key == .player ? loop.isPlayerInCombat : loop.activity(of: key) != .notFighting
    }

    /// Standing still with the sprint key held costs nothing. A rider's horse sprints.
    func playerSprintLoad() -> Float? {
        guard
            !game.mounts.isActive,
            let status = game.gameSession?.locomotion.status,
            status.gait == .sprint,
            simd_length(status.horizontalVelocity) > 1
        else { return nil }
        guard let equipment = game.inventory.equipment, let items = game.combat.items
        else { return 0 }
        return equipment.equipped(on: .player).reduce(Float(0)) {
            $0 + (items.definition($1)?.weight ?? 0)
        }
    }

    func setPlayerSprintAllowed(_ allowed: Bool) {
        game.gameSession?.locomotion.isSprintAllowed = allowed
    }

    func isRiddenHorseSprinting() -> Bool {
        guard let drive = game.mounts.drive, drive.kind == .horse else { return false }
        return drive.motion.isSprinting && drive.motion.isMoving
    }

    func setPlayerOverencumbered(_ overencumbered: Bool) {
        game.gameSession?.locomotion.isRunAllowed = !overencumbered
        guard overencumbered else { return }
        game.hud.showNotification(
            game.mapWorld.text(game.mapWorld.records?.menuTexts["sOverEncumbered"])
                ?? "You are carrying too much to be able to run."
        )
    }
}

extension ActorWorldAdapter {
    var motion: ActorPlayerMotion {
        ActorPlayerMotion(game: game)
    }

    var hudMeters: ActorHUDMeters {
        ActorHUDMeters(game: game, world: self)
    }
}

/// The player's breath under water, for `ActorWorldAdapter`.
struct ActorBreathStep {
    let game: any ActorBreathHost & ActorWorldHost

    /// Drowning costs health once the breath runs out; the `Water Breathing` actor value
    /// above 0 and god mode keep the breath full.
    func advanceBreath(delta: Float, gameSession: GameSession) {
        guard delta > 0 else { return }
        let runtime = game.actorValues.runtime
        let status = gameSession.locomotion.status
        let walk = gameSession.walkController
        let submerged = gameSession.movementMode.isPlayerControlled
            && PlayerBreath.isSubmerged(
                feetZ: walk.feetPosition.z, bodyHeight: walk.capsule.height,
                waterSurface: status.waterSurfaceHeight
            )
        let waterBreathing = ActorValueIdentity.index(named: "Water Breathing")
            .flatMap { runtime?.value(at: $0, on: .player) }
            .map { $0 > 0 } ?? false
        let baseHealth = ActorValueIdentity.index(named: "Health")
            .flatMap { runtime?.baseValue(at: $0, on: .player) } ?? 0
        let damage = gameSession.motion.breath.advance(
            seconds: delta, submerged: submerged,
            keepsBreath: waterBreathing || runtime?.godMode == true, baseHealth: baseHealth
        )
        if damage > 0 {
            game.combat.applyHealthDamage(damage, to: .player, attacker: nil)
            game.combat.reactToPain(.player, cause: .drowning)
        }
    }

    /// Every actor wet in damaging water loses its damage each second, then reacts to
    /// the pain. God mode keeps the player whole (docs/skyrim/world/walk-mode.md).
    func advanceDamagingWater(
        delta: Float,
        actors: [CombatActorObservation],
        marks: inout [ReferenceKey: ActorWaterMark],
        holder: (ReferenceKey) -> ActorValueHolder?
    ) {
        guard delta > 0 else { return }
        let runtime = game.actorValues.runtime
        let waterWalking = ActorValueIdentity.index(named: "Water Walking")
        for actor in actors where !actor.isDead {
            let water = game.streamer.collision.water(at: actor.feet)
            marks[actor.key] = water.map {
                ActorWaterMark(
                    isWet: $0.wets(
                        feet: actor.feet.z, height: actor.capsule.height * actor.scale
                    ),
                    isDangerousCell: $0.isDangerousCell
                )
            }
            guard let water else { continue }
            let walks = waterWalking.flatMap { index in
                holder(actor.key)
                    .flatMap { runtime?.value(at: index, on: $0) }
            }.map { $0 > 0 } ?? false
            let loss = DamagingWater.loss(
                wetness: (water.surface - actor.feet.z, actor.capsule.height),
                damagePerSecond: water.damagePerSecond, seconds: delta, walksOnWater: walks
            )
            guard loss > 0 else { continue }
            let flags = game.scripts.bridge?.actorFlags(of: actor.key) ?? []
            let spared = DamagingWater.spares(DamagingWater.Actor(
                isPlayer: actor.key == .player, godMode: runtime?.godMode == true,
                invulnerable: flags.contains(.invulnerable), ghost: flags.contains(.ghost),
                inKillMove: game.combat.isInKillMove(actor.key)
            ))
            if !spared {
                game.combat.applyEnvironmentDamage(loss, to: actor.key)
            }
            game.combat.reactToPain(actor.key, cause: .damagingWater)
        }
    }
}

/// The HUD's health, magicka, and stamina meters, for `ActorWorldAdapter`.
struct ActorHUDMeters {
    let game: any ActorWorldHost
    let world: any ActorValueWorld & ActorWorldPort

    func publishHUDMeters(gameSession: GameSession?) {
        guard let gameSession, game.hud.isLoaded, let runtime = game.actorValues.runtime else {
            return
        }
        var meters = runtime.fractions(of: .player)
        if let horse = world.riddenHorse() {
            meters.stamina = runtime.fractions(of: horse).stamina
        }
        let enemy = game.hud.shows(.enemyHealth)
            ? engagedEnemyHealth(runtime: runtime, gameSession: gameSession) : nil
        game.hud.publishMeters(meters, enemy: enemy)
    }

    private func engagedEnemyHealth(
        runtime: any ActorValueRuntimePort, gameSession: GameSession
    ) -> HUDEnemyHealth? {
        guard
            let actor = game.combat.engagedEnemy(playerFeet: gameSession.freeFlyCamera.position),
            let holder = world.actorValueHolder(for: actor.key)
        else { return nil }
        let name = game.streamer.residentActorPlacement(key: actor.key)
            .flatMap { world.displayName(of: actor.key, base: $0.base) } ?? ""
        return HUDEnemyHealth(name: name, health: runtime.fractions(of: holder).health)
    }
}

extension ActorWorldAdapter {
    /// Reads the combat actors, the ridden horse, and the player's carried weight.
    struct ActorRosterReads {
        let owner: ActorWorldAdapter

        func combatActors() -> [CombatActorObservation] {
            let game = owner.game
            let streamer = game.streamer
            let key = ActorListKey(
                streamer: ObjectIdentifier(streamer),
                poses: streamer.actorPoseRevision,
                deltas: game.worldState.deltaRevision,
                namesResolve: game.journal.strings != nil
            )
            if let actorList = owner.actorList, actorList.key == key {
                return actorList.actors
            }
            let observing = ActorWorldAdapter.Observation(owner: owner)
            let actors = streamer.residentActorEntries()
                .compactMap { observing.observation(of: $0, in: streamer) }
            owner.actorList = (key, actors)
            return actors
        }

        func riddenHorse() -> ActorValueHolder? {
            let game = owner.game
            guard let drive = game.mounts.drive, drive.kind == .horse else { return nil }
            return owner.actorValueHolder(for: drive.mount)
        }

        func setRiddenHorseSprintAllowed(_ allowed: Bool) {
            let game = owner.game
            game.mounts.allowRiddenHorseSprint(allowed)
        }

        func playerCarriedWeight() -> Float? {
            let game = owner.game
            return game.inventory.runtime == nil ? nil : game.inventory.armourWeights
                .playerCarriedWeight
        }
    }
}

extension ActorWorldAdapter {
    /// Builds what an actor observes.
    struct Observation {
        let owner: ActorWorldAdapter
    }
}

extension ActorWorldAdapter.Observation {
    func observation(
        of entry: RuntimeReferenceEntry, in streamer: any CellStreamerPort
    ) -> CombatActorObservation? {
        guard let actor = entry.placedActor else { return nil }
        let worldState = owner.game.worldState
        let moved = streamer.npcTransform(for: entry.key)
            ?? worldState.component(ReferenceTransformOverride.self, for: entry.key)
        var observation = CombatActorObservation(
            key: entry.key,
            feet: moved?.position ?? actor.placement.position,
            heading: moved?.rotation.z ?? actor.placement.rotation.z,
            scale: actor.scale,
            isDead: worldState.component(ActorDeathState.self, for: entry.key)?.isDead
                ?? false,
            label: owner.displayName(of: entry.key, base: actor.base).map(ActorLabel.init)
                ?? ActorLabel(key: entry.key, base: actor.base)
        )
        let baseline = owner.actorValueHolder(for: entry.key)
            .flatMap { owner.game.actorValues.runtime?.baseline(of: $0) }
        observation.unarmedReach = baseline?.unarmedReach
        observation.isSwimming = streamer.npcMovement.isSwimming(entry.key)
        let graphWorld = owner.stance.actorGraphWorld
        observation.refusesDraw = observation.isSwimming && baseline?.drawsInWater == false
            || graphWorld.graphs.isStarting(entry.key) && graphWorld.canRunGraph(entry.key)
        return observation
    }
}
