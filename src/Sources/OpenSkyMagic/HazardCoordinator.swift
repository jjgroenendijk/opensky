// The shell around `HazardRuntime`: cells add and drop their placed hazards, each
// frame steps the runtime, and every hit lands through `SpellHitApplying`, the
// path spells and enchantments use. See docs/skyrim/physics/traps.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyPhysics

/// What the hazard coordinator reads from the rest of the game.
@MainActor
public protocol HazardWorld: AnyObject, SpellHitApplying {
    /// Every actor a hazard may hit, the player included, as capsules.
    func hazardCandidates() -> [MeleeTarget]
    /// The spell as a payload sourced to the hazard, or nil when it cannot resolve.
    func hazardPayload(spell: ReferenceKey, hazard: ReferenceKey) -> SpellPayload?
    /// Whether `actor` already carries an effect of `spell`.
    func actor(_ actor: ReferenceKey, hasSpell spell: ReferenceKey) -> Bool
    /// Whether `actor` is hostile to the caster whose spell left a hazard.
    func actor(_ actor: ReferenceKey, isHostileTo creator: ReferenceKey) -> Bool
    /// The plugins' spacing and spawn interval settings for a launched hazard.
    var hazardLaunchSettings: HazardLaunchSettings { get }
    /// The ground below `position`, where a hazard with the flag drops to, or `position`.
    func grounded(_ position: SIMD3<Float>) -> SIMD3<Float>
    /// The cell that holds `position`, whose detach ends a spawned hazard.
    func hazardCell(at position: SIMD3<Float>) -> CellSceneLocation?
    /// The actor a script set as the cause of a hazard, who then owns the hazard.
    func hazardCause(of hazard: ReferenceKey) -> ReferenceKey?
}

extension HazardWorld {
    public func actor(_: ReferenceKey, isHostileTo _: ReferenceKey) -> Bool {
        true
    }

    public var hazardLaunchSettings: HazardLaunchSettings {
        HazardLaunchSettings()
    }

    public func grounded(_ position: SIMD3<Float>) -> SIMD3<Float> {
        position
    }

    public func hazardCell(at _: SIMD3<Float>) -> CellSceneLocation? {
        nil
    }

    public func hazardCause(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }
}

/// The last hit one hazard landed.
nonisolated public struct HazardHitRecord: Equatable, Sendable {
    public let targets: [ReferenceKey]
    public let applied: Int
}

@MainActor
public final class HazardCoordinator {
    public weak let world: (any HazardWorld)?
    public private(set) var runtime = HazardRuntime()
    public private(set) var lastHits: [ReferenceKey: HazardHitRecord] = [:]
    public private(set) var hitTotal = 0
    public private(set) var unresolvedSpellTotal = 0

    public init(world: (any HazardWorld)? = nil) {
        self.world = world
    }

    /// Replaces the hazards `cell` placed with `placements`, so a rebuild after an
    /// enable change adds and drops hazards in one step. A hazard that stays keeps its clock.
    public func load(_ placements: [HazardPlacement], in cell: CellSceneLocation) {
        let before = runtime.active
        runtime.removeAll(placedIn: cell)
        for placement in placements {
            var placed = hazard(of: placement, spec: placement.spec, source: .placed(cell))
            placed.intervalClock = before[placement.id]?.intervalClock ?? 0
            runtime.place(placed)
        }
    }

    /// Places a spawned hazard. A launch passes its area and duration, and may be refused by
    /// the spacing and interval rules. False when nothing was placed.
    @discardableResult
    public func spawn(_ placement: HazardPlacement) -> Bool {
        let spec = placement.launch.map(placement.spec.launched) ?? placement.spec
        if let launch = placement.launch {
            let settings = world?.hazardLaunchSettings ?? HazardLaunchSettings()
            guard runtime.admits(
                spec, at: placement.position, launch: launch, settings: settings
            ) else { return false }
        }
        var spawned = hazard(of: placement, spec: spec, source: .spawned)
        spawned.creator = placement.launch?.creator ?? placement.creator
        spawned.isLaunched = placement.launch != nil
        spawned.magnitude = placement.launch?.magnitude ?? 0
        spawned.maker = placement.launch?.maker ?? placement.maker
        spawned.cell = world?.hazardCell(at: spawned.position)
        let surface = placement.surface ?? placement.launch?.surface
        if spec.alignsToSurface, let turned = surface?.rotation {
            spawned.rotation = turned
        }
        runtime.place(spawned)
        return true
    }

    /// Drops the hazard `id` at once, as the end event of its model's graph does.
    public func remove(_ id: ReferenceKey) {
        runtime.remove(id)
    }

    /// Ends the hazards a magic effect made, when that effect ends early.
    public func end(madeBy maker: HazardMaker) {
        runtime.removeAll(madeBy: maker)
    }

    /// Ends the spawned hazards of a cell that detaches.
    public func cellDetached(_ cell: CellSceneLocation) {
        runtime.removeSpawned(in: cell)
    }

    private func hazard(
        of placement: HazardPlacement, spec: HazardSpec, source: HazardSource
    ) -> ActiveHazard {
        let position = spec.dropsToGround
            ? world?.grounded(placement.position) ?? placement.position : placement.position
        var hazard = ActiveHazard(
            id: placement.id, spec: spec, position: position, source: source
        )
        hazard.scale = placement.scale
        hazard.rotation = placement.rotation
        return hazard
    }

    /// Advances every hazard by `seconds` of world time and applies its hits.
    public func step(_ seconds: Float) {
        guard let world, !runtime.active.isEmpty else { return }
        var actors = HazardCandidates(world.hazardCandidates())
        actors.hasSpell = { world.actor($0, hasSpell: $1) }
        actors.isHostile = { world.actor($0, isHostileTo: $1) }
        let hits = runtime.step(seconds, among: actors)
        for hit in hits {
            guard
                let spell = hit.spec.spell,
                let payload = world.hazardPayload(spell: spell, hazard: caster(of: hit))
            else {
                unresolvedSpellTotal += 1
                continue
            }
            let report = world.applySpellHit(SpellHit(
                payload: payload.replacingMagnitude(hit.magnitude), targets: hit.targets
            ))
            hitTotal += 1
            lastHits[hit.hazard] = HazardHitRecord(
                targets: hit.targets.map(\.key),
                applied: report.storedCount
            )
        }
    }
}

extension HazardCoordinator {
    /// The cause a script set casts the hazard's spell, or else its creator. A placed hazard
    /// has none, so a temporary caster casts it: OpenSky names the `HAZD` record, which no
    /// actor is, instead of the placed reference.
    func caster(of hit: HazardHit) -> ReferenceKey {
        if let creator = world?.hazardCause(of: hit.hazard) ?? hit.creator {
            return creator
        }
        guard case .placed = runtime.active[hit.hazard]?.source else { return hit.hazard }
        return hit.spec.hazard
    }

    /// The live hazards for the Traps section, by name.
    var hazardRows: [TrapHazardRow] {
        runtime.active.values
            .sorted { ($0.spec.name, $0.id.description) < ($1.spec.name, $1.id.description) }
            .map { hazard in
                let hit = lastHits[hazard.id]
                return TrapHazardRow(
                    name: hazard.spec.name,
                    remainingLifetime: hazard.remainingLifetime,
                    lastHitTargets: hit?.targets.count ?? 0,
                    lastHitEffects: hit?.applied ?? 0,
                    position: hazard.position,
                    tickCount: hazard.tickCount
                )
            }
    }
}
