// The open state of the doors as the adapter keeps it: what a use, an animation's end, and an
// unload store. See docs/skyrim/world/doors.md.

@testable import OpenSkyActorAdapters
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct DoorOpenStateTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    /// The door's sequence decides whether the fade waits; a graph alone does not.
    @Test func aLoadDoorWaitsForItsSequenceAndNotForItsGraph() {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let door = FormID(0x10)
        host.fakeObjectBehaviors.sendResult = true
        #expect(!objects.openLoadDoor(door), "only a graph")
        #expect(host.fakeObjectBehaviors.sendCalls.map(\.event) == ["Open"])
        host.fakeSequenceDoors.swingOpenResult = true
        #expect(objects.openLoadDoor(door))
        #expect(host.fakeSequenceDoors.swingOpenCalls == [0x10, 0x10])
        host.fakeSequenceDoors.isLoadDoorMovingResult = true
        #expect(objects.isLoadDoorMoving(door))
    }

    @Test func theEndOfTheOpenSequenceReachesTheStreamer() {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        objects.objectGraphFired("Open", from: 0x10)
        #expect(host.fakeStreamer.loadDoorOpenedCalls.isEmpty, "a graph event is not the end")
        objects.run([.loadDoorOpened(reference: 0x10), .loadDoorLeft(reference: 0x11)])
        #expect(host.fakeStreamer.loadDoorOpenedCalls == [FormID(0x10)])
        #expect(host.fakeStreamer.loadDoorLeftCalls == [FormID(0x11)])
    }

    /// The stored state of a load door is open only while a use opens it.
    @Test func aUsedLoadDoorIsStoredOpenUntilItsOpenSequenceEnds() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let entry = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x10), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeSequenceDoors.swingOpenResult = true
        let stored = { [host] in
            host.fakeWorldState.setCalls
                .compactMap { ($0.component as? ReferenceActivationState)?.isOpen }
        }
        var state = ReferenceState(baseline: entry)
        host.fakeWorldState.resolvedStateResult = state
        #expect(!objects.isLoadDoorOpen(FormID(0x10)))
        #expect(objects.openLoadDoor(FormID(0x10)))
        #expect(stored() == [true])

        state.activation.isOpen = true
        host.fakeWorldState.resolvedStateResult = state
        #expect(objects.isLoadDoorOpen(FormID(0x10)))
        objects.run([.loadDoorOpened(reference: 0x10)])
        #expect(stored() == [true, false])
        objects.run([.loadDoorLeft(reference: 0x10)])
        #expect(stored() == [true, false, false])
        host.fakeSequenceDoors.openStateCodeResult = 4
        #expect(!objects.isLoadDoorOpen(FormID(0x10)), "the animation decides")
    }

    /// The player leaves by a script while the door swings, so its cell unloads.
    @Test func aLoadDoorThatUnloadsWhileItOpensIsStoredClosed() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let entry = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x10), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeSequenceDoors.swingOpenResult = true
        var state = ReferenceState(baseline: entry)
        host.fakeWorldState.resolvedStateResult = state
        #expect(objects.openLoadDoor(FormID(0x10)))
        state.activation.isOpen = true
        host.fakeWorldState.resolvedStateResult = state
        host.fakeStreamer.referenceEntryFormIDResult = nil
        objects.run([.loadDoorLeft(reference: 0x10), .loadDoorLeft(reference: 0x10)])
        let stored = host.fakeWorldState.setCalls
            .compactMap { ($0.component as? ReferenceActivationState)?.isOpen }
        #expect(stored == [true, false])
    }

    /// A door without an animation has only its stored state. Doors that are not closed cut
    /// the navmesh, in the order of their FormIDs.
    @Test func theDoorsThatAreNotClosedCutTheNavmesh() throws {
        let objects = ObjectAnimationWorldAdapter(game: host, stage: nil)
        let entry = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x10), isPersistent: false,
            record: .actor(placedActor())
        )
        let pieces = { (door: UInt32) in
            [NavigationObstaclePiece(
                reference: FormID(door), bounds: ModelBounds(min: .zero, max: .one),
                transform: matrix_identity_float4x4
            )]
        }
        host.fakeStreamer.navigationDoorPieces = [
            FormID(0x11): pieces(0x11), FormID(0x10): pieces(0x10)
        ]
        host.fakeStreamer.referenceEntryFormIDResult = entry
        var state = ReferenceState(baseline: entry)
        host.fakeWorldState.resolvedStateResult = state
        #expect(objects.openState(of: FormID(0x10)) == 3)
        objects.flagOpenDoors()
        #expect(host.fakeStreamer.navigationDoorObstacles.isEmpty)

        state.activation.isOpen = true
        host.fakeWorldState.resolvedStateResult = state
        #expect(objects.openState(of: FormID(0x10)) == 1)
        objects.flagOpenDoors()
        let open = host.fakeStreamer.navigationDoorObstacles
        #expect(open.map(\.door) == [FormID(0x10), FormID(0x11)])
        #expect(open.first?.pieces == pieces(0x10))
        #expect(open.first?.isMinimalUse == false)

        host.fakeSequenceDoors.openStateCodeResult = 3
        objects.flagOpenDoors()
        #expect(host.fakeStreamer.navigationDoorObstacles.isEmpty, "the animation decides")
    }
}
