// The NPC movement hooks the AI adapter hangs on the cell streamer.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AINPCMovementStepsTests {
    private final class Hooks: NPCMovementHooks, NPCCellRebuilds {
        var onNPCMovementPersist: ((NPCMovementPersistence) -> Void)?
        var onNPCCellHandoff: ((NPCMovementPersistence) -> Void)?
        var onNPCLocomotionDrive: ((NPCLocomotionDriveUpdate) -> Void)?
        var onNPCLanding: ((ReferenceKey, WalkLanding) -> Void)?
        var npcStandingActors: (() -> [NPCNeighbour])?
        var npcMovementSpeeds: ((ReferenceKey) -> ActorMovementSpeeds)?
        var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)?
        var npcHeightScale: ((ReferenceKey) -> Float)?
        var npcIsImmobile: ((ReferenceKey) -> Bool)?
        var npcNeverOpensDoors: ((ReferenceKey) -> Bool)?
        var npcAvoidsRoads: ((ReferenceKey) -> Bool)?
        var npcWater: ((ReferenceKey) -> NavigationWaterAccess)?
        var npcRefusedDoors: ((ReferenceKey, [FormID]) -> Set<FormID>)?
        var npcAngularTolerance: ((ReferenceKey) -> Float?)?
        var rebuilt: [CellSceneLocation] = []
        var cellStreamer: Hooks {
            self
        }

        func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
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
        #expect(hooks.npcRefusedDoors?(Self.actor, [FormID(0x30)]) == [FormID(0x30)])
        let open: ReferenceLockState? = ReferenceLockState(isLocked: false, level: 0, key: nil)
        host.fakeWorldState.componentResult = open
        #expect(hooks.npcRefusedDoors?(Self.actor, [FormID(0x30)]).isEmpty == true)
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

    @Test func everyMovementHookIsHung() {
        #expect(hooks.onNPCMovementPersist != nil)
        #expect(hooks.onNPCCellHandoff != nil)
        #expect(hooks.onNPCLocomotionDrive != nil)
        #expect(hooks.onNPCLanding != nil)
        #expect(hooks.npcStandingActors != nil)
        #expect(hooks.npcIsImmobile?(Self.actor) == false)
        #expect(hooks.npcNeverOpensDoors?(Self.actor) == false)
        #expect(hooks.npcAvoidsRoads?(Self.actor) == false)
        #expect(hooks.npcWater?(Self.actor) == .walksAndSwims)
        #expect(hooks.npcRefusedDoors?(Self.actor, [FormID(0x30)]) == [FormID(0x30)])
        #expect(hooks.rebuilt.isEmpty)
    }
}
