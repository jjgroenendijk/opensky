// A saved paired idle plays again on both actors, and is refused without its partner
// (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct PairedIdleSaveTests {
    private static let lead = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
    private static let partner = ReferenceKey.plugin(name: "skyrim.esm", objectID: 2)
    private static let idle = ResolvedFormID(plugin: "Base.esm", objectID: 0x10)
    private static let play = SavedIdlePlay(idle: idle, target: partner)

    /// The coordinator holds its world weakly.
    private let world = PairedIdleWorld()

    private func idles() throws -> IdleCoordinator {
        let record = ESMFixture.recordBytes("IDLE", formID: 0x10, fields: [
            ("EDID", ESMFixture.zstring("pa_HugA")), ("ENAM", ESMFixture.zstring("pa_HugA")),
            ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
            ("ANAM", ESMFixture.u32(0x08, 0)),
            ("DATA", ESMFixture.u8(0, 0, 0, 0) + ESMFixture.u16(0))
        ])
        let action = ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
            ("EDID", ESMFixture.zstring("ActionIdle"))
        ])
        let store = try IdleStore(plugins: [(
            "Base.esm",
            ESMFixture.plugin(records: [action, record])
        )])
        let idles = IdleCoordinator(world: world, data: IdleSessionData(
            store: store, files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in
                throw BehaviorFixtureError.noSplineAnimation
            }),
            conditionFunctions: .empty
        ))
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        let playback = ActorAnimationPlayback(
            actor: FormID(1),
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                binding: spline.binding
            ),
            models: []
        )
        idles.actorPlayback = { _ in playback }
        world.takesEvent = [Self.lead, Self.partner]
        world.halves["HugA"] = BehaviorSynchronizedMark(
            getToMarkTime: 0, reorientsSupportCharacter: true
        )
        return idles
    }

    private func replay(
        _ idles: IdleCoordinator, partner: IdleActorPresence? = nil
    ) {
        var actors = [Self.lead: IdleActorPresence(
            key: Self.lead, feet: .zero, procedure: nil, isDead: false
        )]
        actors[Self.partner] = partner
        idles.replaySavedPlays(actors: actors)
    }

    private static func presence(isDead: Bool = false) -> IdleActorPresence {
        IdleActorPresence(key: partner, feet: .zero, procedure: nil, isDead: isDead)
    }

    @Test func aPairPlaysAgainOnBothActors() throws {
        let idles = try idles()
        idles.fireIdle(Self.idle, on: Self.lead, target: Self.partner, ignoringConditions: false)
        #expect(idles.savedIdlePlays() == [Self.lead: Self.play])

        idles.restoreIdlePlays([Self.lead: Self.play])
        #expect(idles.pairs.isEmpty)
        world.startingGraphs = [Self.partner]
        world.raised = []
        replay(idles, partner: Self.presence())
        #expect(world.raised.isEmpty, "the partner's graph is not up yet")
        world.startingGraphs = []
        replay(idles, partner: Self.presence())
        #expect(world.raised.map(\.event) == ["pa_HugA", "HugA"])
        #expect(idles.pairs.map(\.partner) == [Self.partner])
    }

    @Test func aPairWithoutItsPartnerIsRefused() throws {
        let idles = try idles()
        idles.restoreIdlePlays([Self.lead: Self.play])
        replay(idles)
        #expect(idles.savedIdlePlays().isEmpty, "the partner is not loaded")

        idles.restoreIdlePlays([Self.lead: Self.play])
        replay(idles, partner: Self.presence(isDead: true))
        #expect(idles.savedIdlePlays().isEmpty, "the partner is dead")

        idles.restoreIdlePlays([Self.lead: Self.play])
        world.halves = [:]
        replay(idles, partner: Self.presence())
        #expect(idles.savedIdlePlays().isEmpty, "the partner has no such clip")
        #expect(world.raised.isEmpty)
    }

    /// Behind the loading screen the partner may still be on its way.
    @Test func aPairWaitsWhileTheWorldLoads() throws {
        let idles = try idles()
        world.isIdleWorldCovered = true
        idles.restoreIdlePlays([Self.lead: Self.play])
        replay(idles)
        #expect(idles.savedIdlePlays() == [Self.lead: Self.play])
        #expect(world.raised.isEmpty)
    }
}
