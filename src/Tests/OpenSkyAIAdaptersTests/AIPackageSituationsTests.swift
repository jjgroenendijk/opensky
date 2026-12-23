// Which NPCs react to a body or a fight near them
// (docs/skyrim/dialogue/watching-and-bodies.md#override-packages).

import OpenSkyActorsInterface
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageSituationsTests {
    private let host = AIHost()
    private let packages = FakeActorPackageRuntimePort()
    private let perception = FakePerceptionRuntimePort()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let body = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    init() {
        host.fakePackages.runtime = packages
        host.fakePerception.runtime = perception
        perception.noticesResult = true
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.actor, feet: .zero),
            CombatActorObservation(key: Self.body, feet: SIMD3(100, 0, 0), isDead: true)
        ]
    }

    private func situation() -> PackageSituation? {
        AIWorldAdapter(game: host, stage: nil).worlds
            .packageSituations(of: [Self.actor])[Self.actor]
    }

    private func run(interruptFlags: UInt16) throws {
        let package = try PackageRuntimeFixture.package(id: 0x101, interruptFlags: interruptFlags)
        packages.currentPackageResult = ResolvedPackage(
            package: package, templateChain: [], procedure: .sandbox, ridesHorse: false,
            definition: package, tree: PackageProcedureTree(single: .sandbox)
        )
    }

    @Test func onlyAPackageThatGreetsCorpsesReactsToABody() throws {
        #expect(situation() == nil)
        try run(interruptFlags: Package.watchesFightsFlag)
        #expect(situation() == nil)
        try run(interruptFlags: Package.greetsCorpsesFlag)
        #expect(situation() == .observeDeadBody)
    }

    @Test func anActorThatDoesNotNoticeTheBodyDoesNotReact() throws {
        try run(interruptFlags: Package.greetsCorpsesFlag)
        perception.noticesResult = false
        #expect(situation() == nil)
        #expect(perception.noticesCalls.map(\.target) == [Self.body])
        #expect(perception.noticesCalls.map(\.observer) == [Self.actor])
    }

    /// The override package that answers the body has no flag of its own to keep it running.
    @Test func theAnswerToABodyKeepsRunningWithoutTheFlag() throws {
        try run(interruptFlags: 0)
        packages.sourceResult = .situation(.observeDeadBody)
        #expect(situation() == .observeDeadBody)
    }
}
