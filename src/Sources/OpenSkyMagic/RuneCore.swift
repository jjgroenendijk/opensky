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
    /// `fMinesDelayMin`: seconds before a placed rune can go off.
    public var armSeconds: Float = 0.2
    /// `fMineExteriorRadiusMult`: a rune outdoors reaches this much farther.
    public var exteriorProximityMult: Float = 1.6
    /// `iProjectileMineShooterCanTrigger`: nonzero lets the caster set off its own rune.
    public var casterCanTrigger = 0

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("iMaxPlayerRunes", into: &settings, \.maximumPlayerRunes)
        store.read("fMinesDelayMin", into: &settings, \.armSeconds)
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

/// A rune waiting on the ground.
nonisolated struct PlacedRune: Equatable, Sendable {
    let payload: SpellPayload
    let position: SIMD3<Float>
    /// How near an actor must come, world units.
    let proximity: Float
    var number = 0
    /// Seconds since it was placed.
    var age: Float = 0
    var fuse = MineFuse()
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
    /// entry point 19, the oldest player rune goes. UESP names no limit for NPCs.
    static func placing(
        _ rune: PlacedRune, in runes: [PlacedRune], settings: RuneSettings,
        playerLimit: Float? = nil
    ) -> [PlacedRune] {
        var placed = runes + [rune]
        guard rune.payload.caster == .player else { return placed }
        let raw = playerLimit ?? Float(settings.maximumPlayerRunes)
        let limit = max(1, raw.isFinite ? Int(raw) : settings.maximumPlayerRunes)
        while placed.count(where: { $0.payload.caster == .player }) > limit {
            guard let oldest = placed.firstIndex(where: { $0.payload.caster == .player }) else {
                break
            }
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

    /// The nearest of `triggers` inside the rune's proximity, or nil. An unarmed rune
    /// waits, and the caster sets off its own rune only when the setting allows it.
    static func trigger(
        of rune: PlacedRune, among triggers: [MeleeTarget], settings: RuneSettings = .vanilla
    ) -> MeleeTarget? {
        nearby(rune, among: triggers, settings: settings).first
    }

    /// The triggers inside the rune's proximity, nearest first. A player the rune's roll
    /// already spared is left out.
    static func nearby(
        _ rune: PlacedRune, among triggers: [MeleeTarget], settings: RuneSettings = .vanilla
    ) -> [MeleeTarget] {
        guard rune.age >= settings.armSeconds else { return [] }
        return triggers
            .filter { $0.key != rune.payload.caster || settings.casterCanTrigger != 0 }
            .filter { !(rune.fuse.ignoresPlayer && $0.key == .player) }
            .map { (target: $0, distance: SpellHitTargeting.distance(from: rune.position, to: $0)) }
            .filter { $0.distance <= rune.proximity }
            .sorted { ($0.distance, $0.target.key) < ($1.distance, $1.target.key) }
            .map(\.target)
    }
}
