// The NPC movement hooks the AI adapter hangs on the cell streamer.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AINPCMovementStepsTests {
    final class Hooks: NPCMovementHooks, NPCCellRebuilds {
        var onNPCMovementPersist: ((NPCMovementPersistence) -> Void)?
        var onNPCCellHandoff: ((NPCMovementPersistence) -> Void)?
        var onNPCDoorCrossing: ((ReferenceKey, FormID) -> Void)?
        var onNPCLocomotionDrive: ((NPCLocomotionDriveUpdate) -> Void)?
        var onNPCLanding: ((ReferenceKey, WalkLanding) -> Void)?
        var npcStandingActors: (() -> [NPCNeighbour])?
        var npcMovementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)?
        var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)?
        var npcHeightScale: ((ReferenceKey) -> Float)?
        var npcBodySizing: ((ReferenceKey) -> ActorBodySizing)?
        var npcIsImmobile: ((ReferenceKey) -> Bool)?
        var npcNeverOpensDoors: ((ReferenceKey) -> Bool)?
        var npcAvoidsRoads: ((ReferenceKey) -> Bool)?
        var npcWater: ((ReferenceKey) -> NavigationWaterAccess)?
        var npcDoorRules: ((ReferenceKey, [FormID], Bool) -> NavigationDoorRules)?
        var npcUseDoor: ((ReferenceKey, FormID) -> Void)?
        var npcAngularTolerance: ((ReferenceKey) -> Float?)?
        var npcDoorTrips: NPCDoorTripHooks?
        var rebuilt: [CellSceneLocation] = []
        var cellStreamer: Hooks {
            self
        }

        func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
            nil
        }

        func requestRebuild(of location: CellSceneLocation) {
            rebuilt.append(location)
        }
    }

    private let host = AIHost()
    private let hooks = Hooks()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        host.fakeStreamer.events.onCellAttachedValue = FrameSchedule()
        AINPCMovementSteps(hosts: host).register(on: hooks)
    }

    @Test func withoutScriptFilesNoBodyShapeIsRead() {
        #expect(hooks.npcBodyHalfExtents == nil)
        #expect(hooks.cellLocation(of: Self.actor) == nil)
    }

    @Test func withoutMovementRecordsAnActorHasNoSpeeds() {
        #expect(hooks.npcMovementSpeeds != nil)
        #expect(hooks.npcMovementSpeeds?(Self.actor) == ActorMovementSpeeds())
    }

    /// A locked door is refused when the actor has no key; an unlocked one passes.
    @Test func aLockedDoorWithoutItsKeyIsRefused() throws {
        let door = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x30), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeStreamer.referenceEntryFormIDResult = door
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: door)
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        let locked: ReferenceLockState? = ReferenceLockState(
            isLocked: true, level: 255, key: FormID(0x77)
        )
        host.fakeWorldState.componentResult = locked
        #expect(hooks.npcDoorRules?(Self.actor, [FormID(0x30)], false).refused == [FormID(0x30)])
        let open: ReferenceLockState? = ReferenceLockState(isLocked: false, level: 0, key: nil)
        host.fakeWorldState.componentResult = open
        #expect(hooks.npcDoorRules?(Self.actor, [FormID(0x30)], false).refused.isEmpty == true)
    }

    /// A walker uses the door in its way without the activate action.
    @Test func aWalkerUsesTheDoorInItsWay() throws {
        let entry = try RuntimeReferenceEntry(
            key: .plugin(name: "test.esm", objectID: 0x30), formID: FormID(0x30),
            isPersistent: false, record: .actor(placedActor())
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.activateResult = PapyrusActivationOutcome.none
        host.fakeScripts.bridge = bridge
        hooks.npcUseDoor?(Self.actor, FormID(0x30))
        #expect(bridge.activateCalls.isEmpty, "a door that is not loaded")
        host.fakeStreamer.referenceEntryFormIDResult = entry
        hooks.npcUseDoor?(Self.actor, FormID(0x30))
        #expect(bridge.activateCalls.map(\.target) == [entry.key])
        #expect(bridge.activateCalls.map(\.activator) == [Self.actor])
        #expect(bridge.activateCalls.map(\.togglesOpen) == [true])
    }

    /// A follower of the player is checked with the player's keys, but not in a fight.
    @Test func aFollowerIsCheckedAsThePlayer() {
        host.fakePackages.followsPlayerResult = true
        #expect(hooks.npcDoorRules?(Self.actor, [], false).ignoresMinimalUse == true)
        #expect(hooks.npcDoorRules?(Self.actor, [], true).ignoresMinimalUse == false)
        host.fakePackages.followsPlayerResult = false
        #expect(hooks.npcDoorRules?(Self.actor, [], false).ignoresMinimalUse == false)
    }

    /// A race with `DATA` ramps its speed and turn, and a sloped race tilts.
    @Test func aRaceWithDataRampsAndTilts() throws {
        var data = Data(count: 0x20)
        data.appendUInt32(0x0000_0008)
        data.append(Data(count: 128 - data.count))
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x13746, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
        let speeds = try #require(hooks.npcMovementSpeeds?(Self.actor))
        #expect(speeds.ramp != nil)
        #expect(speeds.tiltsFrontBack)
        #expect(hooks.npcWater?(Self.actor) == .waterOnly)
    }

    /// Combat pathing divides each ramp time by its setting, and braking by the larger one.
    @Test func aFighterRampsFasterAndBrakesFaster() throws {
        var data = Data(count: 56)
        data.appendUInt32(Float(2).bitPattern)
        data.appendUInt32(Float(4).bitPattern)
        data.append(Data(count: 116 - data.count))
        data.appendUInt32(Float(8).bitPattern)
        data.append(Data(count: 128 - data.count))
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x13746, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
        let loop = FakeCombatLoopRuntimePort()
        loop.activityResult = .fighting
        host.fakeCombat.loop = loop
        let speeds = try #require(hooks.npcMovementSpeeds?(Self.actor))
        #expect(speeds.ramp == MovementRamp(
            accelerationTime: 1, decelerationTime: 2, angularAccelerationTime: 4
        ))
        #expect(speeds.brakingRamp?.decelerationTime == 0.4)
        loop.isDodgingResult = true
        #expect(hooks.npcMovementSpeeds?(Self.actor).ramp == MovementRamp(
            accelerationTime: 0.2, decelerationTime: 0.4, angularAccelerationTime: 4
        ))
    }

    /// The keyword `ActorTypeNPC` marks a person; without it every size grows.
    @Test func theKeywordPicksHowABodyGrows() throws {
        #expect(hooks.npcBodySizing?(Self.actor) == .creature, "an actor that is not loaded")
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.actor, subject: .actor(base: FormID(0x20)), cell: nil
        )
        #expect(hooks.npcBodySizing?(Self.actor) == .creature)
        host.fakeMagicWorld.actorHasKeywordResult = true
        #expect(hooks.npcBodySizing?(Self.actor) == .person)
        #expect(host.fakeMagicWorld.actorHasKeywordCalls.last?.editorID == "ActorTypeNPC")
        var data = Data(count: 0x20)
        data.appendUInt32(0x0000_0004)
        data.append(Data(count: 128 - data.count))
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x13746, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
        #expect(hooks.npcBodySizing?(Self.actor) == .child)
    }

    @Test func everyMovementHookIsHung() {
        #expect(hooks.onNPCMovementPersist != nil)
        #expect(hooks.onNPCCellHandoff != nil)
        #expect(hooks.onNPCDoorCrossing != nil)
        #expect(hooks.onNPCLocomotionDrive != nil)
        #expect(host.fakeStreamer.events.onCellAttached.registeredPhases == [.lockList])
        #expect(hooks.onNPCLanding != nil)
        #expect(hooks.npcStandingActors != nil)
        #expect(hooks.npcDoorTrips != nil)
        #expect(hooks.npcIsImmobile?(Self.actor) == false)
        #expect(hooks.npcNeverOpensDoors?(Self.actor) == false)
        #expect(hooks.npcAvoidsRoads?(Self.actor) == false)
        #expect(hooks.npcWater?(Self.actor) == .walksAndSwims)
        #expect(hooks.npcDoorRules?(Self.actor, [FormID(0x30)], false).refused == [FormID(0x30)])
        #expect(hooks.rebuilt.isEmpty)
    }

    /// A walker through a door whose far cell is loaded stays in the loaded world. With
    /// the far cell unloaded it would leave, but without a script bridge nothing moves it.
    @Test func aDoorIntoALoadedCellKeepsTheWalker() throws {
        let fixtures = try CellSceneFixture()
        let door = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: SIMD3(1, 2, 3), rotation: .zero)
        )
        let refs = door + fixtures.refrRecord(formID: 0x211, base: 0x100)
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "CELL", contents: fixtures.interiorCellGroup(formID: 0x1234, refs: refs)
                )
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
        let entry = try RuntimeReferenceEntry(
            key: .plugin(name: "test.esm", objectID: 0x210), formID: FormID(0x210),
            isPersistent: false,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(door)))
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        hooks.onNPCDoorCrossing?(Self.actor, FormID(0x210))
        host.fakeStreamer.residentCellLocations = [.interior(FormID(0x1234))]
        hooks.onNPCDoorCrossing?(Self.actor, FormID(0x210))
        #expect(host.fakeStreamer.referenceEntryFormIDCalls == [FormID(0x210), FormID(0x210)])
        #expect(hooks.rebuilt.isEmpty)
    }

    /// With a script bridge, a walker through a door into an unloaded cell is placed there.
    @Test func aDoorIntoAnUnloadedCellMovesTheWalkerThere() throws {
        let fixtures = try CellSceneFixture()
        let door = fixtures.refrRecord(
            formID: 0x210, base: 0x100,
            teleport: TeleportFixture(door: 0x211, position: SIMD3(1, 2, 3), rotation: .zero)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("CELL", contents: fixtures.interiorCellGroup(
                    formID: 0x1234, refs: door
                ) + fixtures.interiorCellGroup(
                    formID: 0x1235, refs: fixtures.refrRecord(formID: 0x211, base: 0x100)
                ))
        )
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
        let entry = try RuntimeReferenceEntry(
            key: .plugin(name: "test.esm", objectID: 0x210), formID: FormID(0x210),
            isPersistent: false,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(door)))
        )
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        hooks.onNPCDoorCrossing?(Self.actor, FormID(0x210))
        #expect(bridge.relocateKeyToWorldspaceCalls.map(\.location) == [.interior(FormID(0x1235))])
        #expect(bridge.activateCalls.isEmpty, "the trip used the door before the fade")
    }
}
