// A synced actor in a pair refuses draw and sheathe, and on the ground keeps its own height
// while the synced motion moves it.

@testable import OpenSkyActorPresentation
import OpenSkyWorldInterface
import Testing

struct SyncedPairTests {
    @Test func drawAndSheatheAreRefusedOnlyWhileSyncedInAPair() {
        #expect(SyncedActionRefusal.refuses("Unequip", isSynced: true, inPair: true))
        #expect(SyncedActionRefusal.refuses("weapequip", isSynced: true, inPair: true))
        #expect(!SyncedActionRefusal.refuses("Unequip", isSynced: false, inPair: true))
        #expect(!SyncedActionRefusal.refuses("Unequip", isSynced: true, inPair: false))
        #expect(!SyncedActionRefusal.refuses("attackStart", isSynced: true, inPair: true))
    }

    @Test func aLivingMoverKeepsItsHeightAndADeadOneIsPlacedWhole() {
        let pose = PairedActorPose(feet: SIMD3(10, 20, 300), heading: 1)
        let current = PairedActorPose(feet: SIMD3(0, 0, 100), heading: 0)
        let living = PairedAnimationCore.placedPose(pose, current: current, isPlacedWhole: false)
        #expect(living == PairedActorPose(feet: SIMD3(10, 20, 100), heading: 1))
        #expect(PairedAnimationCore.placedPose(pose, current: current, isPlacedWhole: true) == pose)
        #expect(PairedAnimationCore.placedPose(pose, current: nil, isPlacedWhole: false) == pose)
    }
}
