// `XAPR` activate parents: activating a reference also activates the references
// that name it, each with its parent as the activator.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
private final class ActivatorLog {
    var keys: [ReferenceKey] = []
}

@MainActor
struct PapyrusActivateParentTests {
    private static let plateID: UInt32 = 0x0010
    private static let trapID: UInt32 = 0x0020
    private static let hitID: UInt32 = 0x0030

    @Test func activationReachesEveryActivateChildOnce() throws {
        let note = PapyrusWorldFixture.probeBody(note: "trap.onactivate")
        let trapScript = PapyrusWorldFixture.eventScript("Trap", events: [("OnActivate", note)])
        let entries = try [
            PapyrusWorldFixture.referenceEntry(objectID: Self.plateID, scripts: []),
            PapyrusWorldFixture.referenceEntry(
                objectID: Self.trapID,
                scripts: [VMADFixture.Script("Trap", properties: [])],
                activateParents: [Self.plateID, Self.hitID]
            ),
            // A cycle back to the trap must not activate it a second time.
            PapyrusWorldFixture.referenceEntry(
                objectID: Self.hitID, scripts: [], activateParents: [Self.trapID]
            )
        ]
        let session = PapyrusWorldFixture.session(objects: [trapScript], entries: entries)
        PapyrusWorldFixture.drain(session.world)
        let revealed = ActivatorLog()
        session.bridge.natives.magic.breakConcealment = { revealed.keys.append($0) }

        let outcome = session.bridge.activate(key(Self.plateID), by: .player, togglesOpen: false)
        #expect(outcome.queuedEvents == 1)
        // Only the one who activated loses its invisibility, not the chained parents.
        #expect(revealed.keys == [.player])
        let trap = session.worldState.component(
            ReferenceActivationState.self,
            for: key(Self.trapID)
        )
        #expect(trap?.activationCount == 1)
        #expect(trap?.lastActivator == key(Self.plateID))
        let hit = session.worldState.component(ReferenceActivationState.self, for: key(Self.hitID))
        #expect(hit?.lastActivator == key(Self.trapID))
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["trap.onactivate"])
    }

    @Test func aDelayedChildActivatesOnlyAfterItsDelay() throws {
        let note = PapyrusWorldFixture.probeBody(note: "trap.onactivate")
        let trapScript = PapyrusWorldFixture.eventScript("Trap", events: [("OnActivate", note)])
        let entries = try [
            PapyrusWorldFixture.referenceEntry(objectID: Self.plateID, scripts: []),
            PapyrusWorldFixture.referenceEntry(
                objectID: Self.trapID,
                scripts: [VMADFixture.Script("Trap", properties: [])],
                delayedActivateParents: [(Self.plateID, 1.5)]
            )
        ]
        let session = PapyrusWorldFixture.session(objects: [trapScript], entries: entries)
        PapyrusWorldFixture.drain(session.world)

        let outcome = session.bridge.activate(key(Self.plateID), by: .player, togglesOpen: false)
        #expect(outcome.queuedEvents == 0)
        #expect(session.bridge.activationDelays.advanceDelayedActivations(by: 1) == 0)
        #expect(trapActivations(session) == nil)
        #expect(session.bridge.activationDelays.advanceDelayedActivations(by: 0.5) == 1)
        #expect(trapActivations(session) == 1)
        #expect(session.bridge.runState.delayedActivations.isEmpty)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["trap.onactivate"])
    }

    /// The lock and the object's own use come after `OnActivate`; "Parent Activate Only"
    /// comes before it.
    @Test func aRefusedPressStillSendsOnActivate() throws {
        let note = PapyrusWorldFixture.probeBody(note: "trap.onactivate")
        let trapScript = PapyrusWorldFixture.eventScript("Trap", events: [("OnActivate", note)])
        let trap = try PapyrusWorldFixture.referenceEntry(
            objectID: Self.trapID, scripts: [VMADFixture.Script("Trap", properties: [])]
        )
        let session = PapyrusWorldFixture.session(objects: [trapScript], entries: [trap])
        PapyrusWorldFixture.drain(session.world)
        let target = InteractionTarget(
            interaction: PlacedInteraction(
                reference: trap.formID, base: FormID(0x99), position: .zero, name: "Trap",
                action: .open, actionLabel: "Open", sounds: nil, lock: nil
            ),
            hitPosition: .zero, distance: 0
        )
        func refuse(_ refusal: ActivationRefusal) -> PapyrusActivationOutcome {
            session.bridge.activations.handleRefusal(
                ActivationRefusalEvent(target: target, refusal: refusal)
            )
        }
        #expect(refuse(.inert).queuedEvents == 0)
        #expect(refuse(.locked(level: 25, key: nil)).queuedEvents == 1)
        #expect(refuse(.blocked).queuedEvents == 1)
        let state = session.worldState.component(
            ReferenceActivationState.self, for: key(Self.trapID)
        )
        #expect(state?.activationCount == 2)
        #expect(state?.isOpen == false)
    }

    /// The children come after the block and before the object's own use. The player's use of
    /// furniture skips them.
    @Test func aRefusedPressReachesTheChildrenUnlessBlockedOrFurniture() throws {
        let plate = try PapyrusWorldFixture.referenceEntry(objectID: Self.plateID, scripts: [])
        let trap = try PapyrusWorldFixture.referenceEntry(
            objectID: Self.trapID, scripts: [], activateParents: [Self.plateID]
        )
        let session = PapyrusWorldFixture.session(objects: [], entries: [plate, trap])
        func refuse(_ refusal: ActivationRefusal, _ action: InteractionAction) {
            session.bridge.activations.handleRefusal(ActivationRefusalEvent(
                target: InteractionTarget(
                    interaction: PlacedInteraction(
                        reference: plate.formID, base: FormID(0x99), position: .zero,
                        name: "Plate", action: action, actionLabel: "", sounds: nil, lock: nil
                    ),
                    hitPosition: .zero, distance: 0
                ),
                refusal: refusal
            ))
        }
        refuse(.blocked, .open)
        refuse(.notice("In use"), .use)
        #expect(trapActivations(session) == nil)
        refuse(.locked(level: 25, key: nil), .open)
        #expect(trapActivations(session) == 1)
    }

    private func trapActivations(_ session: PapyrusWorldFixture.Session) -> UInt32? {
        session.worldState.component(ReferenceActivationState.self, for: key(Self.trapID))?
            .activationCount
    }

    private func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: objectID)
    }
}
