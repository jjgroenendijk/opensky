// A package's own idle list goes to a still actor without a marker, and goes away when
// the actor walks, dies, or leaves.

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import Testing

@MainActor
struct IdlePackageListTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
    private static let package = FormID(0x500)

    private static func presence(still: Bool, dead: Bool = false) -> IdleActorPresence {
        var presence = IdleActorPresence(
            key: actor, feet: .zero, procedure: nil, isDead: dead
        )
        presence.isStill = still
        presence.packageIdles = IdlePackageList(
            package: package,
            idles: [ResolvedFormID(plugin: "skyrim.esm", objectID: 0x600)],
            flags: 0,
            timer: 2
        )
        return presence
    }

    @Test func aStillActorTakesItsPackagesList() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let packages = IdleCoordinator.PackageIdles(owner: idles)
        packages.update(actors: [Self.actor: Self.presence(still: true)])
        #expect(idles.sessions[Self.actor]?.packageList == Self.package)
        #expect(idles.sessions[Self.actor]?.nextEntry == 0)
    }

    @Test func aWalkingOrDeadActorHasNoList() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let packages = IdleCoordinator.PackageIdles(owner: idles)
        packages.update(actors: [Self.actor: Self.presence(still: false)])
        #expect(idles.sessions[Self.actor] == nil)
        packages.update(actors: [Self.actor: Self.presence(still: true, dead: true)])
        #expect(idles.sessions[Self.actor] == nil)
    }

    @Test func anActorThatLeavesLosesItsList() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let packages = IdleCoordinator.PackageIdles(owner: idles)
        packages.update(actors: [Self.actor: Self.presence(still: true)])
        packages.update(actors: [:])
        #expect(idles.sessions[Self.actor] == nil)
    }

    /// Without idle records nothing can be picked, so the session stays as it was.
    @Test func selectingWithoutRecordsChangesNothing() {
        let idles = IdleCoordinator(world: nil, data: nil)
        let packages = IdleCoordinator.PackageIdles(owner: idles)
        packages.update(actors: [Self.actor: Self.presence(still: true)])
        packages.select(for: Self.presence(still: true), now: 1)
        #expect(idles.sessions[Self.actor]?.reselectAt == 0)
    }
}
