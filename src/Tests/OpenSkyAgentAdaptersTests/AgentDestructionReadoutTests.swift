// `state destruction` lists the newest explosions, the fading debris, the placed runes, and
// whether a kill cam plays; a session without a script bridge lists no objects.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct AgentDestructionReadoutTests {
    private let host = AgentHost()

    private var world: AgentWorldAdapter {
        AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    @Test func theReadListsBlastsRunesAndTheKillCam() throws {
        var report = ExplosionReport(
            name: "FireBlast", cause: .projectile, position: [1, 2, 3],
            damaged: [.generated(4): 12], soundsPlayed: 1, imageSpaceStrength: nil,
            hazardPlaced: false
        )
        report.objectsDamaged = [.generated(5): 40]
        report.enchanted = [.generated(4)]
        host.fakeCombat.explosions.reports = [report]
        var piece = DebrisPiece(
            path: "Ice.nif", position: [0, 0, 0], rotation: simd_quatf(angle: 0, axis: [0, 0, 1]),
            scale: 1, isPhysics: true, lifetime: 90, fadeSeconds: 1
        )
        piece.age = 89.5
        host.fakeCombat.explosions.debris = [piece]
        host.fakeMagic.runeMarkers = [RuneMarker(position: [4, 5, 6], projectile: nil, isLit: true)]
        host.fakeCinematicCamera.isPlaying = true
        host.fakeCinematicCamera.playedCount = 2
        host.fakeCinematicCamera.shotGlides = 3
        host.fakeCinematicCamera.shotCuts = 1
        host.fakeCinematicCamera.lastOutcome = "a kill cam already plays"

        let reply = try world.query(.destruction)

        #expect(reply.value(atPath: "objects") == .array([]))
        #expect(reply.value(atPath: "explosions.0.name") == .string("FireBlast"))
        #expect(reply.value(atPath: "debris.0.opacity") == .init(Float(0.5)))
        #expect(reply.value(atPath: "explosions.0.objectsDamaged") == .object([
            ReferenceKey.generated(5).description: .init(Float(40))
        ]))
        #expect(reply.value(atPath: "explosions.0.enchanted") == .array([
            .string(ReferenceKey.generated(4).description)
        ]))
        #expect(reply.value(atPath: "runes.0.lit") == .bool(true))
        #expect(reply.value(atPath: "killCamPlaying") == .bool(true))
        #expect(reply.value(atPath: "killCamsPlayed") == .init(2))
        #expect(reply.value(atPath: "killCamGlides") == .init(3))
        #expect(reply.value(atPath: "killCamCuts") == .init(1))
        #expect(reply.value(atPath: "killCamOutcome") == .string("a kill cam already plays"))
    }

    @Test func theReadListsTheLiveHazards() throws {
        let runtime = FakeHazardRuntimePort()
        let spec = HazardSpec(
            hazard: .generated(1), name: "FireDragonHazard", spell: nil, radius: 264, lifetime: 7,
            targetInterval: 0.3
        )
        runtime.active = [.generated(9): ActiveHazard(
            id: .generated(9), spec: spec, position: [1, 2, 3], source: .spawned
        )]
        host.fakeHazards.runtime = runtime
        host.fakeEffects.hazards = runtime.active.values.map {
            LiveHazard(number: 1, shown: ShownHazard($0, look: HazardLook()))
        }
        host.fakeEffects.particlesResult = (origin: .zero, live: [("Fire", 4), ("Smoke", 3)])

        let reply = try world.query(.destruction)

        #expect(reply.value(atPath: "hazards.0.name") == .string("FireDragonHazard"))
        #expect(reply.value(atPath: "hazards.0.position") == .init(SIMD3<Float>(1, 2, 3)))
        #expect(reply.value(atPath: "hazards.0.radius") == .init(Float(264)))
        #expect(reply.value(atPath: "hazards.0.secondsLeft") == .init(Float(7)))
        #expect(reply.value(atPath: "hazards.0.hits") == .init(0))
        #expect(reply.value(atPath: "hazards.0.particles") == .init(7))
    }
}
