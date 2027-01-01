import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyCrime
import OpenSkyCrimeInterface
import OpenSkyDialogue
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CrimeActorsAdapter` reads from the session.
@MainActor
public protocol CrimeActorsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var scenes: any ScenePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CrimeWorldAdapter`, over its own narrow host.
public struct CrimeActorsAdapter {
    public let game: any CrimeActorsHost
}

extension CrimeActorsAdapter {
    public func actorsDetectingPlayer() -> [CrimeObserver] {
        guard let perception = game.perception.runtime else { return [] }
        let detecting = Set(perception.observersDetecting(.player))
        return game.actorWorld.combatActors()
            .filter { !$0.isDead && detecting.contains($0.key) }
            .map { CrimeObserver(key: $0.key, feet: $0.feet) }
    }

    public func livingActors() -> [CrimeObserver] {
        game.actorWorld.combatActors()
            .filter { !$0.isDead }
            .map { CrimeObserver(key: $0.key, feet: $0.feet) }
    }

    public func isDead(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: key)?.isDead == true
    }

    public func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> String? {
        "\(game.streamer.actors.moveActor(key, to: point))"
    }

    public func stopActor(_ key: ReferenceKey) {
        _ = game.streamer.stopActor(key)
    }

    public func startFlight(of criminal: ReferenceKey, from threat: ReferenceKey) {
        game.packages.startFlight(of: criminal, from: threat)
    }

    public func suspendPackage(for key: ReferenceKey) {
        game.packages.suspend(key)
    }

    public func resumePackage(for key: ReferenceKey) {
        game.packages.resume(key)
    }

    var isDialogueOpen: Bool {
        game.dialogueMenu.isOpen
    }

    var lastDialogueOutcome: String? {
        game.dialogue.lastOutcome
    }

    public func beginDialogue(with speaker: ReferenceKey) {
        game.dialogueMenu.begin(with: speaker)
    }

    /// The witness's rank with the player as scripts and `RELA` set it, else 0.
    func crimeFavourTerms(of witness: ReferenceKey, target: ReferenceKey?)
        -> CrimeFavourTerms?
    {
        guard let bridge = game.scripts.bridge, let flags = bridge.actorFlags(of: witness)
        else { return nil }
        let speech = ActorValueIdentity.index(named: "Speech").flatMap { index in
            game.actorWorld.actorValueHolder(for: .player).flatMap {
                game.actorValues.runtime?.value(at: index, on: $0)
            }
        }
        let placed = target.flatMap { game.streamer.referenceEntry(key: $0)?.placedReference }
        var terms = CrimeFavourTerms(
            witnessIsUnique: flags.contains(.unique),
            rank: bridge.relationshipRank(of: witness, toward: .player).flatMap(\.self) ?? 0,
            speech: speech ?? 0,
            targetFavourCost: placed?.details.favorCost ?? 0
        )
        terms.witnessHasAI = bridge.scriptedState(of: witness)
            .flag(ScriptedStateName.aiDisabled) != true
        terms.witnessIsSimple = flags.contains(.noFacialAnimation)
        return terms
    }
}
