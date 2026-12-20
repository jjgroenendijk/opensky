// A trap's shot leaves from the first launch node its running graph has. See
// docs/skyrim/formats/item-records.md, the embedded weapon node.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsTrapLaunchNodeTests {
    private let host = CombatHost()
    private static let trap = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)

    @Test func theFirstNodeTheGraphHasIsTheLaunchPoint() throws {
        let weapon = EffectsTrapWeapon(game: host)
        #expect(weapon.launchNode(of: Self.trap, nodes: ["ProjectileNode"]) == nil)
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let placed = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x50, data: fields)
        ))
        host.fakeStreamer.referenceEntryKeyResult = RuntimeReferenceEntry(
            key: Self.trap, formID: FormID(0x50), isPersistent: true, record: .reference(placed)
        )
        let objects = FakeObjectBehaviorPort()
        objects.worldBoneResult = MatrixMath.translation(SIMD3(10, 20, 30))
        host.fakeObjectAnimationWorld.objects = objects
        let point = weapon.launchNode(of: Self.trap, nodes: ["BallistaNode", "##ProjectileNode"])
        #expect(point == SIMD3(10, 20, 30))
        #expect(objects.worldBoneCalls.map(\.name) == ["BallistaNode"])
        #expect(objects.worldBoneCalls.map(\.reference) == [0x50])
    }

    @Test func theShotLeavesFromTheNodeElseFromTheSource() throws {
        let weapon = EffectsTrapWeapon(game: host)
        #expect(weapon.shooter(at: Self.trap, nodes: ["ProjectileNode"]) == nil)
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let placed = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x50, data: fields)
        ))
        let entry = RuntimeReferenceEntry(
            key: Self.trap, formID: FormID(0x50), isPersistent: true, record: .reference(placed)
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.referenceStateResult = ReferenceState(baseline: entry)
        host.fakeScripts.bridge = bridge
        #expect(weapon.shooter(at: Self.trap, nodes: ["ProjectileNode"])?.origin == .zero)
        host.fakeStreamer.referenceEntryKeyResult = entry
        let objects = FakeObjectBehaviorPort()
        objects.worldBoneResult = MatrixMath.translation(SIMD3(1, 2, 3))
        host.fakeObjectAnimationWorld.objects = objects
        #expect(weapon.shooter(at: Self.trap, nodes: ["ProjectileNode"])?.origin == SIMD3(1, 2, 3))
    }
}
