// Scene actors: an actor is in one scene at a time. Its behaviour flags are in
// `SceneRuntimeActorEvents.swift`. Rules from <https://ck.uesp.net/wiki/Category:Scenes> ("Actors
// in Scenes") and the Scenes Tab page ("Actor Behavior"). See docs/skyrim/dialogue/scenes.md.

import Foundation
import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyWorldState

/// What a scene actor does now. The host answers it each tick.
nonisolated public struct SceneActorStatus: OptionSet, Equatable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// Dead, or raised from the dead by a spell.
    public static let dead = SceneActorStatus(rawValue: 0x01)
    /// In combat or searching after it, as `IsInCombat` reads it.
    public static let inCombat = SceneActorStatus(rawValue: 0x02)
    /// In the dialogue menu with the player.
    public static let inPlayerDialogue = SceneActorStatus(rawValue: 0x04)
    /// Watching a fight; the scene's observe-combat flags decide.
    public static let observingCombat = SceneActorStatus(rawValue: 0x08)
    /// A speaker walking to its random conversation partner. The scene always waits.
    public static let walkingToPartner = SceneActorStatus(rawValue: 0x10)
    /// More than 3000 units from the player. A waiting conversation scene stops for it.
    public static let farFromPlayer = SceneActorStatus(rawValue: 0x20)
    /// Its package does not allow conversation (`PKDT` interrupt flag 0x02).
    public static let talkForbidden = SceneActorStatus(rawValue: 0x40)
    /// Part way into or out of a seat or a bed.
    public static let changingSeat = SceneActorStatus(rawValue: 0x80)
    /// Disabled or deleted. Its actions are done at their start.
    public static let disabled = SceneActorStatus(rawValue: 0x100)
    /// The alias holds a reference that is no actor, so it runs no package.
    public static let notAnActor = SceneActorStatus(rawValue: 0x200)
    /// Its countdown with the player runs, also while it greets the player.
    public static let countsDown = SceneActorStatus(rawValue: 0x400)
    /// Paralysed, knocked down, or unconscious.
    public static let helpless = SceneActorStatus(rawValue: 0x800)
    public static let asleep = SceneActorStatus(rawValue: 0x1000)
}

@MainActor
extension SceneRuntime {
    /// The actors of `entry` whose alias is filled, with their record entry.
    func filledActors(of entry: CatalogScene) -> [(actor: SceneActor, reference: ReferenceKey)] {
        guard let quest = entry.quest else { return [] }
        return entry.scene.actors.compactMap { actor in
            guard
                actor.aliasID >= 0,
                let reference = dialogue.aliases.reference(
                    alias: UInt32(actor.aliasID), in: quest
                )
            else { return nil }
            return (actor, reference)
        }
    }

    /// Every actor a playing scene holds.
    public func actorsInPlayingScenes() -> Set<ReferenceKey> {
        Set(playingScenes().flatMap { entry in
            store.component(SceneRuntimeState.self, for: entry.key)?.holdsActors == true
                ? filledActors(of: entry).map(\.reference) : []
        })
    }

    /// Whether a playing scene holds `reference` with the "no player activation" flag.
    func blocksActivation(of reference: ReferenceKey) -> Bool {
        holders(of: reference).contains { scene in
            filledActors(of: scene).contains {
                $0.reference == reference && $0.actor.blocksActivation
            }
        }
    }

    /// The emotion a playing scene gives each actor it holds: that of the last action in its
    /// list for the actor, running or not. Only a dialogue action has one
    /// (docs/skyrim/dialogue/scenes.md#emotion).
    func sceneEmotions() -> [ReferenceKey: SceneEmotion] {
        var emotions: [ReferenceKey: SceneEmotion] = [:]
        for entry in playingScenes()
            where store.component(SceneRuntimeState.self, for: entry.key)?.holdsActors == true
        {
            for (actor, reference) in filledActors(of: entry) {
                let action = entry.scene.actions.last { $0.aliasID == actor.aliasID }
                guard case let .dialogue(dialogue) = action?.payload else {
                    emotions[reference] = SceneEmotion(type: 0, value: 0)
                    continue
                }
                emotions[reference] = SceneEmotion(
                    type: dialogue.emotionType ?? 0, value: dialogue.emotionValue ?? 0
                )
            }
        }
        return emotions
    }

    /// The other playing scenes that hold `reference`. An ending scene holds its actors
    /// until its final stop, and comes last.
    func holders(of reference: ReferenceKey, except scene: FormID? = nil) -> [CatalogScene] {
        let holders = playingScenes().filter { other in
            other.formID != scene
                && store.component(SceneRuntimeState.self, for: other.key)?.holdsActors == true
                && filledActors(of: other).contains { $0.reference == reference }
        }
        return holders.filter { !isEnding($0) } + holders.filter(isEnding)
    }

    func holder(of reference: ReferenceKey, except scene: FormID? = nil) -> CatalogScene? {
        holders(of: reference, except: scene).first
    }

    private func isEnding(_ entry: CatalogScene) -> Bool {
        store.component(SceneRuntimeState.self, for: entry.key)?.stage == .ending
    }

    /// The playing scene `reference` acts in, as `GetCurrentScene` reads it.
    public func scene(holding reference: ReferenceKey) -> FormID? {
        holder(of: reference)?.formID
    }

    /// Starts the scene after stopping every playing scene that shares an actor with it, as
    /// `ForceStart()` does. A playing scene is one of those, so it ends instead.
    @discardableResult
    public func forceStart(_ id: FormID) throws -> [SceneEvent] {
        guard let entry = catalog.scene(id) else { throw SceneError.unknownScene(id) }
        guard dialogue.isRunning(quest: entry.quest) else {
            throw SceneError.questNotRunning(entry.quest ?? FormID(0))
        }
        let mine = Set(filledActors(of: entry).map(\.reference))
        var events: [SceneEvent] = []
        for other in playingScenes() where other.formID != id {
            if filledActors(of: other).contains(where: { mine.contains($0.reference) }) {
                events += stop(other.formID, reason: .interrupted)
            }
        }
        guard let state = store.component(SceneRuntimeState.self, for: entry.key) else {
            return try events + start(id, isForced: true)
        }
        var playback = Playback(runtime: self, entry: entry, state: state, isNew: false)
        playback.forceAgain(hasActors: !mine.isEmpty)
        return events + playback.finish()
    }
}

@MainActor
extension SceneRuntime.Playback {
    /// False while a required actor is in another scene. An interruptible scene that
    /// holds one is stopped, and its actor is taken over at once. A conversation scene
    /// frees its optional actors too.
    mutating func claimActors() -> Bool {
        guard !state.isForced else { return true }
        var waits = false
        for (actor, reference) in runtime.filledActors(of: entry)
            where !actor.isOptional || entry.isConversation
        {
            for other in runtime.holders(of: reference, except: entry.formID) {
                if other.scene.flags.contains(.interruptible) || other.isConversation {
                    events += runtime.stop(other.formID, reason: .interrupted)
                } else if !actor.isOptional {
                    waits = true
                }
            }
        }
        if waits {
            noteWait(.waitingForActors)
        }
        return !waits
    }

    /// A forced start of this playing scene. Its own actors stop it, and its begin fragment
    /// runs after its end fragment. A scene without actors goes back to its first phase.
    mutating func forceAgain(hasActors: Bool) {
        switch state.stage {
        case .ending: break
        case .waiting: state.isForced = true
        default:
            if hasActors {
                end(.interrupted)
                runFragment(slot: 0x01)
            } else {
                releaseActions()
                state = SceneRuntimeState()
                state.isForced = true
            }
        }
    }

    /// Noted once for each scene, so ticks do not flood the trace.
    mutating func noteWait(_ step: SceneStep) {
        guard runtime.pendingLines.notedWaits.insert(entry.formID).inserted else { return }
        note(step)
    }

    /// An optional actor that another scene holds is skipped, like a dead one.
    func isAvailable(_ reference: ReferenceKey, alias: Int32?) -> Bool {
        let status = runtime.host?.sceneActorStatus(reference) ?? []
        guard status.isDisjoint(with: [.dead, .disabled]) else { return false }
        let optional = scene.actors.first { $0.aliasID == alias }?.isOptional ?? false
        return !optional || runtime.holder(of: reference, except: entry.formID) == nil
    }
}
