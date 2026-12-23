import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyQuests
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `StoryPlayerDetectionAdapter` reads from the session.
@MainActor
public protocol StoryPlayerDetectionHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var headTracking: any HeadTrackingPort { get }
    var idles: any IdlePort { get }
    var perception: any PerceptionPort { get }
    var vehicles: any VehiclePort { get }
}

/// What the social look pass knows of each actor: whom it detects, its look, and its seat.
public struct StoryPlayerDetectionAdapter {
    public let game: any StoryPlayerDetectionHost
}

extension StoryPlayerDetectionAdapter {
    /// Nil when the world has no detection. Level 1 or more is the test `GetDetected` makes.
    public func playerDetection(
        of actors: [ReferenceKey]
    ) -> (detects: Set<ReferenceKey>, sees: Set<ReferenceKey>)? {
        guard let detection = game.perception.runtime else { return nil }
        let states = actors.map { ($0, detection.state(observer: $0, target: .player)) }
        return (
            Set(states.filter(\.1.isDetected).map(\.0)),
            Set(states.filter(\.1.hasLineOfSight).map(\.0))
        )
    }

    /// Nil when the world has no detection.
    public func detects(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool? {
        game.perception.runtime?.detects(target, by: observer)
    }

    /// Nil when the world has no detection.
    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool? {
        game.perception.runtime?.notices(target, by: observer)
    }

    /// The actors that say a line now, or whose voice still loads.
    func speakers(of actors: [ReferenceKey]) -> Set<ReferenceKey> {
        Set(actors.filter(game.audio.isSpeaking))
    }

    /// The carriage or boat the actor sits in, and the mount it rides.
    func seat(of actor: ReferenceKey) -> (vehicle: ReferenceKey?, mount: ReferenceKey?) {
        let core = game.vehicles.core
        return (core.links[actor]?.carrier, core.mounts[actor])
    }

    /// The actors part way into or out of a seat or a bed.
    func seatChangers() -> Set<ReferenceKey> {
        Set(game.idles.furnitureResolution.uses.filter {
            StorySceneLinesAdapter.isChangingSeat($0.value.sitState)
        }.keys)
    }

    func lookSlots(of actors: [ReferenceKey]) -> [ReferenceKey: SocialLookSlots] {
        let looks = game.headTracking
        let ended = looks.takeEndedTalks()
        return Dictionary(uniqueKeysWithValues: actors.map { actor in
            (actor, SocialLookSlots(
                target: looks.defaultLookTarget(of: actor),
                picks: looks.picksDefaultTarget(actor), endedTalk: ended.contains(actor)
            ))
        })
    }
}
