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
    public var magnitude: Float = 0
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

    /// Ends the hazards a magic effect made.
    public mutating func removeAll(madeBy maker: HazardMaker) {
        for (id, hazard) in active where hazard.maker == maker {
            remove(id)
        }
    }

    /// Ends the spawned hazards with a limited lifetime in `cell`, as it detaches.
    public mutating func removeSpawned(in cell: CellSceneLocation) {
        for (id, hazard) in active where hazard.cell == cell && hazard.remainingLifetime != nil {
            remove(id)
        }
    }

    /// Ages every hazard by `seconds` and returns who each one hits, in id order.
    /// The rules: docs/skyrim/magic/hazard-targets.md.
    public mutating func step(_ seconds: Float, among actors: HazardCandidates) -> [HazardHit] {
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
            hazard.intervalClock += seconds
            if hazard.intervalClock >= hazard.spec.targetInterval {
                hazard.intervalClock = 0
                let targets = actors.targets(of: hazard)
                if !targets.isEmpty {
                    hazard.tickCount += 1
                    hits.append(HazardHit(
                        hazard: id, spec: hazard.spec, targets: targets, creator: hazard.creator,
                        magnitude: hazard.magnitude
                    ))
                }
            }
            active[id] = hazard
        }
        return hits
    }
}

/// The actors a hazard may hit, with what decides whom it leaves out.
nonisolated public struct HazardCandidates {
    public var actors: [MeleeTarget]
    /// Whether an actor already has a spell.
    public var hasSpell: (_ actor: ReferenceKey, _ spell: ReferenceKey) -> Bool = { _, _ in false }
    public var isHostile: (_ actor: ReferenceKey, _ creator: ReferenceKey) -> Bool = { _, _ in
        true
    }

    public init(_ actors: [MeleeTarget]) {
        self.actors = actors
    }

    func targets(of hazard: ActiveHazard) -> [SpellHitTarget] {
        actors
            .map { SpellHitTarget(key: $0.key, distance: simd_distance(hazard.position, $0.feet)) }
            .filter { $0.distance <= hazard.spec.radius && isHit($0.key, by: hazard) }
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
    }

    private func isHit(_ actor: ReferenceKey, by hazard: ActiveHazard) -> Bool {
        guard !hazard.spec.affectsPlayerOnly || actor == .player else { return false }
        if let spell = hazard.spec.spell, hasSpell(actor, spell) {
            return false
        }
        guard hazard.isLaunched, let creator = hazard.creator else { return true }
        return actor != creator && isHostile(actor, creator)
    }
}
