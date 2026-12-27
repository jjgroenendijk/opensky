// Enable, delete, and position natives of `ObjectReference`: writes land in
// `WorldStateStore` and reads come from it. Activation and links are in
// `PapyrusNativeObjectReferenceLinkTests`.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeObjectReferenceTests {
    @Test func disableAndEnableWriteEnableStateAndIsEnabledReadsItBack() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("IsEnabled", returnType: .boolean) == .returned(.boolean(true)))

        #expect(fixture.call("Disable") == .returned(.none))
        #expect(fixture.session.worldState.component(
            ReferenceEnableState.self, for: fixture.key
        ) == .disabled)
        #expect(fixture.call("IsEnabled", returnType: .boolean) == .returned(.boolean(false)))
        #expect(fixture.call("IsDisabled", returnType: .boolean) == .returned(.boolean(true)))
        // The write carried the reference's resident cell, so the rebuild
        // fan-out is that one cell rather than every resident one.
        #expect(fixture.session.worldState.dirtyCount(in: PapyrusWorldFixture.cell) == 1)
        #expect(fixture.session.worldState.unattributedDirtyCount == 0)

        #expect(fixture.call("Enable") == .returned(.none))
        #expect(fixture.call("IsEnabled", returnType: .boolean) == .returned(.boolean(true)))
    }

    /// A session that draws nothing has no fade to wait for.
    @Test func disableWithAFadeActsAtOnceWithoutAScene() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("Disable", arguments: [.boolean(true)]) == .returned(.none))
        #expect(fixture.session.worldState.component(
            ReferenceEnableState.self, for: fixture.key
        ) == .disabled)
    }

    /// The enable parent decides, so a script cannot.
    @Test func enableAndDisableRefuseAReferenceWithAnEnableParent() throws {
        var parent = Data()
        parent.appendUInt32(0x901)
        let fixture = try PapyrusNativeReferenceFixture.make(
            extraFields: ESMFixture.field("XESP", parent + Data(count: 4))
        )
        for name in ["Enable", "EnableNoWait", "Disable", "DisableNoWait"] {
            #expect(PapyrusWorldFixture.isInvalidArguments(fixture.call(name)))
        }
        #expect(fixture.session.worldState.component(
            ReferenceEnableState.self, for: fixture.key
        ) == nil)
    }

    @Test func thePlayerCannotBeDeleted() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "Delete",
            receiver: fixture.session.world.objectHandle(for: .player)
        ))
        #expect(PapyrusWorldFixture.isInvalidArguments(result))
        #expect(fixture.session.worldState.component(
            ReferenceDeletionState.self, for: .player
        ) == nil)
    }

    @Test func deleteWritesRuntimeDeletionState() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("Delete") == .returned(.none))
        #expect(fixture.session.worldState.component(
            ReferenceDeletionState.self, for: fixture.key
        ) == .deleted)
        // Runtime deletion is what drops a reference from the drawn set.
        let state = try #require(fixture.session.bridge.referenceState(for: fixture.key))
        #expect(!state.isVisible)
    }

    @Test func positionGettersReadTheResolvedState() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("GetPositionX", returnType: .float) == .returned(.float(1)))
        #expect(fixture.call("GetPositionY", returnType: .float) == .returned(.float(2)))
        #expect(fixture.call("GetPositionZ", returnType: .float) == .returned(.float(3)))
    }

    @Test func aMovingActorReadsWhereItIsNow() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let live = ReferenceTransformOverride(position: [40, 50, 60], rotation: [0, 0, 1])
        fixture.session.bridge.natives.perception.liveTransform = { [key = fixture.key] in
            $0 == key ? live : nil
        }
        #expect(fixture.call("GetPositionX", returnType: .float) == .returned(.float(40)))
        #expect(fixture.session.bridge.referenceState(for: fixture.key)?.transform == live)
        #expect(
            fixture.session.worldState
                .component(ReferenceTransformOverride.self, for: fixture.key) == nil,
            "a read stores nothing"
        )
    }

    @Test func setPositionPreservesRotationScaleAndUnsetAxes() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        fixture.session.worldState.set(
            ReferenceTransformOverride(
                position: SIMD3<Float>(1, 2, 3),
                rotation: SIMD3<Float>(0.25, 0.5, 0.75),
                scale: 2
            ),
            for: fixture.key,
            in: PapyrusWorldFixture.cell
        )

        #expect(fixture.call("SetPosition", arguments: [.float(10)]) == .returned(.none))
        var written = try #require(fixture.session.worldState.component(
            ReferenceTransformOverride.self, for: fixture.key
        ))
        #expect(written.position == SIMD3<Float>(10, 2, 3))
        #expect(written.rotation == SIMD3<Float>(0.25, 0.5, 0.75))
        #expect(written.scale == 2)

        #expect(fixture.call(
            "SetPosition", arguments: [.float(4), .integer(5), .float(6)]
        ) == .returned(.none))
        written = try #require(fixture.session.worldState.component(
            ReferenceTransformOverride.self, for: fixture.key
        ))
        #expect(written.position == SIMD3<Float>(4, 5, 6))
        #expect(written.rotation == SIMD3<Float>(0.25, 0.5, 0.75))
        #expect(written.scale == 2)
        #expect(fixture.call("GetPositionZ", returnType: .float) == .returned(.float(6)))
    }

    @Test func setPositionRejectsMalformedCoordinates() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(PapyrusWorldFixture.isInvalidArguments(
            fixture.call("SetPosition", arguments: [.string("here")])
        ))
        #expect(PapyrusWorldFixture.isInvalidArguments(
            fixture.call("SetPosition", arguments: [.float(.nan)])
        ))
        #expect(PapyrusWorldFixture.isInvalidArguments(fixture.call("SetPosition")))
        #expect(fixture.session.worldState.component(
            ReferenceTransformOverride.self, for: fixture.key
        ) == nil)
    }

    /// A call with no receiver at all — a static-shaped call on a family that
    /// has none — fails rather than writing under a guessed key.
    @Test func worldCallWithoutAReceiverFails() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "Disable", receiver: nil
        ))
        #expect(PapyrusWorldFixture.isInvalidArguments(result))
        #expect(fixture.session.worldState.dirtyCount == 0)
    }
}
