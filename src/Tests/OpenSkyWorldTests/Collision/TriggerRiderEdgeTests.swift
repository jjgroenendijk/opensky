// A rider gets each trigger edge of its mount, after the mount's own edge.

import OpenSkyFormatsESM
import OpenSkyPhysics
import Testing

struct TriggerRiderEdgeTests {
    private let box = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0008_4058)
    private let horse = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x000A_9DE7)
    private let rider = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x000A_9DE8)

    @Test
    func aRiderEntersAfterItsMount() {
        let edge = TriggerTransitionEvent(reference: box, phase: .enter, actor: horse)
        #expect(edge.withRiders([rider]) == [
            edge,
            TriggerTransitionEvent(reference: box, phase: .enter, actor: rider)
        ])
    }

    @Test
    func aPlayerEdgeHasNoRiders() {
        let edge = TriggerTransitionEvent(reference: box, phase: .leave)
        #expect(edge.withRiders([rider]) == [edge])
    }
}
