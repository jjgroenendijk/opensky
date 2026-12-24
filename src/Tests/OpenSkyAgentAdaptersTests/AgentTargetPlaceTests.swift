// `state target` names the place the target is in.

import Foundation
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AgentTargetPlaceTests {
    @Test func theTargetNamesItsPlace() throws {
        let host = AgentHost()
        let world = AgentWorldAdapter(
            game: host, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let key = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        let record = try CellSceneFixture().refrRecord(formID: 0x20, base: 0x30)
        host.fakeStreamer.referenceEntryFormIDResult = try RuntimeReferenceEntry(
            key: key, formID: FormID(0x20), isPersistent: true,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
        )
        let door = PlacedInteraction(
            reference: FormID(0x20), base: FormID(0x30), position: .zero, name: "Door",
            action: .open, actionLabel: "Open", sounds: nil
        )
        host.fakeInventory.craftingBench.labelledResult = door
        host.fakeStreamer.interactionTarget = InteractionTarget(
            interaction: door, hitPosition: .zero, distance: 50
        )
        host.fakeMapWorld.placeNameResult = "Whiterun"
        guard case let .object(fields) = world.actorReadout.targetState() else {
            Issue.record("no target")
            return
        }
        #expect(fields["place"] == .string("Whiterun"))
        #expect(host.fakeMapWorld.placeNameCalls == [key])
    }
}
