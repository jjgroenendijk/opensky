// What a package's weapon flags do at its begin, end, and change events.
// See docs/engine/package-events.md.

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

    @Test func aWeaponDrawnPackageDrawsAtItsStartAndSheathesWhenItGoes() throws {
        try run(.begin, flags: .weaponDrawn)
        try run(.change, flags: .weaponDrawn)
        #expect(graphs.raiseCalls.map(\.event) == [
            AIPackageActsAdapter.drawWeaponEvent, AIPackageActsAdapter.sheatheWeaponEvent
        ])
        #expect(graphs.raiseCalls.allSatisfy { $0.actor == Self.actor })
    }

    @Test func anEventIdleGoesToTheIdleRuntimeWithItsConditions() {
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        let idle = ResolvedFormID(plugin: "base.esm", objectID: 0x900)
        adapter.packageMoves.playEventIdle(idle, on: Self.actor)
        #expect(idles.fireIdleCalls.count == 1)
        #expect(idles.fireIdleCalls.first?.ignoringConditions == false)
    }

    @Test func aWeaponsUnequippedPackageSheathesAtItsStart() throws {
        try run(.begin, flags: .weaponsUnequipped)
        #expect(graphs.raiseCalls.map(\.event) == [AIPackageActsAdapter.sheatheWeaponEvent])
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
