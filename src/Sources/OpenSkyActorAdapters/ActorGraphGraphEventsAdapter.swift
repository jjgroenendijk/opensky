import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
public import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `ActorGraphGraphEventsAdapter` reads from the session.
@MainActor
public protocol ActorGraphGraphEventsHost: AnyObject, SendableMetatype {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var inventory: any InventoryPort { get }
    var dragonFlight: any DragonFlightPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var actorRecords: (any ActorRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `ActorGraphWorldAdapter`, over its own narrow host.
public struct ActorGraphGraphEventsAdapter {
    public let game: any ActorGraphGraphEventsHost
    public let state: ActorGraphPartState
    /// Hears an NPC's `Voice_SpellFire_Event`; nil in a session without magic.
    public var voice: (any MagicShoutVoicePort)?
}

extension ActorGraphGraphEventsAdapter {
    /// The moment of the activate action that uses the door.
    private static let activationDone = "ActivationDone"

    public func actorGraphFired(_ name: String, from actor: ReferenceKey) {
        for name in HitFrameEvent.scriptNames(of: name) {
            game.gameSession?.animationEvents?.handle(name, from: actor)
            game.vehicleWorld.handleBodyEvent(name, from: actor)
            game.idleWorld.handleFurnitureEvent(name, from: actor)
            game.scripts.runtime?.queueAnimationEvent(sender: actor, name: name)
        }
        if let event = game.idleWorld.idles.eventChanges(for: actor).engineEvent(name) {
            engineEventFired(event, from: actor)
        }
        guard
            let feet = game.actorWorld.combatActor(key: actor)?.feet,
            let footsteps = game.gameSession?.footstepDirector
        else { return }
        footsteps.handleActorGraphEvents(
            [name], gait: state.gaits[actor] ?? .walk, position: feet,
            surface: (
                game.actorPlayback(for: actor)?.armorAddons.footstepArmatures ?? [],
                state.groundMaterials[actor]
            )
        )
    }

    /// One event under the vanilla name of the action it asks for.
    private func engineEventFired(_ event: String, from actor: ReferenceKey) {
        game.dragonFlight.handle(event, from: actor)
        game.combat.loop?.hearGraphEvent(event, from: actor)
        voice?.hearNPCGraphEvent(event, from: actor)
        if event.caseInsensitiveCompare(Self.activationDone) == .orderedSame {
            game.streamer.actors.noteActivationDone(actor)
        }
    }

    public func graphBase(of actor: ReferenceKey, base: FormID) -> ActorGraphBase? {
        guard let resolver = game.actorRecords?.actorValueBaselines?.resolver else { return nil }
        let roll = game.worldState.leveledRoll(
            of: actor, base: base, with: resolver.templates.leveling
        )
        let key = LeveledActorRollKey(base: base, roll: roll)
        if let cached = state.graphBases[key] {
            return cached
        }
        let identity = ActorIdentityRecords(resolver: resolver)
        let race = identity.race(ofBase: base, roll: roll).flatMap { identity.races[$0.rawValue] }
        let graphs = race?.details.behaviorGraphs
        let appearance = attempt { try resolver.templates.rolling(roll).resolve(base: base) }
        let female = appearance?.isFemale.value ?? false
        // ACBS 0x80000 runs the other sex's graph.
        let graphFemale = female != (appearance?.usesOppositeSexAnimations ?? false)
        let project = { (isFemale: Bool) -> String? in
            ((isFemale ? graphs?.female : nil) ?? graphs?.male)
                .map { ActorGraphCore.projectPath(modelPath: $0.path) }
        }
        let weight = appearance?.weight ?? ResolvedActorAppearance.defaultWeight
        let graphBase = ActorGraphBase(
            path: project(graphFemale), idleProject: project(female), weight: weight
        )
        state.graphBases[key] = graphBase
        return graphBase
    }

    func wornWeaponAdjust(of actor: ReferenceKey) -> Float {
        game.actorPlayback(for: actor)?.weaponAdjust ?? 0
    }

    /// The behaviour file whose idle trees a loaded NPC uses.
    public func rootBehavior(of actor: ReferenceKey) -> String? {
        guard
            let placed = game.streamer.residentActorEntry(key: actor)?.placedActor,
            let project = graphBase(of: actor, base: placed.base)?.idleProject
        else { return nil }
        return game.actorRecords?.rootBehaviors[project]
    }

    /// The project its graph runs, so an actor with the other sex's graph moves by its data.
    public func animationProject(of actor: ReferenceKey) -> String? {
        guard let placed = game.streamer.residentActorEntry(key: actor)?.placedActor else {
            return nil
        }
        return graphBase(of: actor, base: placed.base)?.path.map(SpeedSampleTable.key(forFile:))
    }

    public func actorSoundSources() -> [ActorSoundSource] {
        ActorGraphSoundReads(game: game, state: state).actorSoundSources()
    }
}

/// The sounds each resident actor makes, for `ActorGraphGraphEventsAdapter`.
struct ActorGraphSoundReads {
    let game: any ActorGraphGraphEventsHost
    let state: ActorGraphPartState

    func actorSoundSources() -> [ActorSoundSource] {
        let streamer = game.streamer
        let actors: [ActorSoundSource] = game.actorWorld.combatActors().compactMap { actor in
            guard
                let base = streamer.residentActorEntry(key: actor.key)?.placedActor?.base
            else { return nil }
            let unconscious = game.worldState
                .component(ScriptedReferenceState.self, for: actor.key)?
                .flag(ScriptedStateName.unconscious) == true
            var source = ActorSoundSource(
                key: actor.key, position: actor.feet, sounds: sounds(of: actor.key, base: base),
                isConscious: !actor.isDead && !unconscious
            )
            source.weaponLoops = weaponLoops(of: actor.key)
            source.isAlive = !actor.isDead
            return source.loops.isEmpty && source.sounds.types.isEmpty ? nil : source
        }
        return actors + [playerSoundSource()].compactMap(\.self)
    }

    /// The player makes no `CSDT` sounds of its own, only its weapons' loops.
    private func playerSoundSource() -> ActorSoundSource? {
        let loops = weaponLoops(of: .player)
        guard !loops.isEmpty, let feet = game.gameSession?.locomotion.status.feetPosition
        else { return nil }
        var source = ActorSoundSource(
            key: .player,
            position: feet,
            sounds: .none,
            isConscious: true
        )
        source.weaponLoops = loops
        return source
    }

    /// The `UNAM` loops of the weapons in both hands.
    private func weaponLoops(of key: ReferenceKey) -> [FormID] {
        let items = game.combat.items
        return [false, true].compactMap { leftHand in
            let held: FormID?? = game.inventory.scriptItems
                .scriptEquippedWeapon(on: key, leftHand: leftHand)
            return held.flatMap(\.self).flatMap { items?.weapon($0)?.details.equippedLoopSound }
        }
    }

    /// The sound types of the actor's own NPC_ record, the leaf of its leveled lists.
    private func sounds(of key: ReferenceKey, base: FormID) -> ActorSounds {
        guard let resolver = game.actorRecords?.actorValueBaselines?.resolver else { return .none }
        let templates = resolver.templates
        let roll = game.worldState.leveledRoll(of: key, base: base, with: templates.leveling)
        let cacheKey = LeveledActorRollKey(base: base, roll: roll)
        if let cached = state.actorSounds[cacheKey] {
            return cached
        }
        let chain = attempt { try templates.rolling(roll).resolve(base: base).chain } ?? []
        let npc = chain.lazy.compactMap { link -> FormID? in
            if case let .npc(id) = link {
                return id
            }
            return nil
        }.first ?? base
        let sounds = ActorSounds.of(npc) { id in
            templates.actors[id.rawValue].map {
                // ACBS 0x100 marks sounds of its own; without it, `CSCR` gives them.
                ActorSoundRecord(
                    inheritsFrom: $0.flags.contains(.ownsCreatureSounds)
                        ? nil : $0.details.inheritsSoundsFrom,
                    types: $0.details.soundTypes
                )
            }
        }
        state.actorSounds[cacheKey] = sounds
        return sounds
    }
}
