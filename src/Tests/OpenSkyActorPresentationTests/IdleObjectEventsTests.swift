// The events of an actor's own graph put animation objects in its hand. Editor IDs are invented.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct IdleObjectEventsTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x600)

    nonisolated private static func clip() throws -> ActorAnimationClip {
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        return ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
            binding: spline.binding,
            skeletonMeshPath: "meshes\\actors\\test\\character assets\\skeleton.nif"
        )
    }

    private static func idles(world: PairedIdleWorld) throws -> IdleCoordinator {
        let axe = ESMFixture.recordBytes("ANIO", formID: 0x10, fields: [
            ("EDID", ESMFixture.zstring("TestAxe")),
            ("BNAM", ESMFixture.zstring("TestAxeUnequip"))
        ])
        var data = try IdleSessionData(
            store: IdleStore(plugins: [("Test.esm", ESMFixture.plugin(records: [axe]))]),
            files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in try clip() }),
            conditionFunctions: .empty
        )
        data.objectWorker = ImmediateAssetLoadWorker { key in
            .attached(editorID: key.editorID, modelPath: key.editorID + ".nif", bone: "Hand")
        }
        return IdleCoordinator(world: world, data: data)
    }

    /// The end of an idle leaves the object, because the graph showed it.
    @Test func theGraphShowsAnObjectUntilItsOwnUnequipEvent() throws {
        let world = PairedIdleWorld()
        let idles = try Self.idles(world: world)
        let body = try ActorAnimationPlayback(actor: FormID(0x600), clip: Self.clip(), models: [])
        idles.actorPlayback = { _ in body }
        idles.hearObjectEvents(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], from: Self.actor)
        idles.refreshObjects()
        #expect(world.props[Self.actor]?.map(\.modelPath) == ["testaxe.nif"])
        #expect(world.props[Self.actor]?.map(\.isShown) == [true])
        idles.endObjects(of: Self.actor)
        #expect(world.props[Self.actor]?.count == 1)
        idles.hearObjectEvents(["TestAxeUnequip"], from: Self.actor)
        #expect(world.props[Self.actor]?.isEmpty == true)
    }

    /// The player has no playback, but its third-person body holds objects too.
    @Test func thePlayerHoldsAnObject() throws {
        let world = PairedIdleWorld()
        let idles = try Self.idles(world: world)
        idles.hearObjectEvents(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], from: .player)
        idles.refreshObjects()
        #expect(world.props[.player]?.map(\.isShown) == [true])
        idles.hearObjectEvents(["TestAxeUnequip"], from: .player)
        #expect(world.props[.player]?.isEmpty == true)
    }

    @Test func anActorWithoutABodyShowsNoObject() throws {
        let world = PairedIdleWorld()
        let idles = try Self.idles(world: world)
        idles.hearObjectEvents(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], from: Self.actor)
        idles.refreshObjects()
        #expect(world.props.isEmpty)
    }
}
