// The looks of the live hazards: they start, end by their graph, and give their models
// (docs/skyrim/magic/hazard-looks.md#the-end).

@testable import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyRendering
import simd
import Testing

@MainActor
struct EffectsCoordinatorHazardTests {
    private static func shown(
        _ number: UInt64, source: HazardSource = .spawned, model: String? = "wall.nif"
    ) -> ShownHazard {
        let spec = HazardSpec(
            hazard: .generated(1), name: "Wall", spell: nil, radius: 10, lifetime: 5,
            targetInterval: 1
        )
        var hazard = ActiveHazard(
            id: .generated(number), spec: spec, position: SIMD3(1, 2, 3), source: source
        )
        hazard.scale = 2
        return ShownHazard(hazard, look: HazardLook(model: model))
    }

    private static let running = HazardGraphs(
        status: { _ in .running(ended: false) }, raiseStop: { _ in true }
    )
    private static let cell = HazardSource.placed(.interior(FormID(0x900)))

    @Test func aHazardStartsOnceAndKeepsItsModel() {
        let effects = EffectsCoordinator()
        let hazard = Self.shown(1)
        #expect(effects.showHazards([hazard], seconds: 0.1).started == [hazard])
        #expect(effects.showHazards([hazard], seconds: 0.1) == HazardLookChanges())
        let model = effects.hazardModels.first
        #expect(model?.path == "wall.nif")
        #expect(model?.addOns == .whenFlagged)
        #expect(model?.transform.columns.3 == SIMD4(1, 2, 3, 1))
        #expect(model?.transform.columns.0 == SIMD4(2, 0, 0, 0))
    }

    /// Without a graph the model goes with the hazard, and its sound stops.
    @Test func aHazardWithoutAGraphGoesAtOnce() {
        let effects = EffectsCoordinator()
        let hazards = [Self.shown(1), Self.shown(2, model: nil)]
        _ = effects.showHazards(hazards, seconds: 0.1)
        #expect(effects.hazardModels.count == 1)
        #expect(effects.showHazards([], seconds: 0.1).stopped == hazards)
        #expect(effects.hazards.isEmpty)
    }

    /// The sound stops when the end begins, the light loses 0.1 an update, and the model
    /// goes after 3 s.
    @Test func aGraphPlaysTheEndOfASpawnedHazard() {
        var looks = HazardLooks()
        let hazard = Self.shown(1)
        _ = looks.step([hazard], seconds: 0.1, graphs: Self.running)
        #expect(looks.step([], seconds: 1, graphs: Self.running).stopped == [hazard])
        #expect(looks.step([], seconds: 1, graphs: Self.running) == HazardLookChanges())
        #expect(looks.live.map(\.lightLoss) == [0.2])
        _ = looks.step([], seconds: 0, graphs: Self.running)
        #expect(looks.live.map(\.lightLoss) == [0.2])
        _ = looks.step([], seconds: 2.5, graphs: Self.running)
        #expect(looks.live.isEmpty)
    }

    /// The same hazard made again starts a new look beside the one that ends.
    @Test func aNewHazardDoesNotTakeAnEndingLook() {
        var looks = HazardLooks()
        let hazard = Self.shown(1)
        _ = looks.step([hazard], seconds: 0.1, graphs: Self.running)
        _ = looks.step([], seconds: 0.1, graphs: Self.running)
        #expect(looks.step([hazard], seconds: 0.1, graphs: Self.running).started == [hazard])
        #expect(looks.live.count == 2)
    }

    @Test func aPlacedHazardGoesAtOnce() {
        var looks = HazardLooks()
        _ = looks.step([Self.shown(1, source: Self.cell)], seconds: 0.1, graphs: Self.running)
        #expect(looks.step([], seconds: 0.1, graphs: Self.running).stopped.count == 1)
        #expect(looks.live.isEmpty)
    }

    @Test func theEndEventOfTheGraphRemovesALiveHazard() {
        var looks = HazardLooks()
        let hazard = Self.shown(1)
        _ = looks.step([hazard], seconds: 0.1, graphs: Self.running)
        let changes = looks.step([hazard], seconds: 0.1, graphs: HazardGraphs(
            status: { _ in .running(ended: true) }, raiseStop: { _ in true }
        ))
        #expect(changes.ended == [hazard.id])
        #expect(changes.stopped == [hazard])
        #expect(looks.live.isEmpty)
    }
}
