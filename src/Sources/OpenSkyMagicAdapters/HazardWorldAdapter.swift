// App side of `HazardCoordinator`: live cells hand over their enabled `PHZD`
// hazards, each unpaused frame steps the runtime, and hits land through the
// magic coordinator. The rules live in the coordinator (docs/skyrim/physics/traps.md).

public import Foundation
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagic
public import OpenSkyMagicInterface
public import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyTerrain
public import OpenSkyWorld
import OpenSkyWorldInterface
import simd

/// What the hazard adapter reads. The session is a closure, because a reload
/// replaces it.
public struct HazardWorldDependencies {
    public let hazards: () -> HazardCoordinator
    public let combat: any CombatPort
    /// A closure, because session start replaces the coordinator.
    public let magic: () -> MagicCoordinator
    public let spellHits: () -> any SpellHitApplying
    public let gameSession: () -> GameSession?
    /// The wall clock, so a test can step the hazards by a known time.
    public let now: () -> Date
    /// The flight profile of a `PROJ`, for a cell's `PGRE` trap runes.
    public let projectileProfile: (ReferenceKey) -> ProjectileProfile?
    /// The actor `SetActorCause` stored on a reference.
    public var actorCause: (ReferenceKey) -> ReferenceKey? = { _ in nil }
    /// Whether the first actor is hostile to the second, who cast the hazard.
    public var isHostile: (ReferenceKey, ReferenceKey) -> Bool = { _, _ in true }

    public init(
        hazards: @escaping () -> HazardCoordinator,
        combat: any CombatPort,
        magic: @escaping () -> MagicCoordinator,
        spellHits: @escaping () -> any SpellHitApplying,
        gameSession: @escaping () -> GameSession?,
        now: @escaping () -> Date,
        projectileProfile: @escaping (ReferenceKey) -> ProjectileProfile? = { _ in nil }
    ) {
        self.hazards = hazards
        self.combat = combat
        self.magic = magic
        self.spellHits = spellHits
        self.gameSession = gameSession
        self.now = now
        self.projectileProfile = projectileProfile
    }
}

/// Answers `HazardWorld` from the session systems it is given.
public final class HazardWorldAdapter {
    /// A long frame steps as this, so a stall does not stack several hits.
    static let longestStep: Float = 0.25
    /// How far above a placed hazard its drop-to-ground ray starts.
    static let groundRayLift: Float = 32
    /// How far that ray reaches: 1024 below the hazard.
    static let groundRayLength: Float = 1056

    private let dependencies: HazardWorldDependencies
    public private(set) var store: HazardStore?
    public private(set) var hazardLaunchSettings = HazardLaunchSettings()
    var lastFrame: Date?
    private weak var streamer: CellStreamer?

    public init(_ dependencies: HazardWorldDependencies) {
        self.dependencies = dependencies
    }

    /// Without a stage, as in a test, it registers nothing.
    public convenience init(_ dependencies: HazardWorldDependencies, stage: SessionStage?) {
        self.init(dependencies)
        guard let stage else { return }
        streamer = stage.streamer
        store = stage.data.rules.lockTrapData.hazards
        hazardLaunchSettings = HazardLaunchSettings.resolve(store: stage.data.gameSettings)
        stage.streamer.events.cellHazards.register(.hazards) { [weak self] event in
            self?.load(event)
        }
        stage.streamer.events.onCellDetached.register(.hazards) { [weak self] cell in
            self?.hazards.cellDetached(cell)
        }
        let gameSession = stage.gameSession
        gameSession.frameSteps.register(.hazards) { [weak self, weak gameSession] _ in
            self?.tick(paused: gameSession?.worldSimPaused ?? true)
        }
    }

    var hazards: HazardCoordinator {
        dependencies.hazards()
    }

    func load(_ event: CellHazardEvent) {
        let placements = event.hazards.compactMap { hazard -> HazardPlacement? in
            guard let key = hazard.hazardKey, let spec = store?.spec(for: key) else { return nil }
            var placement = HazardPlacement(id: hazard.key, spec: spec, position: hazard.position)
            placement.scale = hazard.scale
            placement.rotation = simd_float3x3(MatrixMath.orientation(of: MatrixMath.placement(
                position: .zero, rotation: hazard.rotation, scale: 1
            )))
            return placement
        }
        hazards.load(placements, in: event.location)
        let runes = event.hazards.filter(\.isRune).compactMap { rune -> PlacedRuneSpec? in
            guard let key = rune.hazardKey, let profile = dependencies.projectileProfile(key)
            else { return nil }
            return PlacedRuneSpec(
                key: rune.key, profile: profile, position: rune.position, ownerFaction: rune.owner
            )
        }
        dependencies.combat.archery?.projectiles.loadPlacedRunes(runes, in: event.location)
    }

    /// `HAZD` flag 0x10: a ray from 32 units above the hazard, straight down, moves it to
    /// the hit point. Where the ray hits nothing, the hazard stays.
    public func grounded(_ position: SIMD3<Float>) -> SIMD3<Float> {
        groundHit(below: position)
            .map { position + SIMD3(0, 0, Self.groundRayLift - $0.distance) } ?? position
    }

    /// What the same ray meets.
    public func groundHit(below position: SIMD3<Float>) -> ShapeSweepHit? {
        dependencies.combat.sweepProjectile(ShapeSweepQuery.sphere(
            center: position + SIMD3(0, 0, Self.groundRayLift), radius: 0,
            direction: SIMD3(0, 0, -1), maximumDistance: Self.groundRayLength
        ))
    }

    /// Steps by the simulation clock, and not at all while a menu pauses the world.
    func tick(paused: Bool) {
        let now = dependencies.now()
        defer { lastFrame = paused ? nil : now }
        guard !paused, let lastFrame else { return }
        let seconds = Float(now.timeIntervalSince(lastFrame))
        hazards.step(min(seconds, Self.longestStep))
    }
}

extension HazardWorldAdapter {
    public func hazardSpec(for key: ReferenceKey) -> HazardSpec? {
        store?.spec(for: key)
    }

    public func hazardLook(for key: ReferenceKey) -> HazardLook? {
        store?.look(for: key)
    }
}

extension HazardWorldAdapter: HazardWorld {
    public func hazardCandidates() -> [MeleeTarget] {
        var targets = dependencies.combat.projectileTargets()
        if
            !targets.contains(where: { $0.key == .player }),
            let feet = dependencies.gameSession()?.locomotion.status.feetPosition
        {
            targets.append(MeleeTarget(key: .player, feet: feet))
        }
        return targets
    }

    public func hazardPayload(spell: ReferenceKey, hazard: ReferenceKey) -> SpellPayload? {
        dependencies.magic().caster?.spellbookAccess.record(spell)?.payload(caster: hazard)
    }

    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        dependencies.spellHits().applySpellHit(hit)
    }

    public func actor(_ actor: ReferenceKey, hasSpell spell: ReferenceKey) -> Bool {
        dependencies.magic().actor(actor, hasSpell: spell)
    }
}

extension HazardWorldAdapter {
    public func actor(_ actor: ReferenceKey, isHostileTo creator: ReferenceKey) -> Bool {
        dependencies.isHostile(actor, creator)
    }

    public func hazardCell(at position: SIMD3<Float>) -> CellSceneLocation? {
        guard let streamer else { return nil }
        if let interior = streamer.interiorScene {
            return interior.location
        }
        return streamer.composition.cells[CellGridManager.cellCoordinate(for: position)]?.location
    }

    public func hazardCause(of hazard: ReferenceKey) -> ReferenceKey? {
        dependencies.actorCause(hazard)
    }
}

extension HazardWorldAdapter: HazardWorldPort {}
