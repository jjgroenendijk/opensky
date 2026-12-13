// One movement step reads each actor's race and speeds once.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
@testable import OpenSkyWorld
import Testing

@MainActor
struct NPCFrameLookupsTests {
    @Test func eachActorIsReadOncePerStep() {
        let lookups = NPCFrameLookups()
        let horse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x10)
        var reads = 0
        for _ in 0 ..< 3 {
            #expect(!lookups.isPushable(horse) { _ in reads += 1
                return false
            })
            #expect(lookups.waterPushRace(horse) { _ in reads += 1
                return .normal
            } == .normal)
            _ = lookups.movementSpeeds(horse) { _ in reads += 1
                return ActorMovementSpeeds()
            }
        }
        #expect(reads == 3)
        #expect(lookups.isPushable(.player) { _ in true })
    }
}
