import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageActsAdapter` reads from the session.
@MainActor
public protocol AIPackageActsHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var headTracking: any HeadTrackingPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIPackageActsAdapter {
    public let game: any AIPackageActsHost
    let packageMoves: AIPackageMovesAdapter
    public let navigation: AINavigationAdapter
    let shout: AIPackageShoutAdapter
    let doorLocks: OwnerDoorLocksAdapter
    let finder: AIPackageFindAdapter
    let greeter: AIPackageGreetAdapter
    let weapon: AIPackageWeaponAdapter
}

extension AIPackageActsAdapter {
    public func stopPackageActor(_ actor: ReferenceKey) {
        _ = navigation.stopActor(actor)
    }

    public func packageAction(_ action: PackageAction, actor: ReferenceKey) -> PackageActionResult {
        switch action {
        case let .setDoorsLocked(locked, warns, _, _):
            doorLocks.setDoorsLocked(locked, warns: warns, owner: actor)
        case let .find(selector, center, radius, searchesOwnInventory):
            .found(finder.find(
                selector, for: actor, around: center, radius: radius,
                searchesOwnInventory: searchesOwnInventory
            ))
        case let .activate(target):
            activate(target, by: actor)
        case let .take(find):
            take(find, by: actor)
        case let .say(topic, target):
            say(topic, speaker: actor, to: target)
        case let .forceGreet(topic):
            greeter.greet(actor, topic: topic)
        case let .talk(target):
            talk(to: target, from: actor)
        case let .threaten(intruder):
            speech.threaten(intruder, from: actor)
        case let .warn(intruder):
            warn(intruder, from: actor)
        case let .endWarning(intruder, sheathes):
            speech.endWarning(of: intruder, from: actor, sheathes: sheathes)
        default:
            stanceAction(action, actor: actor) ?? combatAction(action, actor: actor)
        }
    }

    private func combatAction(_ action: PackageAction, actor: ReferenceKey) -> PackageActionResult {
        guard let bridge = game.scripts.bridge else { return .failed }
        switch action {
        case let .attack(target):
            return bridge.startActorCombat(actor, target: target) ? .done : .failed
        case let .cast(selector, target):
            guard let spell = selector.flatMap(references.selectedForm) else { return .failed }
            // A refused cast is no failure (docs/skyrim/ai/package-schedules.md#a-step-that-fails).
            return bridge.castSpell(spell, from: actor, at: target, blame: nil)
                ? .done : .retry(afterSeconds: 0)
        case let .shout(selector, target, options):
            return shout.shout(
                AIPackageShoutAdapter.Request(selector: selector, target: target, options: options),
                by: actor, namedSpell: references.shoutSpell(for:),
                aimPoint: references.shoutAimPoint(of:)
            )
        default:
            return .failed
        }
    }

    public func activate(_ target: ReferenceKey, by actor: ReferenceKey) -> PackageActionResult {
        guard let bridge = game.scripts.bridge else { return .failed }
        let stack = game.streamer.referenceEntry(key: target)?.placedReference?.itemCount ?? 1
        _ = bridge.activate(target, by: actor, togglesOpen: true)
        return .activated(count: max(1, Int(stack)))
    }

    /// An item of a holder moves straight into the actor's inventory, with its whole count.
    func take(_ find: PackageFind, by actor: ReferenceKey) -> PackageActionResult {
        guard let item = find.item else { return pickUp(find.reference, by: actor) }
        let items = game.inventory.scriptItems
        guard
            let count = items.scriptItemCount(item, in: find.reference), count > 0,
            game.inventoryWorld.run(items.scriptRemoveItem(
                item, count: count, from: find.reference, to: actor
            ))
        else { return .failed }
        return .activated(count: Int(count))
    }

    /// The item moves into the actor's inventory and leaves the world.
    public func pickUp(_ item: ReferenceKey, by actor: ReferenceKey) -> PackageActionResult {
        guard
            let bridge = game.scripts.bridge,
            let entry = game.streamer.referenceEntry(key: item),
            let reference = entry.placedReference
        else { return .failed }
        let count = max(1, reference.itemCount ?? 1)
        guard
            game.inventory.scriptItems.scriptAddItem(reference.base, count: count, to: actor)
        else { return .failed }
        _ = bridge.write(ReferenceDeletionState.deleted.erased, for: item)
        return .activated(count: Int(count))
    }

    /// The graph events that draw and sheathe the weapon.
    public static let drawWeaponEvent = "WeapEquip"
    public static let sheatheWeaponEvent = "Unequip"

    /// An actor whose combat override package runs is held out of the fight, so it
    /// still counts as fighting while it stays hostile.
    public func packageSituations(of actors: [ReferenceKey]) -> [ReferenceKey: PackageSituation] {
        Situations(game: game).packageSituations(of: actors)
    }

    public func say(
        _ topic: FormID?, speaker: ReferenceKey, to target: ReferenceKey?
    ) -> PackageActionResult {
        speech.say(topic, speaker: speaker, to: target)
    }

    public func talk(to target: ReferenceKey, from actor: ReferenceKey) -> PackageActionResult {
        speech.talk(to: target, from: actor)
    }

    public func warn(_ intruder: ReferenceKey, from guardKey: ReferenceKey) -> PackageActionResult {
        speech.warn(intruder, from: guardKey)
    }

    var speech: Speech {
        Speech(game: game, greeter: greeter)
    }

    /// The acts that speak, greet, look, or draw and sheathe for a guard.
    struct Speech {
        let game: any AIPackageActsHost
        let greeter: AIPackageGreetAdapter
    }
}

extension AIPackageActsAdapter.Speech {
    /// Picks one line of the topic and runs its script parts, with no sound.
    func respond(to topic: FormID, speaker: ReferenceKey) -> FormID? {
        guard
            let runtime = game.dialogue.runtime,
            let offer = runtime.topics(linked: [topic], speaker: speaker).offers.first,
            attempt({ try runtime.choose(offer.info, speaker: speaker) }) != nil
        else { return nil }
        return offer.info
    }

    /// One line of the topic, chosen as a scene chooses it, voiced and subtitled.
    func say(
        _ topic: FormID?, speaker: ReferenceKey, to target: ReferenceKey?
    ) -> PackageActionResult {
        guard
            let topic, let line = respond(to: topic, speaker: speaker),
            let info = game.dialogue.runtime?.dialogue.info(line)
        else { return .failed }
        let seconds = game.storyWorld.lineDuration(of: info, speaker: speaker)
            ?? PackageActionResult.unvoicedLineSeconds
        game.storyWorld.speak(
            info: line, speaker: speaker, lookAt: target, seconds: seconds
        )
        return .lasts(seconds: seconds)
    }

    /// DialogueActivate: with the player, the actor has walked up and opens the
    /// conversation; with an NPC,
    /// it sends `ADIA` and waits for a quest to answer, and the social pass walks it to
    /// the partner (docs/skyrim/dialogue/random-conversations.md#the-dialogueactivate-procedure).
    func talk(to target: ReferenceKey, from actor: ReferenceKey) -> PackageActionResult {
        if target == .player {
            game.headTracking.setLookTarget(.player, for: actor, dialogue: true)
            return greeter.greet(actor, topic: nil)
        }
        guard
            game.actorWorld.combatActors().contains(where: { $0.key == target && !$0.isDead }),
            game.storyWorld.requestConversation(speaker: actor, partner: target)
        else { return .failed }
        return .lasts(seconds: Float(SocialLimits.dialogueActivateAnswerSeconds))
    }

    /// The guard draws its weapon and holds its head on the intruder.
    func threaten(_ intruder: ReferenceKey, from guardKey: ReferenceKey) -> PackageActionResult {
        _ = game.actorGraphWorld.graphs.raise(AIPackageActsAdapter.drawWeaponEvent, on: guardKey)
        return watch(intruder, from: guardKey)
    }

    func watch(_ intruder: ReferenceKey, from guardKey: ReferenceKey) -> PackageActionResult {
        game.headTracking.setWarningLookTarget(intruder, for: guardKey, seconds: nil)
        return .done
    }

    /// The guard says a trespass line, when the load order has one it may say now.
    /// Without one the warning still counts.
    func warn(_ intruder: ReferenceKey, from guardKey: ReferenceKey) -> PackageActionResult {
        guard
            let seconds = game.storyWorld.sayTopic("TRES", speaker: guardKey, lookAt: intruder)
        else { return .done }
        return .lasts(seconds: seconds)
    }

    func endWarning(
        of intruder: ReferenceKey, from guardKey: ReferenceKey, sheathes: Bool
    ) -> PackageActionResult {
        if sheathes {
            _ = game.actorGraphWorld.graphs
                .raise(AIPackageActsAdapter.sheatheWeaponEvent, on: guardKey)
        }
        game.streamer.releaseActorFacing(guardKey)
        game.headTracking.setWarningLookTarget(
            intruder, for: guardKey, seconds: PackageProcedureMachine.guardLookSeconds
        )
        return .done
    }
}

extension AIPackageActsAdapter {
    /// What each package actor's surroundings hold: the dead, and those who fight.
    struct Situations {
        let game: any AIPackageActsHost

        /// An actor whose combat override package runs is held out of the fight, so it
        /// still counts as fighting while it stays hostile.
        func packageSituations(of actors: [ReferenceKey]) -> [ReferenceKey: PackageSituation] {
            let loop = game.combat.loop
            let observations = game.actorWorld.combatActors().map { actor in
                let engaged = loop?.phase(of: actor.key)?.isEngaged == true
                let held = game.packages.runtime?.source(for: actor.key) == .situation(.combat)
                    && game.combat.combatHostility(of: actor.key) == .hostile
                return PackageSituationObservation(
                    key: actor.key, position: actor.feet, isDead: actor.isDead,
                    isFighting: !actor.isDead && (engaged || held)
                )
            }
            return PackageSituationScan.situations(of: actors, observations: observations)
        }
    }
}
