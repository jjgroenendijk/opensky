// Lingering hazards: a `HAZD` placed in a cell or spawned at runtime, hitting every
// actor in its radius once per target interval. Pure: placements and actor capsules
// in, hits out. See docs/skyrim/physics/traps.md and docs/skyrim/formats/hazards.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics
import simd

/// One hazard hitting the actors in its radius this step.
nonisolated public struct HazardHit: Equatable, Sendable {
    public let hazard: ReferenceKey
    public let spec: HazardSpec
    public let targets: [SpellHitTarget]
    /// Who made the hazard, as in `ActiveHazard`.
    public var creator: ReferenceKey?
}

nonisolated public struct HazardRuntime: Equatable, Sendable {
    public private(set) var active: [ReferenceKey: ActiveHazard] = [:]
    private var spawnOrder: [ReferenceKey] = []
    /// Seconds since the last spawned hazard.
    public private(set) var secondsSinceSpawn: Float = .infinity

    public init() {}

    /// Adds or replaces a hazard. A player's spawn at its record's limit drops the player's
    /// oldest copy first; an NPC's spawn has no limit.
    public mutating func place(
        _ spec: HazardSpec, id: ReferenceKey, at position: SIMD3<Float>, source: HazardSource,
        creator: ReferenceKey? = nil
    ) {
        var hazard = ActiveHazard(id: id, spec: spec, position: position, source: source)
        hazard.creator = creator
        place(hazard)
    }

    public mutating func place(_ hazard: ActiveHazard) {
        let (id, spec, creator) = (hazard.id, hazard.spec, hazard.creator)
        if hazard.source == .spawned {
            let copies = spawnOrder.filter {
                active[$0]?.spec.hazard == spec.hazard && active[$0]?.creator == .player
            }
            if
                creator == .player, spec.limit > 0, copies.count >= Int(spec.limit),
                let oldest = copies.first
            {
                remove(oldest)
            }
            spawnOrder.removeAll { $0 == id }
            spawnOrder.append(id)
            secondsSinceSpawn = 0
        }
        active[id] = hazard
    }

    /// Whether a launch may place `spec` at `position`. A projectile's copy too near one of
    /// the same creator's, or a concentration spell's within the minimum interval, is not
    /// made. See docs/skyrim/formats/hazards.md.
    public func admits(
        _ spec: HazardSpec, at position: SIMD3<Float>, launch: HazardLaunch,
        settings: HazardLaunchSettings
    ) -> Bool {
        if launch.isConcentration, secondsSinceSpawn < settings.minimumSpawnInterval {
            return false
        }
        guard launch.fromProjectile else { return true }
        let spacing = spec.radius * max(settings.spacingMultiplier, 0).squareRoot()
        return !active.values.contains {
            $0.source == .spawned && $0.creator == launch.creator
                && $0.spec.hazard == spec.hazard && simd_distance($0.position, position) < spacing
        }
    }

    public mutating func remove(_ id: ReferenceKey) {
        active[id] = nil
        spawnOrder.removeAll { $0 == id }
    }

    /// Drops every hazard a cell placed, as it leaves the live world.
    public mutating func removeAll(placedIn cell: CellSceneLocation) {
        for (id, hazard) in active where hazard.source == .placed(cell) {
            remove(id)
        }
    }

    /// Ages every hazard by `seconds` and returns who each one hits, in id order.
    /// A spawned hazard hits an actor on entering its radius and then once per target
    /// interval. A placed one tests every target interval: each actor within the radius by
    /// 3D distance to its feet, unless `hasSpell` says it already has the spell.
    public mutating func step(
        _ seconds: Float,
        candidates: [MeleeTarget],
        player: ReferenceKey = .player,
        hasSpell: @escaping (_ actor: ReferenceKey, _ spell: ReferenceKey) -> Bool = { _, _ in
            false
        }
    ) -> [HazardHit] {
        guard seconds > 0, seconds.isFinite else { return [] }
        secondsSinceSpawn += seconds
        var hits: [HazardHit] = []
        for id in active.keys.sorted() {
            guard var hazard = active[id] else { continue }
            hazard.age += seconds
            if let remaining = hazard.remainingLifetime, remaining <= 0 {
                remove(id)
                continue
            }
            let targets = if case .placed = hazard.source {
                Self.placedTargets(
                    of: &hazard, seconds: seconds,
                    among: PlacedHazardCandidates(
                        actors: candidates,
                        player: player,
                        hasSpell: hasSpell
                    )
                )
            } else {
                Self.targets(
                    of: &hazard,
                    seconds: seconds,
                    candidates: candidates,
                    player: player
                )
            }
            if !targets.isEmpty {
                hazard.tickCount += 1
                hits.append(HazardHit(
                    hazard: id, spec: hazard.spec, targets: targets, creator: hazard.creator
                ))
            }
            active[id] = hazard
        }
        return hits
    }

    /// The game's rule for a placed hazard: one clock for the hazard, not one per actor.
    private static func placedTargets(
        of hazard: inout ActiveHazard, seconds: Float, among candidates: PlacedHazardCandidates
    ) -> [SpellHitTarget] {
        hazard.intervalClock -= seconds
        guard hazard.intervalClock <= 0 else { return [] }
        hazard.intervalClock = hazard.spec.targetInterval
        let spell = hazard.spec.spell
        return candidates.actors
            .filter { !hazard.spec.affectsPlayerOnly || $0.key == candidates.player }
            .filter { actor in spell.map { !candidates.hasSpell(actor.key, $0) } ?? true }
            .map { (key: $0.key, distance: simd_distance(hazard.position, $0.feet)) }
            .filter { $0.distance <= hazard.spec.radius }
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
            .map { SpellHitTarget(key: $0.key, distance: $0.distance) }
    }

    private static func targets(
        of hazard: inout ActiveHazard,
        seconds: Float,
        candidates: [MeleeTarget],
        player: ReferenceKey
    ) -> [SpellHitTarget] {
        let inside = candidates
            .filter { !hazard.spec.affectsPlayerOnly || $0.key == player }
            .map {
                (key: $0.key, distance: SpellHitTargeting.distance(from: hazard.position, to: $0))
            }
            .filter { $0.distance <= hazard.spec.radius }
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
        var cooldowns: [ReferenceKey: Float] = [:]
        var targets: [SpellHitTarget] = []
        for actor in inside {
            let remaining = (hazard.cooldowns[actor.key] ?? 0) - seconds
            if remaining <= 0 {
                targets.append(SpellHitTarget(key: actor.key, distance: actor.distance))
                cooldowns[actor.key] = hazard.spec.targetInterval
            } else {
                cooldowns[actor.key] = remaining
            }
        }
        hazard.cooldowns = cooldowns
        return targets
    }
}

/// The actors a placed hazard tests, and which of them already have a spell.
nonisolated private struct PlacedHazardCandidates {
    let actors: [MeleeTarget]
    let player: ReferenceKey
    let hasSpell: (_ actor: ReferenceKey, _ spell: ReferenceKey) -> Bool
}
