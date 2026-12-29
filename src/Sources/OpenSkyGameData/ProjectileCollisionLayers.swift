// What the `COLL` layer of a projectile says about its flight: which layers stop it, and
// whether it is a trigger. See docs/skyrim/combat/projectiles.md#what-stops-a-projectile.

public import OpenSkyFormatsESM

nonisolated public struct ProjectileCollisionLayers: Sendable {
    /// The layer of an arrow that names none, `L_PROJECTILE`.
    static let arrowLayer: UInt32 = 6
    /// The layer of a spell that names none, `L_SPELL`.
    static let spellLayer: UInt32 = 7
    /// The layer of a cone that names none, `L_CONEPROJECTILE`.
    static let coneLayer: UInt32 = 38
    /// `L_TRANSPARENT_SMALL` and `L_TRANSPARENT_SMALL_ANIM`, whatever the lists say.
    static let smallTransparent: Set<UInt8> = [26, 28]
    /// `L_TRIGGER`, `L_PROJECTILEZONE`, and `L_GASTRAP` report the touch and stop nothing.
    static let reporting: Set<UInt8> = [12, 23, 24]

    private let triggers: Set<UInt32>
    /// The Havok layers each layer meets, by its raw FormID.
    private let met: [UInt32: Set<UInt8>]
    private let byIndex: [UInt32: UInt32]

    /// `layers` by raw FormID.
    public init(_ layers: [UInt32: CollisionLayer]) {
        triggers = Set(layers.filter { $0.value.flags.contains(.triggerVolume) }.keys)
        met = layers.mapValues { layer in
            Set(layer.collidesWith.compactMap { link in
                layers[link.rawValue]?.index.flatMap { UInt8(exactly: $0) }
            })
        }
        byIndex = Dictionary(
            layers.compactMap { id, layer in layer.index.map { ($0, id) } },
            uniquingKeysWith: min
        )
    }

    /// `projectile` as a flight profile, with what its layer says.
    func profile(of projectile: Projectile) -> ProjectileProfile {
        var profile = ProjectileProfile(record: projectile)
        let named = projectile.collisionLayer?.rawValue
        profile.isOnTriggerLayer = named.map(triggers.contains) ?? false
        let layer = named.flatMap { met[$0] == nil ? nil : $0 }
            ?? byIndex[Self.defaultLayer(of: projectile.kind)]
        profile.solidLayers = layer.flatMap { met[$0] }.map { layers in
            let solid = layers.subtracting(Self.reporting).subtracting(Self.smallTransparent)
            return Self.meetsSmallTransparent(projectile)
                ? solid.union(Self.smallTransparent) : solid
        }
        return profile
    }

    private static func defaultLayer(of kind: Projectile.Kind?) -> UInt32 {
        switch kind {
        case .arrow: arrowLayer
        case .cone: coneLayer
        default: spellLayer
        }
    }

    private static func meetsSmallTransparent(_ projectile: Projectile) -> Bool {
        switch projectile.kind {
        case .lobber: true
        case .missile: projectile.flags.isDisjoint(with: [.hitscan, .passThroughSmallTransparent])
        default: false
        }
    }
}
