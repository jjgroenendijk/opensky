// Who stands in a trigger volume, and the one queued event each volume sends per frame.
// Synthetic keys only.

import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import Testing

struct TriggerOccupancyTests {
    private let box = ReferenceKey.plugin(name: "trigger.esm", objectID: 0x10)
    private let other = ReferenceKey.plugin(name: "trigger.esm", objectID: 0x11)
    private let horse = ReferenceKey.plugin(name: "trigger.esm", objectID: 0x20)
    private let rider = ReferenceKey.plugin(name: "trigger.esm", objectID: 0x21)

    @Test func anActorAlreadyStandingInsideEnters() {
        var occupancy = TriggerOccupancy()
        let sent = occupancy.update(checked: [box], inside: [box: [horse]])
        #expect(sent == [TriggerTransitionEvent(reference: box, phase: .enter, actor: horse)])
        #expect(occupancy.update(checked: [box], inside: [box: [horse]]).isEmpty)
        #expect(occupancy.volumes(holding: horse) == [box])
    }

    @Test func aVolumeSendsOneEventPerFrameInOrderAndCancelsNothing() {
        var occupancy = TriggerOccupancy()
        let first = occupancy.update(
            checked: [box, other],
            inside: [box: [horse, rider], other: [horse]]
        )
        #expect(first == [
            TriggerTransitionEvent(reference: box, phase: .enter, actor: horse),
            TriggerTransitionEvent(reference: other, phase: .enter, actor: horse)
        ])
        // The rider leaves before its enter was sent: both still go, enter first.
        let second = occupancy.update(checked: [box, other], inside: [box: [horse], other: [horse]])
        #expect(second == [TriggerTransitionEvent(reference: box, phase: .enter, actor: rider)])
        let third = occupancy.update(checked: [box, other], inside: [box: [horse], other: [horse]])
        #expect(third == [TriggerTransitionEvent(reference: box, phase: .leave, actor: rider)])
        #expect(occupancy.update(checked: [box, other], inside: [box: [horse], other: [horse]])
            .isEmpty)
    }

    @Test func anActorThatCrossesInOneFrameEntersAndLeaves() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box], inside: [:], crossed: [box: [.player]])
        let leave = occupancy.update(checked: [box], inside: [:])
        #expect(leave == [TriggerTransitionEvent(reference: box, phase: .leave)])
        #expect(occupancy.volumes(holding: .player).isEmpty)
    }

    @Test func theMountAndItsRiderEachEnterByThemselves() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box], inside: [box: [horse, rider]])
        let next = occupancy.update(checked: [box], inside: [box: [horse, rider]])
        #expect(next == [TriggerTransitionEvent(reference: box, phase: .enter, actor: rider)])
    }

    @Test func aDisabledVolumeSendsNoLeaveAndGreetsItsActorsAgainWhenItReturns() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box], inside: [box: [horse]])
        // Disabled: no longer loaded, so it is not checked and forgets its list.
        occupancy.forget(keeping: [])
        #expect(occupancy.update(checked: [], inside: [:]).isEmpty)
        #expect(occupancy.volumes(holding: horse).isEmpty)
        let back = occupancy.update(checked: [box], inside: [box: [horse]])
        #expect(back == [TriggerTransitionEvent(reference: box, phase: .enter, actor: horse)])
    }

    @Test func aVolumeThatIsNotCheckedKeepsItsList() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box], inside: [box: [horse]])
        #expect(occupancy.update(checked: [], inside: [:]).isEmpty)
        #expect(occupancy.volumes(holding: horse) == [box])
    }

    @Test func aCellUnloadSendsEveryQueuedEventAndALeaveForEachOccupant() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box], inside: [box: [horse, rider]])
        let released = occupancy.release([box])
        #expect(released == [
            TriggerTransitionEvent(reference: box, phase: .enter, actor: rider),
            TriggerTransitionEvent(reference: box, phase: .leave, actor: horse),
            TriggerTransitionEvent(reference: box, phase: .leave, actor: rider)
        ])
        #expect(occupancy.volumes(holding: horse).isEmpty)
    }

    @Test func aFrameSendsEveryVolumesEnterBeforeAnyLeave() {
        var occupancy = TriggerOccupancy()
        _ = occupancy.update(checked: [box, other], inside: [box: [horse]])
        let swap = occupancy.update(checked: [box, other], inside: [other: [horse]])
        #expect(swap == [
            TriggerTransitionEvent(reference: other, phase: .enter, actor: horse),
            TriggerTransitionEvent(reference: box, phase: .leave, actor: horse)
        ])
    }
}
