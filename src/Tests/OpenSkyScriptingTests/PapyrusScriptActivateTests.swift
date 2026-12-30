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
private final class OccupiedFurniture: PapyrusFurnitureBridge {
    let used: ReferenceKey

    init(used: ReferenceKey) {
        self.used = used
    }

    func isFurnitureInUse(_: ReferenceKey, marker _: Int?, ignoringReserved _: Bool) -> Bool {
        true
    }

    func isPlayerUsing(_ furniture: ReferenceKey) -> Bool {
        furniture == used
    }

    func setSittingRotation(degrees _: Float) {}
}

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
            childFields: Data = Data(), targetFields: Data = Data()
        ) throws {
            let body = PapyrusWorldFixture.probeBody(note: "onactivate")
            session = try PapyrusWorldFixture.session(
                objects: [PapyrusWorldFixture.eventScript("Gate", events: [("OnActivate", body)])],
                entries: [
                    PapyrusWorldFixture.referenceEntry(
                        objectID: targetID, scripts: [VMADFixture.Script("Gate", properties: [])],
                        extraFields: targetFields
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

        func lock() {
            session.worldState.set(
                ReferenceLockState(isLocked: true, level: 25, key: FormID(0x55)), for: target
            )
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

    /// The debug command uses the bridge as a script call without the default processing flag.
    @Test func theBridgeUsesAReferenceAsAScriptDoes() throws {
        let harness = try Harness(.ordinaryDoor)
        #expect(harness.bridge.scriptActivate(Self.target, by: Self.actor))
        #expect(harness.activation(of: Self.target)?.isOpen == true)
        #expect(harness.notes() == ["onactivate"])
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
        let activations = harness.bridge.activations
        #expect(activations.refusal(of: press, defaultProcessingOnly: false) == nil)
        harness.block()
        #expect(activations.refusal(of: press, defaultProcessingOnly: true) == nil)
        let refusal = try #require(activations.refusal(of: press, defaultProcessingOnly: false))
        #expect(refusal == .blocked)
        activations.handleRefusal(ActivationRefusalEvent(target: press, refusal: refusal))
        #expect(harness.activation(of: Self.target)?.isOpen == false)
        #expect(harness.notes() == ["onactivate"])
    }

    /// A lock or the target's own use refuses after the event and the children. The flag skips
    /// the event only.
    @Test func aScriptsRefusedPressSkipsTheEventAndReachesTheChildren() throws {
        let harness = try Harness(.ordinaryDoor)
        var revealed = 0
        harness.bridge.natives.magic.breakConcealment = { _ in revealed += 1 }
        let press = PapyrusWorldActivationFixture.event(reference: Self.targetID).target
        harness.bridge.activations.handleRefusal(ActivationRefusalEvent(
            target: press, refusal: .locked(level: 25, key: nil), defaultProcessingOnly: true
        ))
        #expect(harness.notes().isEmpty)
        #expect(harness.activation(of: Self.child)?.activationCount == 1)
        #expect(revealed == 0)
    }

    @Test func aPressOnAParentOnlyOrNamelessTargetIsInert() throws {
        let harness = try Harness(.other, childFields: ESMFixture.field("XAPD", Data([1])))
        let activations = harness.bridge.activations
        let child = PapyrusWorldActivationFixture.event(reference: Self.childID).target
        #expect(activations.refusal(of: child, defaultProcessingOnly: true) == .inert)
        harness.bridge.gameNatives.isNameless = { _ in true }
        let press = PapyrusWorldActivationFixture.event(reference: Self.targetID).target
        #expect(activations.refusal(of: press, defaultProcessingOnly: true) == .inert)
    }

    /// The lock comes after the event and the children. A key starts a new, normal
    /// activation, so the flag is lost and the event is sent.
    @Test(arguments: [PapyrusActivationKind.ordinaryDoor, .container])
    func aLockNeedsTheActorsKeyAndStartsTheUseAgain(kind: PapyrusActivationKind) throws {
        let harness = try Harness(kind)
        harness.lock()
        #expect(!harness.activate())
        #expect(harness.notes() == ["onactivate"])
        #expect(harness.activation(of: Self.child)?.activationCount == 1)
        harness.inventory.held = 1
        #expect(harness.activate(defaultOnly: true))
        #expect(harness.notes() == ["onactivate", "onactivate"])
        #expect(harness.bridge.lockState(for: Self.target)?.isLocked == false)
        #expect(harness.activation(of: Self.target)?.isOpen == (kind == .ordinaryDoor))
    }

    @Test func aBlockCountsAgainAfterTheKey() throws {
        let harness = try Harness(.ordinaryDoor)
        harness.lock()
        harness.block()
        harness.inventory.held = 1
        #expect(!harness.activate(defaultOnly: true))
        #expect(harness.activation(of: Self.target)?.isOpen == false)
        #expect(harness.notes() == ["onactivate"])
    }

    /// Only an actor is asked for the lock.
    @Test func aLeverOpensALockedDoorAndTheLockStays() throws {
        let harness = try Harness(.ordinaryDoor)
        harness.lock()
        #expect(harness.activate(by: Self.child))
        #expect(harness.activation(of: Self.target)?.isOpen == true)
        #expect(harness.bridge.lockState(for: Self.target)?.isLocked == true)
    }

    @Test func aDestroyedOrNamelessObjectSendsNothing() throws {
        let harness = try Harness(.ordinaryDoor)
        harness.bridge.gameNatives.isNameless = { $0 == Self.target }
        #expect(!harness.activate())
        harness.bridge.gameNatives.isNameless = nil
        harness.bridge.updateScriptedState(of: Self.target) {
            $0.setFlag(ScriptedStateName.destroyed, true)
        }
        #expect(!harness.activate(defaultOnly: true))
        #expect(harness.notes().isEmpty)
        #expect(harness.activation(of: Self.target) == nil)
    }

    /// A nameless activator refuses the player only.
    @Test func anActorUsesANamelessActivator() throws {
        let harness = try Harness(.other)
        harness.bridge.gameNatives.isNameless = { _ in true }
        #expect(harness.activate())
        #expect(!harness.activate(by: .player))
    }

    /// A loaded actor goes through, and the call still answers false.
    @Test func anActorGoesThroughALoadDoor() throws {
        var marker = Data()
        marker.appendUInt32(Self.childID)
        for value: Float in [10, 20, 30, 1, 2, 3] {
            marker.appendUInt32(value.bitPattern)
        }
        marker.appendUInt32(0)
        let harness = try Harness(
            .loadDoor, targetFields: ESMFixture.field("XTEL", marker)
        )
        #expect(!harness.activate())
        let moved = harness.session.worldState
            .component(ReferenceTransformOverride.self, for: Self.actor)
        #expect(moved?.position == SIMD3(10, 20, 30))
        #expect(moved?.rotation == SIMD3(0, 0, 3))
    }
}

extension PapyrusScriptActivateTests {
    /// A use closes a load door that stands open and never stores it as open.
    @Test func theUseOfALoadDoorOnlyClosesIt() throws {
        let harness = try Harness(.loadDoor)
        for isOpen in [true, false] {
            harness.session.worldState.set(
                ReferenceActivationState(isOpen: isOpen), for: Self.target
            )
            harness.bridge.activate(Self.target, by: .player, togglesOpen: true)
            #expect(harness.activation(of: Self.target)?.isOpen == false)
            #expect(harness.activation(of: Self.target)?.activationCount == 1)
        }
    }

    @Test func onlySuccessEndsTheActorsConcealment() throws {
        let harness = try Harness(.ordinaryDoor)
        var revealed: [ReferenceKey] = []
        harness.bridge.natives.magic.breakConcealment = { revealed.append($0) }
        harness.lock()
        #expect(!harness.activate())
        #expect(revealed.isEmpty)
        harness.inventory.held = 1
        #expect(harness.activate())
        #expect(revealed == [Self.actor])
    }

    /// The player can always leave the furniture in use.
    @Test func theBlockDoesNotHoldThePlayerInFurniture() throws {
        let harness = try Harness(.furniture)
        harness.block()
        #expect(!harness.activate(by: .player))
        let seats = OccupiedFurniture(used: Self.target)
        harness.bridge.ports.furniture = seats
        #expect(harness.activate(by: .player))
        #expect(harness.activation(of: Self.child) == nil)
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

    /// The refusal comes after the event; a static does not reach its children.
    @Test(arguments: [PapyrusActivationKind.furniture, .fixed, .fixedLight])
    func furnitureStaticsAndFixedLightsRefuseAnActor(kind: PapyrusActivationKind) throws {
        let harness = try Harness(kind)
        #expect(!harness.activate())
        #expect(harness.notes() == ["onactivate"])
        #expect((harness.activation(of: Self.child) == nil) == (kind == .fixed))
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

    /// The dead actor takes the call; the pile itself sends nothing.
    @Test func aPilePassesItsActivatorOn() throws {
        let harness = try Harness(.other)
        harness.bridge.updateScriptedState(of: Self.target) {
            $0.setForm(PapyrusWorldStateBridge.ashPileOwnerName, .generated(9))
        }
        #expect(harness.activate())
        #expect(harness.notes().isEmpty)
        #expect(harness.activation(of: Self.target) == nil)
        #expect(harness.activation(of: .generated(9))?.lastActivator == Self.actor)
        #expect(harness.activation(of: Self.child)?.lastActivator == Self.actor)
    }
}
