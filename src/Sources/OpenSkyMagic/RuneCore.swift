// Runes as pure rules: where a target-location spell lands, how many runes a caster
// keeps, and which actor sets one off. UESP "Skyrim:Destruction": a rune is "cast on a
// surface and triggered like a proximity mine". See docs/skyrim/magic/spell-delivery.md.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics

nonisolated public struct RuneSettings: Equatable, Sendable {
    /// `iMaxPlayerRunes`: how many runes the player keeps at once.
    public var maximumPlayerRunes = 1
    /// `fMinesDelayMin`: seconds from the trigger to the explosion.
    public var fuseSeconds: Float = 0.2
    /// `fMineExteriorRadiusMult`: a rune outdoors reaches this much farther.
    public var exteriorProximityMult: Float = 1.6
    /// `iProjectileMineShooterCanTrigger`: nonzero lets the caster set off its own rune.
    public var casterCanTrigger = 0

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("iMaxPlayerRunes", into: &settings, \.maximumPlayerRunes)
        store.read("fMinesDelayMin", into: &settings, \.fuseSeconds)
        store.read("fMineExteriorRadiusMult", into: &settings, \.exteriorProximityMult)
        store.read("iProjectileMineShooterCanTrigger", into: &settings, \.casterCanTrigger)
        return settings
    }
}

/// `fSummonedCreatureFadeOutSeconds`: how long a dismissed summon stays before it goes.
/// `fSummonedCreatureSearchRadius`: how far a self-cast summon looks for room.
/// `fPathingLargeActorRadius`: above it, a summon searches with large-actor pathing.
nonisolated public struct SummonSettings: Equatable, Sendable {
    public var fadeOutSeconds: Float = 1.5
    public var searchRadius: Float = 512
    public var largeActorRadius: Float = 80

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fSummonedCreatureFadeOutSeconds", into: &settings, \.fadeOutSeconds)
        store.read("fSummonedCreatureSearchRadius", into: &settings, \.searchRadius)
        store.read("fPathingLargeActorRadius", into: &settings, \.largeActorRadius)
        return settings
    }
}

/// The sizes a rune takes from its `PROJ` and that record's explosion, world units.
nonisolated public struct RuneBody: Equatable, Sendable {
    /// How near an actor must come; 0 when the record gives none.
    public var proximity: Float
    /// What a cone or a projectile must touch.
    public var collisionRadius: Float
    /// How far the explosion reaches; 0 without an explosion.
    public var explosionRadius: Float

    public static let none = Self(proximity: 0, collisionRadius: 0, explosionRadius: 0)

    public init(proximity: Float, collisionRadius: Float, explosionRadius: Float) {
        self.proximity = proximity
        self.collisionRadius = collisionRadius
        self.explosionRadius = explosionRadius
    }
}

/// A rune waiting on the ground.
nonisolated struct PlacedRune: Equatable, Sendable {
    let payload: SpellPayload
    let position: SIMD3<Float>
    var body: RuneBody
    /// The cell it lies in. The rune goes when that cell unloads.
    var cell: CellSceneLocation?
    /// Its cell was loaded once, so a cell still on its way after a load ends nothing.
    var sawItsCell = false
    var number = 0
    /// Seconds since it was placed.
    var age: Float = 0
    var fuse = MineFuse()
    /// A spell touched it, so it goes off on its next step.
    var isTouched = false
}

nonisolated enum RuneCore {
    /// The keyword vanilla rune effects carry.
    static let keyword = "MagicRune"
    /// `explosionProximity` of `RuneFireProjectile`, for a rune whose PROJ gives none.
    static let defaultProximity: Float = 150
    /// How far a Snap to Navmesh cast moves its aim point to reach the navmesh.
    static let navmeshSnapRadius: Float = 32

    /// A range of 0 or less reaches this far, world units.
    static let unboundedReach: Float = 5000

    /// A target-location spell's reach in world units: the `SPIT` range in feet.
    /// Fire Rune, range 20, reaches 440 units.
    static func reach(range: Float, settings: MagicAreaSettings = .documentedDefaults)
        -> Float
    {
        guard range.isFinite, range > 0 else { return unboundedReach }
        return range * max(0, settings.worldUnitsPerAreaUnit)
    }

    /// `runes` with `rune` added. Past the player's limit, `iMaxPlayerRunes` after perk
    /// entry point 19, the player's rune of the greatest age goes. An NPC has no limit.
    static func placing(
        _ rune: PlacedRune, in runes: [PlacedRune], settings: RuneSettings,
        playerLimit: Float? = nil
    ) -> [PlacedRune] {
        limited(runes + [rune], settings: settings, playerLimit: playerLimit)
    }

    static func limited(
        _ runes: [PlacedRune], settings: RuneSettings, playerLimit: Float? = nil
    ) -> [PlacedRune] {
        var placed = runes
        let raw = playerLimit ?? Float(settings.maximumPlayerRunes)
        let limit = max(1, raw.isFinite ? Int(raw) : settings.maximumPlayerRunes)
        while placed.count(where: { $0.payload.caster == .player }) > limit {
            let mine = placed.indices.filter { placed[$0].payload.caster == .player }
            guard let oldest = mine.max(by: { placed[$0].age < placed[$1].age }) else { break }
            placed.remove(at: oldest)
        }
        return placed
    }

    /// Whether an entry's effect carries `keyword`, the `MagicRune` keyword.
    static func isRune(
        _ payload: SpellPayload, store: MagicEffectStore, keyword: ReferenceKey
    ) -> Bool {
        payload.entries.contains { entry in
            store.resolve(entry.effect, fromPlugin: payload.sourcePlugin)
                .map(store.keywordKeys(of:))?.contains(keyword) == true
        }
    }

    /// The rune's proximity: the projectile's, or the default, and farther outdoors.
    static func proximity(_ projectile: Float, outdoors: Bool, settings: RuneSettings)
        -> Float
    {
        let base = projectile > 0 ? projectile : defaultProximity
        return outdoors ? base * max(settings.exteriorProximityMult, 0) : base
    }

    /// The triggers inside the rune's proximity, nearest first. The caster sets off its own
    /// rune only when the setting allows it, and a player that failed the roll never does.
    static func nearby(
        _ rune: PlacedRune, among triggers: [MeleeTarget], settings: RuneSettings = .vanilla
    ) -> [MeleeTarget] {
        triggers
            .filter { $0.key != rune.payload.caster || settings.casterCanTrigger != 0 }
            .filter { !(rune.fuse.ignoresPlayer && $0.key == .player) }
            .map { (target: $0, distance: SpellHitTargeting.distance(from: rune.position, to: $0)) }
            .filter { $0.distance <= rune.body.proximity }
            .sorted { ($0.distance, $0.target.key) < ($1.distance, $1.target.key) }
            .map(\.target)
    }

    /// Whom the explosion reaches: everybody inside its radius but the caster. Each takes
    /// every entry, whatever the area of an entry.
    static func struck(by rune: PlacedRune, among actors: [MeleeTarget]) -> [SpellHitTarget] {
        guard rune.body.explosionRadius > 0 else { return [] }
        return actors
            .filter { $0.key != rune.payload.caster }
            .map { (key: $0.key, distance: SpellHitTargeting.distance(from: rune.position, to: $0))
            }
            .filter { $0.distance <= rune.body.explosionRadius }
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
            .map { SpellHitTarget(key: $0.key, distance: $0.distance) }
    }
}
