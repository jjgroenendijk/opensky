// The furniture lines of the response files change an actor's sit state, and a sit
// state change turns the seated collision on and off.

@testable import OpenSkyActorPresentation
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import Testing

@MainActor
struct FurnitureResponseTests {
    private static let npc = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
    private static let chair = ReferenceKey.plugin(name: "skyrim.esm", objectID: 9)

    private static let responses = ActorResponses(
        actor: ActorResponseTable(actions: [
            "idlechairsitting": "ChairEnterHandler",
            "idlechairgetup": "ChairFurnitureExitHandler",
            "idlebedgetup": "BedFurnitureExitHandler"
        ]),
        player: ActorResponseTable(
            actions: ["idlechairgetup": "PlayerFurnitureExitHandler"], backup: "ActorResponse"
        )
    )

    @Test func withoutIdleRecordsAnActionPicksNoClip() {
        let idles = IdleCoordinator(world: nil, data: nil)
        #expect(idles.loadedActionClips("ActionFlyStop", for: .player, motion: nil)?
            .isEmpty == true)
        #expect(idles.actionClips("ActionFlyStop", for: .player, target: nil, variables: [:])
            .isEmpty)
        #expect(idles.actionEvent("ActionForceEquip", for: .player) == nil)
    }

    private static func idles(_ actor: ReferenceKey, _ state: FurnitureUse.SitState?)
        -> IdleCoordinator
    {
        let idles = IdleCoordinator(world: nil, data: nil)
        idles.responses = responses
        if let state {
            idles.furnitureUses[actor] = FurnitureUse(
                sitState: state, animationType: 1, entry: 0x10000, furniture: chair
            )
        }
        return idles
    }

    @Test func anActionNameMapsWithoutCase() {
        #expect(FurnitureResponse(action: "chairFURNITUREexitHandler") == .exitChair)
        #expect(FurnitureResponse(action: "PlayerBedEnterHandler") == .enterBed)
        #expect(FurnitureResponse(action: "AttackStopHandler") == nil)
        #expect(FurnitureResponse.exitPlayer.isExit)
        #expect(!FurnitureResponse.enterChair.isExit)
    }

    @Test func anNPCExitActsOnlyWhileItUsesFurniture() {
        #expect(FurnitureResponse.exitChair.sitState(after: .notSitting) == nil)
        #expect(FurnitureResponse.exitBed.sitState(after: .sitting) == .notSitting)
        #expect(FurnitureResponse.exitChair.sitState(after: .readyToStand) == .notSitting)
        #expect(FurnitureResponse.exitPlayer.sitState(after: .notSitting) == .notSitting)
    }

    @Test func anEnterSeatsAnActorOnItsWayIn() {
        #expect(FurnitureResponse.enterChair.sitState(after: .readyToSit) == .sitting)
        #expect(FurnitureResponse.enterBed.sitState(after: .loading) == .sitting)
        #expect(FurnitureResponse.enterChair.sitState(after: .sitting) == nil)
        #expect(FurnitureResponse.enterChair.sitState(after: .notSitting) == nil)
    }

    @Test func theSitEventSeatsTheActor() {
        let idles = Self.idles(Self.npc, .readyToSit)
        #expect(idles.respondToFurnitureEvent("IdleChairSitting", from: Self.npc) == .enterChair)
        #expect(idles.furnitureUses[Self.npc]?.sitState == .sitting)
    }

    @Test func theGetUpEventFreesTheActorAtOnce() {
        let idles = Self.idles(Self.npc, .sitting)
        #expect(idles.respondToFurnitureEvent("IdleChairGetUp", from: Self.npc) == .exitChair)
        #expect(idles.furnitureUses[Self.npc] == nil)
        #expect(idles.respondToFurnitureEvent("IdleChairGetUp", from: Self.npc) == nil)
    }

    @Test func thePlayerUsesItsOwnFileThenTheActors() {
        let idles = Self.idles(.player, .readyToSit)
        #expect(idles.respondToFurnitureEvent("idleChairSitting", from: .player) == .enterChair)
        #expect(idles.respondToFurnitureEvent("idleChairGetUp", from: .player) == .exitPlayer)
        #expect(idles.furnitureUses[.player] == nil)
    }

    @Test func theFilesChangesAreKeptPerPlayerAndActor() {
        let idles = Self.idles(Self.npc, nil)
        #expect(idles.eventChanges(for: Self.npc).engineEvent("IdleChairGetUp") != nil)
        #expect(idles.eventChanges(for: Self.npc).engineEvent("weaponSwing") == nil)
        #expect(idles.eventChanges(for: .player).engineEvent("PairedStop") == nil)
        idles.responses = .empty
        #expect(idles.eventChanges(for: Self.npc).isEmpty)
        #expect(idles.eventChanges(for: .player).isEmpty)
    }

    @Test func anEventWithNoFurnitureLineDoesNothing() {
        let idles = Self.idles(Self.npc, .sitting)
        #expect(idles.respondToFurnitureEvent("weaponSwing", from: Self.npc) == nil)
        #expect(idles.furnitureUses[Self.npc]?.sitState == .sitting)
    }

    @Test func anEntryWithNoSitEventIsSeatedWhenItsClipIsOver() {
        let idles = Self.idles(Self.npc, .readyToSit)
        idles.sittingBy[Self.npc] = 2
        idles.advanceSitStates(now: 1)
        #expect(idles.furnitureUses[Self.npc]?.sitState == .readyToSit)
        idles.advanceSitStates(now: 2)
        #expect(idles.furnitureUses[Self.npc]?.sitState == .sitting)
    }

    @Test func sittingTurnsTheSeatedCollisionOnAndGettingUpUndoesIt() {
        let idles = Self.idles(Self.npc, .readyToSit)
        let seated = idles.seatedCollision.state(of: Self.npc)
        #expect(seated == .seated(in: Self.chair))
        #expect(seated.bodyLayer == 33)
        #expect(seated.isKeyframed)
        #expect(!seated.controllerCollides)
        idles.furnitureUses[Self.npc]?.sitState = .readyToStand
        #expect(idles.seatedCollision.state(of: Self.npc) == seated)
        idles.furnitureUses[Self.npc] = nil
        let standing = idles.seatedCollision.state(of: Self.npc)
        #expect(standing.bodyLayer == 8)
        #expect(standing.controllerCollides)
        #expect(standing.group == nil)
    }

    @Test func aRiderCollidesAsSeatedInItsVehicle() {
        let ledger = SeatedCollisionLedger()
        let cart = Self.chair
        #expect(ledger.state(of: Self.npc, vehicle: cart) == .seated(in: cart))
        #expect(ledger.state(of: Self.npc, usesNoControllerLayer: true).bodyLayer == 33)
        #expect(ledger.state(of: Self.npc, usesNoControllerLayer: true).controllerCollides)
    }

    @Test func theSitDownRuleCountsEveryChangeAwayFromStanding() {
        #expect(SeatedCollisionRule.sitsDown(from: .notSitting, to: .sitting))
        #expect(SeatedCollisionRule.sitsDown(from: .notSitting, to: .loading))
        #expect(!SeatedCollisionRule.sitsDown(from: .readyToSit, to: .sitting))
        #expect(SeatedCollisionRule.getsUp(from: .readyToStand, to: .notSitting))
        #expect(!SeatedCollisionRule.getsUp(from: .notSitting, to: .notSitting))
    }
}
