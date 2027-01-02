// What an actor wants to look at now.

import Foundation
import OpenSkyActorPresentation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `HeadLookFactsAdapter` reads from the session.
@MainActor
public protocol HeadLookFactsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var dragonFlight: any DragonFlightPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var storyManager: any StoryManagerPort { get }
    var vehicles: any VehiclePort { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
struct HeadLookFactsAdapter {
    let game: any HeadLookFactsHost

    func lookFacts(of key: ReferenceKey) -> HeadLookFacts {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        let package = game.packages.packageLook(of: key)
        var look = HeadLookFacts(
            isOff: scripted?.flag(ScriptedStateName.headTracking) == false,
            saysLine: game.audio.isSpeaking(key),
            bodyTarget: scripted?.form(ScriptedStateName.bodyLookAt)
        )
        look.targets[.exact] = package.exact
        look.targets[.script] = scripted?.form(ScriptedStateName.lookAt)
        look.targets[.actor] = talkPartner(of: key) ?? package.actor
            ?? game.combat.loop?.commanders[key] ?? game.crime.chasedCriminal(by: key)
        let isHeld = scripted?.flag(ScriptedStateName.restrained) == true
            || game.vehicles.core.mounts[key] != nil || game.dragonFlight.isFlying(key)
        if !isHeld, game.actorWorld.isInCombat(key) {
            look.targets[.combat] = game.combat.loop?.combatTarget(of: key)
        }
        return look
    }

    /// Whom the actor stands and talks with in a random conversation.
    private func talkPartner(of key: ReferenceKey) -> ReferenceKey? {
        guard
            let talk = game.storyManager.social.state.conversation(of: key),
            talk.phase == .talking
        else { return nil }
        return talk.speaker == key ? talk.partner : talk.speaker
    }
}
