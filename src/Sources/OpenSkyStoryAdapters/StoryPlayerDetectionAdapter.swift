public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
public import OpenSkySessionInterface

/// What `StoryPlayerDetectionAdapter` reads from the session.
@MainActor
public protocol StoryPlayerDetectionHost: AnyObject, SendableMetatype {
    var perception: any PerceptionPort { get }
}

/// Which actors detect the player, and which see the player, for the social look pass.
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
}
