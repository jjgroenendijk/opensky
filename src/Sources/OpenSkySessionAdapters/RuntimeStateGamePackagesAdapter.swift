// The packages the game makes itself, which are no forms, as `GetCurrentAIProcedure` numbers
// them (docs/skyrim/scripting/condition-functions-states.md#the-current-procedure).

import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `RuntimeStateGamePackagesAdapter` reads from the session.
@MainActor
public protocol RuntimeStateGamePackagesHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var storyManager: any StoryManagerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateGamePackagesAdapter {
    let game: any RuntimeStateGamePackagesHost

    /// A later step lies on top of an earlier one, as the look at a body lies on the watch of
    /// a fight.
    func steps(in context: ConditionContext) -> [ReferenceKey: PackageStepNumber] {
        var steps: [ReferenceKey: PackageStepNumber] = [:]
        for actor in game.dialogue.talkStays {
            steps[actor] = .follow
        }
        for actor in game.combat.loop?.aggroFleers ?? [] {
            steps[actor] = .flee
        }
        steps.merge(reactions) { _, later in later }
        let crime = context[resolution: CrimeConditionResolution.self].situation
        for actor in crime?.alarmed ?? [] {
            steps[actor] = .pursue
        }
        // A guard that holds the arrest talk pursues no more.
        if let arresting = crime?.arrestingGuard {
            steps[arresting] = nil
        }
        steps[.player] = playerStep
        return steps
    }

    private var reactions: [ReferenceKey: PackageStepNumber] {
        let social = game.storyManager.social.state
        let watchers = social.spectators.mapValues { _ in PackageStepNumber.watchFight }
        let finders = social.finders.mapValues { finder in
            finder.examinesSince == nil ? PackageStepNumber.travel : .examineBody
        }
        return watchers.merging(finders) { _, finder in finder }
    }

    private var playerStep: PackageStepNumber? {
        game.vehicleWorld.playerFeed.map { $0 == .vampire ? .vampireFeed : .cannibalFeed }
    }
}
