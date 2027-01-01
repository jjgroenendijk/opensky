// `OnLocationChange` of actors that are not loaded, and of a teleport
// (docs/skyrim/scripting/papyrus-world.md#change-of-location).

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorLocationWatchTests {
    private static let actor = ReferenceKey.plugin(
        name: PapyrusWorldFixture.pluginName, objectID: 0x77
    )
    private static let town = ResolvedFormID(
        plugin: PapyrusWorldFixture.pluginName, objectID: 0x20
    )
    private static let house = CellSceneLocation.interior(FormID(0x50))
    private static let wild = CellSceneLocation.exterior(CellCoordinate(x: 9, y: 9))

    private let world = PlacesWorld()
    private let watch = ActorLocationWatch()
    private let session: PapyrusWorldFixture.Session

    init() {
        session = PapyrusWorldFixture.session(objects: [], entries: [])
        world.cells = [Self.house: Self.town, Self.wild: nil]
        let entry = RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x77), isPersistent: true,
            record: .actor(PlacedActor(
                spawnedBase: FormID(0x700),
                placement: PlacedReference.Placement(position: .zero, rotation: .zero),
                scale: 1, formID: FormID(0x77)
            ))
        )
        session.references.pluginPlacements[Self.actor] = PluginPlacement(
            entry: entry, home: Self.house
        )
        #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
    }

    private func move(to cell: CellSceneLocation) {
        session.worldState.set(ReferenceRelocation(location: cell), for: Self.actor)
    }

    @Test func anActorThatIsNotLoadedHearsItsMove() {
        move(to: Self.wild)
        #expect(watch.changes(in: world, bridge: session.bridge)
            == [ActorLocationChange(actor: Self.actor, old: Self.town, new: nil)])
        #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
    }

    /// The lookup reads records, so a move that waits must not repeat it each frame.
    @Test func aMoveThatWaitsLooksItsTargetUpOnce() {
        world.locations = [Self.actor: Self.town]
        move(to: Self.wild)
        _ = watch.changes(in: world, bridge: session.bridge)
        let lookups = world.lookups
        for _ in 0 ..< 3 {
            #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
        }
        #expect(world.lookups == lookups)
    }

    /// The change is told once the actor itself stands at the new place.
    @Test func aTeleportOfALoadedActorIsToldTwice() {
        world.locations = [Self.actor: Self.town]
        #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
        session.bridge.runState.teleportedActors = [Self.actor]
        move(to: Self.wild)
        #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
        world.locations = [Self.actor: nil]
        #expect(watch.changes(in: world, bridge: session.bridge).count == 2)
        world.locations = [Self.actor: Self.town]
        #expect(watch.changes(in: world, bridge: session.bridge).count == 1)
    }

    @Test func aLoadIsNoMove() {
        move(to: Self.wild)
        watch.reset(bridge: session.bridge)
        #expect(watch.changes(in: world, bridge: session.bridge).isEmpty)
    }
}

private final class PlacesWorld: ScriptWorld {
    let crosshairReference: FormID? = nil
    let gameClock: GameClock? = nil
    let playerLocation: ResolvedFormID?? = nil
    let playerPlacements = 0
    var locations: [ReferenceKey: ResolvedFormID?] = [:]
    var cells: [CellSceneLocation: ResolvedFormID?] = [:]
    private(set) var lookups = 0

    func referenceKey(formID _: FormID) -> ReferenceKey? {
        nil
    }

    func actorLocations() -> [ReferenceKey: ResolvedFormID?] {
        locations
    }

    func location(ofCell cell: CellSceneLocation, worldspace _: String?) -> ResolvedFormID?? {
        lookups += 1
        return cells[cell]
    }
}
