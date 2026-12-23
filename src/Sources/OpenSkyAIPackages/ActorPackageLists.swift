// The package lists of an actor's AI Packages tab, and the situations that pick
// an override list (<https://ck.uesp.net/wiki/AI_Packages_Tab>).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

nonisolated public struct ActorPackageLists: Equatable, Sendable {
    /// The AI Package List, evaluated first.
    public var own: [FormID]
    /// Evaluated when no package of `own` is valid.
    public var defaults: [FormID]
    public var overrides: [PackageSituation: [FormID]]

    public init(
        own: [FormID], defaults: [FormID] = [], overrides: [PackageSituation: [FormID]] = [:]
    ) {
        self.own = own
        self.defaults = defaults
        self.overrides = overrides
    }
}

/// What the situation scan reads of one loaded actor.
nonisolated public struct PackageSituationObservation: Equatable, Sendable {
    public let key: ReferenceKey
    public let position: SIMD3<Float>
    public let isDead: Bool
    public let isFighting: Bool

    public init(key: ReferenceKey, position: SIMD3<Float>, isDead: Bool, isFighting: Bool) {
        self.key = key
        self.position = position
        self.isDead = isDead
        self.isFighting = isFighting
    }
}

/// Which situation each actor is in, from where the others stand and whom it reacts to
/// (docs/skyrim/dialogue/watching-and-bodies.md#override-packages).
nonisolated public enum PackageSituationScan {
    public static let spectatorRadius: Float = 2000
    public static let deadBodyRadius: Float = 400

    public static func situations(
        of actors: [ReferenceKey], observations: [PackageSituationObservation],
        reacts: (_ actor: ReferenceKey, _ other: ReferenceKey, PackageSituation) -> Bool
    ) -> [ReferenceKey: PackageSituation] {
        let byKey = Dictionary(
            observations.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first }
        )
        var result: [ReferenceKey: PackageSituation] = [:]
        for actor in actors {
            guard let seen = byKey[actor], !seen.isDead else { continue }
            if seen.isFighting {
                result[actor] = .combat
            } else if
                observations.contains(where: {
                    $0.key != actor && $0.isFighting && !$0.isDead
                        && simd_distance($0.position, seen.position) <= spectatorRadius
                        && reacts(actor, $0.key, .spectator)
                })
            {
                result[actor] = .spectator
            } else if
                observations.contains(where: {
                    $0.key != actor && $0.isDead
                        && simd_distance($0.position, seen.position) <= deadBodyRadius
                        && reacts(actor, $0.key, .observeDeadBody)
                })
            {
                result[actor] = .observeDeadBody
            }
        }
        return result
    }
}
