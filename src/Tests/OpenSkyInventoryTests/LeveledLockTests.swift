// Leveled locks (`XLOC` flag 0x04): the level they show at an encounter level, and the
// coordinator using it while the stored level stays authored.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct LeveledLockTests {
    @Test(arguments: [
        (UInt8(25), 30, UInt8(55)), (50, 1, 51), (50, 26, 76), (1, 0, 1), (75, 40, 99),
        (100, 1, 99), (255, 50, 255), (0, 5, 5), (25, -3, 25)
    ])
    func aLeveledLockAddsTheEncounterLevel(authored: UInt8, level: Int, shown: UInt8) {
        #expect(LockCore.leveledLevel(authored: authored, encounterLevel: level) == shown)
    }

    @Test func onlyTheWholePartOfTheMultiplierCounts() {
        #expect(LockCore.leveledLevel(authored: 1, encounterLevel: 10, levelMultiplier: 2.9) == 21)
        #expect(LockCore.leveledLevel(authored: 1, encounterLevel: 10, levelMultiplier: .nan) == 1)
    }

    static func leveledDoor(_ level: LockLevel) -> InteractionTarget {
        let interaction = PlacedInteraction(
            reference: LockCoordinatorTests.door,
            base: LockCoordinatorTests.doorBase,
            position: .zero,
            name: "Fixture Door",
            action: .open,
            actionLabel: InteractionAction.open.defaultLabel,
            sounds: nil,
            lock: LockData(level: level, key: nil, flags: 0x04)
        )
        return InteractionTarget(interaction: interaction, hitPosition: .zero, distance: 1)
    }

    @Test func theGateAndThePromptUseTheShownBand() throws {
        let world = FakeLockWorld()
        world.level = 22
        let rig = try LockCoordinatorTests.coordinator(picks: 1, world: world)
        let target = Self.leveledDoor(.novice)
        #expect(rig.locks.gate(target).value == .locked(level: 23, key: nil))
        #expect(rig.locks.labelled(target.interaction).name == "Fixture Door (Apprentice)")
        let lock = try #require(rig.locks.lock(of: target.interaction))
        #expect(lock.isLeveled && lock.state.level == 1 && lock.shownLevel == 23)
        try rig.locks.beginLockpicking(target)
        #expect(rig.locks.session?.parameters.difficulty == .apprentice)
        world.level = 0
        #expect(rig.locks.labelled(target.interaction).name == "Fixture Door (Novice)")
        withExtendedLifetime(rig) {}
    }

    @Test func aLevelSetByScriptNoLongerScales() throws {
        let world = FakeLockWorld()
        world.level = 40
        let rig = try LockCoordinatorTests.coordinator(world: world)
        let target = Self.leveledDoor(.novice)
        let entry = try #require(
            rig.harness.runtime.references?.referenceEntry(formID: target.interaction.reference)
        )
        rig.harness.runtime.store.set(
            ReferenceLockState(isLocked: true, level: 25, key: nil), for: entry.key, in: nil
        )
        let lock = try #require(rig.locks.lock(of: target.interaction))
        #expect(!lock.isLeveled && lock.shownLevel == 25)
        withExtendedLifetime(rig) {}
    }
}
