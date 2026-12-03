// The ranged kill cam reads its shot and target through the combat ports, the release
// check's damage reads the spell through magic, and objects need the script bridge.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct RangedKillCamAdapterTests {
    private let host = CombatHost()
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private var cinematic: CinematicCameraWorldAdapter {
        CinematicCameraWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    /// A frame without a shot leaves alone a pose another user set, such as the map's,
    /// and clears only a shot the kill cam put on the view itself.
    @Test func anEmptyFrameClearsOnlyTheKillCamsOwnShot() {
        let session = FakeGameSessionPort()
        session.isCinematicCameraEngaged = true
        host.gameSession = session
        let cinematic = cinematic
        let none = CinematicFrame(pose: nil, shake: .zero, timeScale: 1)
        cinematic.apply(none)
        #expect(session.setCinematicCameraCalls.isEmpty)
        let shot = CinematicCameraPose(eye: .one, lookAt: .zero, avoidsGeometry: true)
        cinematic.apply(CinematicFrame(pose: shot, shake: .zero, timeScale: 1))
        cinematic.apply(none)
        cinematic.apply(none)
        #expect(session.setCinematicCameraCalls.map(\.pose) == [shot, nil])
    }

    @Test func aShotThatLandedHasNoAnchor() {
        #expect(cinematic.cinematicProjectileAnchor(3) == nil)
    }

    @Test func aTargetNotInTheWorldCountsAsDead() {
        #expect(cinematic.cinematicTargetIsDead(Self.foe))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.foe, feet: .zero)
        #expect(!cinematic.cinematicTargetIsDead(Self.foe))
    }

    @Test func thePassedCheckStartsTheCamera() {
        CombatWorldAdapter(game: host).impactEffects.playRangedKillCam(
            projectile: 4,
            target: Self.foe
        )
        #expect(host.fakeCinematicCamera.playRangedKillCamCalls.map(\.id) == [4])
    }

    @Test func aSpellsDamageComesFromMagic() {
        host.fakeMagic.healthDamageResult = 25
        let spell = SpellPayload(
            spell: Self.foe, sourcePlugin: "base.esm", caster: .player, entries: [],
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Firebolt"
        )
        #expect(CombatWorldAdapter(game: host).spellHealthDamage(spell) == 25)
    }

    @Test func aWorldWithoutAScriptBridgeHasNoObjectsToDamage() {
        let adapter = CombatWorldAdapter(game: host)
        #expect(adapter.destructibleObjects(within: 100, of: .zero).isEmpty)
        #expect(!adapter.damageDestructible(Self.foe, amount: 5))
        #expect(adapter.destructibleKey(reference: FormID(0x20)) == nil)
    }
}
