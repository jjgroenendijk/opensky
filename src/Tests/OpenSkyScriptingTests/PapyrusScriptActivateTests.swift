// `Activate` from a script does what a use by the activator does. The rules are on
// docs/skyrim/scripting/papyrus-activation.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyInventoryInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusScriptActivateTests {
    private static let targetID: UInt32 = 0x20
    private static let childID: UInt32 = 0x30
    private static let actorID: UInt32 = 0x40
    private static let target = key(targetID)
    private static let child = key(childID)
    private static let actor = key(actorID)

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: PapyrusWorldFixture.pluginName, objectID: id)
    }

    /// A scripted target of one kind, its activate child, and an NPC.
    @MainActor
    private struct Harness {
        let session: PapyrusWorldFixture.Session
        let inventory = FakeScriptInventory()

        var bridge: PapyrusWorldStateBridge {
            session.bridge
        }

        init(
            _ kind: PapyrusActivationKind, child: PapyrusActivationKind = .other,
            childFields: Data = Data()
        ) throws {
            let body = PapyrusWorldFixture.probeBody(note: "onactivate")
            session = try PapyrusWorldFixture.session(
                objects: [PapyrusWorldFixture.eventScript("Gate", events: [("OnActivate", body)])],
                entries: [
                    PapyrusWorldFixture.referenceEntry(
                        objectID: targetID, scripts: [VMADFixture.Script("Gate", properties: [])]
                    ),
                    PapyrusWorldFixture.referenceEntry(
                        objectID: childID, scripts: [], activateParents: [targetID],
                        extraFields: childFields
                    ),
                    PapyrusWorldFixture.actorEntry(
                        objectID: actorID, base: 0x0EEE, scripts: [], linkedReferences: []
                    )
                ]
            )
            PapyrusWorldFixture.drain(session.world)
            session.bridge.ports.inventory = inventory
            session.bridge.gameNatives.activationKind = { key in
                key == PapyrusScriptActivateTests.target ? kind
                    : key == PapyrusScriptActivateTests.child ? child : nil
            }
        }

        func activate(
            _ key: ReferenceKey = target, by activator: ReferenceKey = actor,
            defaultOnly: Bool = false
        ) -> Bool {
            bridge.activations.scriptActivate(
                key, by: activator, defaultProcessingOnly: defaultOnly
            )
        }

        func activation(of key: ReferenceKey) -> ReferenceActivationState? {
            session.worldState.component(ReferenceActivationState.self, for: key)
        }

        func block() {
            bridge.updateScriptedState(of: target) {
                $0.setFlag(PapyrusWorldStateBridge.activationBlockedName, true)
            }
        }

        func notes() -> [String] {
            PapyrusWorldFixture.drain(session.world)
            return session.dispatch.notes
        }
    }

    @Test func anActorOpensAndClosesAnOrdinaryDoorAndItsChildDoor() throws {
        let harness = try Harness(.ordinaryDoor, child: .ordinaryDoor)
        #expect(harness.activate())
        #expect(harness.activation(of: Self.target)?.isOpen == true)
        #expect(harness.activation(of: Self.child)?.isOpen == true)
        #expect(harness.activate())
        #expect(harness.activation(of: Self.target)?.isOpen == false)
        #expect(harness.notes() == ["onactivate", "onactivate"])
    }

    @Test func defaultProcessingSkipsTheEventAndTheBlock() throws {
        let harness = try Harness(.ordinaryDoor)
        harness.block()
        #expect(!harness.activate())
        #expect(harness.activation(of: Self.target)?.isOpen == false)
        #expect(harness.activation(of: Self.child) == nil)
        #expect(harness.notes() == ["onactivate"])
        #expect(harness.activate(defaultOnly: true))
        #expect(harness.activation(of: Self.target)?.isOpen == true)
        #expect(harness.activation(of: Self.child)?.activationCount == 1)
        #expect(harness.notes() == ["onactivate"])
    }

    @Test func aBlockedUseKeyPressOnlySendsTheEvent() throws {
        let harness = try Harness(.ordinaryDoor)
        let press = PapyrusWorldActivationFixture.event(reference: Self.targetID).target
        #expect(!harness.bridge.activations.takesBlockedUse(of: press))
        harness.block()
        #expect(harness.bridge.activations.takesBlockedUse(of: press))
        #expect(harness.activation(of: Self.target)?.isOpen == false)
        #expect(harness.notes() == ["onactivate"])
    }

    @Test func aLockedDoorNeedsTheActorsKey() throws {
        let harness = try Harness(.loadDoor)
        harness.session.worldState.set(
            ReferenceLockState(isLocked: true, level: 25, key: FormID(0x55)), for: Self.target
        )
        #expect(!harness.activate())
        #expect(harness.notes().isEmpty)
        harness.inventory.held = 1
        #expect(harness.activate())
        #expect(harness.bridge.lockState(for: Self.target)?.isLocked == false)
    }

    @Test func anActorPicksAnItemUp() throws {
        let harness = try Harness(.item)
        #expect(harness.activate())
        #expect(harness.inventory.calls == [
            FakeScriptInventory.Call(
                source: .reference(Self.target), count: 1, holder: Self.actor, other: nil
            )
        ])
        harness.inventory.stacks = nil
        #expect(!harness.activate())
    }

    @Test(arguments: [PapyrusActivationKind.furniture, .fixed])
    func furnitureAndStaticsRefuseAnActor(kind: PapyrusActivationKind) throws {
        let harness = try Harness(kind)
        #expect(!harness.activate())
        #expect(harness.activation(of: Self.target) == nil)
        #expect(harness.notes().isEmpty)
    }

    @Test func onlyTheParentActivatesAParentOnlyChild() throws {
        let harness = try Harness(.other, childFields: ESMFixture.field("XAPD", Data([1])))
        #expect(!harness.activate(Self.child))
        #expect(harness.activate(Self.child, by: Self.target))
        #expect(harness.activation(of: Self.child)?.lastActivator == Self.target)
    }

    @Test func thePlayerGoesThroughTheUsePath() throws {
        let harness = try Harness(.item)
        var uses: [Bool] = []
        harness.bridge.gameNatives.playerActivate = { _, defaultOnly in
            uses.append(defaultOnly)
            return false
        }
        #expect(!harness.activate(by: .player, defaultOnly: true))
        #expect(uses == [true])
        #expect(harness.activation(of: Self.target) == nil)
    }

    /// The player sits down without setting off what the furniture is the parent of.
    @Test func thePlayersUseOfFurnitureSkipsTheChildren() throws {
        let harness = try Harness(.furniture)
        harness.bridge.activations.handleInteraction(
            PapyrusWorldActivationFixture.event(reference: Self.targetID, action: .use)
        )
        #expect(harness.activation(of: Self.target)?.activationCount == 1)
        #expect(harness.activation(of: Self.child) == nil)
    }

    @Test func aPilePassesItsActivatorToItsChildren() throws {
        let harness = try Harness(.other)
        harness.bridge.updateScriptedState(of: Self.target) {
            $0.setForm(PapyrusWorldStateBridge.ashPileOwnerName, .generated(9))
        }
        #expect(harness.activate())
        #expect(harness.activation(of: Self.child)?.lastActivator == Self.actor)
    }
}
