// Lock natives of `ObjectReference`: `Lock`, `SetLockLevel`, and the reads write and
// read the same `ReferenceLockState` the use-key gate checks.

import Foundation
import OpenSkyFormatsTesting
import OpenSkyInventoryInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeLockTests {
    @Test func aReferenceWithoutXLOCReadsUnlocked() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(false)))
        #expect(fixture.call("GetLockLevel", returnType: .integer) == .returned(.integer(0)))
        #expect(fixture.call("GetKey", returnType: .object("Key")) == .returned(.none))
    }

    @Test func lockWritesTheStateTheGateReads() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("Lock") == .returned(.none))
        #expect(fixture.session.worldState.component(ReferenceLockState.self, for: fixture.key)
            == ReferenceLockState(isLocked: true, level: 1, key: nil))
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(true)))
        #expect(fixture.call("Lock", arguments: [.boolean(false)]) == .returned(.none))
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(false)))
    }

    @Test func anUnlockOfAReferenceWithNoLockMakesNone() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("Lock", arguments: [.boolean(false)]) == .returned(.none))
        #expect(fixture.session.worldState.component(
            ReferenceLockState.self, for: fixture.key
        ) == nil)
    }

    @Test func aLockClosesAnOpenDoorFirst() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        _ = fixture.call("SetOpen", arguments: [.boolean(true)])
        _ = fixture.call("Lock")
        #expect(fixture.session.worldState.component(
            ReferenceActivationState.self, for: fixture.key
        )?.isOpen == false)
    }

    /// `XLOC`: level 25, no key, and the leveled flag 0x04.
    @Test func aLeveledLockAnswersItsScaledLevel() throws {
        var lock = Data([25, 0, 0, 0, 0, 0, 0, 0, 4])
        lock.append(Data(count: 11))
        let fixture = try PapyrusNativeReferenceFixture.make(
            extraFields: ESMFixture.field("XLOC", lock)
        )
        fixture.session.bridge.natives.session.lockEncounterLevel = { _ in 12 }
        #expect(fixture.call("GetLockLevel", returnType: .integer) == .returned(.integer(37)))
        _ = fixture.call("SetLockLevel", arguments: [.integer(50)])
        #expect(fixture.call("GetLockLevel", returnType: .integer) == .returned(.integer(50)))
    }

    @Test func onlyALockAsTheOwnerIsKeptForTheLockLists() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        _ = fixture.call("Lock", arguments: [.boolean(true)])
        _ = fixture.call("Lock", arguments: [.boolean(true), .boolean(false)])
        #expect(fixture.session.bridge.gameNatives.ownerLocks.isEmpty)
        _ = fixture.call("Lock", arguments: [.boolean(false), .boolean(true)])
        #expect(fixture.session.bridge.gameNatives.ownerLocks
            == [PapyrusOwnerLock(reference: fixture.key, isLocked: false)])
    }

    @Test func setLockLevelKeepsTheLockedFlag() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        _ = fixture.call("Lock")
        #expect(fixture.call("SetLockLevel", arguments: [.integer(75)]) == .returned(.none))
        #expect(fixture.call("GetLockLevel", returnType: .integer) == .returned(.integer(75)))
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(true)))
        #expect(fixture.call("SetLockLevel", arguments: [.integer(900)]) == .returned(.none))
        #expect(fixture.call("GetLockLevel", returnType: .integer) == .returned(.integer(255)))
    }
}
