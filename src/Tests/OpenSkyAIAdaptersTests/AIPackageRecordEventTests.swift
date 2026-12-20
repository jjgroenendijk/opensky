// What a package's own record does at its begin, end, and change events, and the stance
// its flags ask at each update. See docs/skyrim/ai/package-events.md.

import Foundation
@testable import OpenSkyAIAdapters
@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageRecordEventTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let graphs = FakeActorGraphPort()
    private static let actor = PackageRuntimeFixture.key(0x711)

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        host.fakeActorGraphWorld.graphs = graphs
        host.fakeStreamer.residents.residentActorEntryResult =
            try PackageRuntimeFixture.residentActor(0x711, base: 0x710)
    }

    private func run(
        _ kind: PackageScriptEvent.Kind, flags: Package.GeneralFlags, actor: ReferenceKey = actor
    ) throws {
        try adapter.worlds.packageProcedure(PackageScriptEvent(
            kind: kind, actor: actor,
            package: PackageRuntimeFixture.package(id: 0x800, flags: flags)
        ))
    }

    /// The weapon flags act at each update through the combat loop, not at the events.
    @Test func theEventsLeaveTheWeaponAlone() throws {
        try run(.begin, flags: .weaponDrawn)
        try run(.change, flags: .weaponDrawn)
        try run(.begin, flags: .weaponsUnequipped)
        #expect(graphs.raiseCalls.isEmpty)
    }

    @Test func alwaysSneakReachesTheActorsGraph() {
        adapter.worlds.setPackageActorSneaking(Self.actor, sneaks: true)
        #expect(graphs.setSneakingCalls.map(\.sneaks) == [true])
        #expect(!adapter.worlds.packageActorStandsInOwnedCell(Self.actor), "no cell is loaded")
    }

    @Test func anEventIdleGoesToTheIdleRuntimeWithItsConditions() {
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        let idle = ResolvedFormID(plugin: "base.esm", objectID: 0x900)
        adapter.packageMoves.playEventIdle(idle, on: Self.actor)
        #expect(idles.fireIdleCalls.count == 1)
        #expect(idles.fireIdleCalls.first?.ignoringConditions == false)
    }

    @Test func aPackageWithoutAWeaponFlagRaisesNothing() throws {
        try run(.begin, flags: [])
        try run(.end, flags: [])
        #expect(graphs.raiseCalls.isEmpty)
        #expect(host.fakeStoryWorld.sayTopicCalls.isEmpty)
    }

    @Test func anActorThatIsNotLoadedDoesNothing() throws {
        host.fakeStreamer.residents.residentActorEntryResult = nil
        try run(.begin, flags: .weaponDrawn)
        #expect(graphs.raiseCalls.isEmpty)
    }

    @Test func thePlayerKeepsItsWeapon() throws {
        try run(.begin, flags: .weaponDrawn, actor: .player)
        #expect(graphs.raiseCalls.isEmpty)
    }
}
