// A modifier started for an actor follows the actor's centre each frame
// (docs/rendering/image-space.md#where-opensky-differs).

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyRenderCore
import OpenSkySessionTesting
import Testing

@MainActor
struct EffectsModifierTargetTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    /// A two-second modifier with no animated values.
    private static func modifier() throws -> ImageSpaceAdapter {
        var header = ESMFixture.u32(1) + ESMFixture.f32(2)
        header += ESMFixture.words(Array(repeating: 0, count: 42))
        header += ESMFixture.u32(0)
        header += ESMFixture.u32(0, 0, 0, 0, 0) + ESMFixture.u32(0) + ESMFixture.f32(0, 0)
        header += ESMFixture.u32(0, 0, 0) + ESMFixture.u8(0, 0, 0, 0) + ESMFixture.u32(0, 0, 0, 0)
        return try ImageSpaceAdapter(record: ESMFixture.record("IMAD", fields: [("DNAM", header)]))
    }

    @Test func anActorTargetMovesToTheActorsCentre() throws {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: SIMD3(1, 2, 3),
            capsule: PlayerCapsule(radius: 20, height: 120, eyeHeight: 100)
        )
        var modifiers = ImageSpaceModifierRuntime()
        try modifiers.start(Self.modifier(), key: Self.foe, target: ModifierTarget(actor: Self.foe))
        adapter.frames.retargetModifiers(&modifiers)
        #expect(modifiers.instances.first?.target == SIMD3(1, 2, 63))
    }

    @Test func modifiersWithoutAnActorTargetStayPut() throws {
        var modifiers = ImageSpaceModifierRuntime()
        try modifiers.start(Self.modifier(), key: Self.foe, target: ModifierTarget(point: .zero))
        adapter.frames.retargetModifiers(&modifiers)
        #expect(modifiers.instances.first?.target == .zero)
        #expect(host.fakeActorWorld.combatActorCalls.isEmpty)
    }
}
