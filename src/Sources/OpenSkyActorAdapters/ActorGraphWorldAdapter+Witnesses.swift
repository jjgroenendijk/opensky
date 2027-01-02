import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `ActorGraphWorldAdapter`.
extension ActorGraphWorldAdapter {
    /// The mark in a get-up clip from which a raised corpse is alive.
    static let getUpEnd = "GetUpEnd"
    /// The end of an atronach's arrival clip.
    static let summonStop = "summonStop"

    public func actorGraphFired(_ fired: String, from actor: ReferenceKey) {
        let event = graphEventsHost.idleWorld.idles.eventChanges(for: actor).engineEvent(fired)
        if event?.caseInsensitiveCompare(Self.getUpEnd) == .orderedSame {
            game.ragdoll.finishRise(of: actor)
        }
        if event?.caseInsensitiveCompare(Self.summonStop) == .orderedSame {
            voiceHost.magic.endArrival(of: actor)
        }
        game.ragdoll.hearGraphEvent(fired, from: actor)
        graphEvents.actorGraphFired(fired, from: actor)
    }

    public func rootBehavior(of actor: ReferenceKey) -> String? {
        graphEvents.rootBehavior(of: actor)
    }

    public func animationProject(of actor: ReferenceKey) -> String? {
        graphEvents.animationProject(of: actor)
    }

    public func actorGraphSentObjectEvents(_ events: [String], from actor: ReferenceKey) {
        graphEventsHost.idleWorld.idles.hearObjectEvents(events, from: actor)
    }
}
