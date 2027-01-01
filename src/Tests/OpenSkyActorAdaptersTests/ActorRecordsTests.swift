// The actor adapters read races, packages, and templates through the records port, and
// answer nothing when a store is not loaded.

import OpenSkyActorAdapters
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ActorRecordsTests {
    private let host = ActorHost()

    init() throws {
        host.actorRecords = FakeActorRecords()
        let entry = try PackageRuntimeFixture.residentActor(0x20, base: 0x30)
        host.fakeStreamer.residents.residentActorEntryResult = entry
        host.fakeActorWorld.combatActorsResult = [CombatActorObservation(
            key: entry.key,
            feet: .one
        )]
    }

    @Test func withoutTemplatesAnActorHasNoGraphNameOrSounds() {
        let events = ActorGraphWorldAdapter(game: host, stage: nil).graphEvents
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        #expect(events.graphBase(of: key, base: FormID(0x30)) == nil)
        #expect(events.actorSoundSources().isEmpty)
        #expect(actors.displayName(of: key, base: FormID(0x30)) == nil)
    }

    /// A graph runs only for an actor whose records name one, and only when graphs are on.
    @Test func anActorWithoutAGraphInItsRecordsCannotRunOne() {
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        host.fakeActorGraphs.isEnabled = false
        #expect(!graphs.canRunGraph(PackageRuntimeFixture.key(0x20)))
        host.fakeActorGraphs.isEnabled = true
        #expect(!graphs.canRunGraph(PackageRuntimeFixture.key(0x20)))
    }

    /// The player's own race graph decides, else the character's. An actor without a race
    /// graph finds no idle.
    @Test func theRootBehaviorFollowsThePlayersGraph() {
        let records = FakeActorRecords()
        records.rootBehaviors = [
            PlayerBehaviorGraph.characterProjectPath: "0_master.hkx", "wolf.hkx": "beast.hkx"
        ]
        host.actorRecords = records
        let idles = IdleWorldAdapter(game: host, stage: nil)
        #expect(idles.rootBehavior(of: .player) == "0_master.hkx")
        host.fakePlayer.graphProject = "wolf.hkx"
        #expect(idles.rootBehavior(of: .player) == "beast.hkx")
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        #expect(graphs.rootBehavior(of: PackageRuntimeFixture.key(0x20)) == nil)
    }

    /// Clips move an actor by the data of the project its graph runs.
    @Test func theAnimationProjectFollowsTheGraph() {
        let idles = IdleWorldAdapter(game: host, stage: nil)
        let actor = PackageRuntimeFixture.key(0x20)
        #expect(idles.animationProject(of: .player) == "defaultmale")
        host.fakePlayer.graphProject = "meshes\\actors\\canine\\wolfproject.hkx"
        #expect(idles.animationProject(of: .player) == "wolfproject")
        host.fakeActorGraphWorld.animationProjectResult = "defaultfemale"
        #expect(idles.animationProject(of: actor) == "defaultfemale")
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        #expect(graphs.animationProject(of: actor) == nil, "no templates are loaded")
        host.fakeStreamer.residents.residentActorEntryResult = nil
        #expect(graphs.animationProject(of: actor) == nil)
        #expect(!graphs.isActorGraphWorldCovered)
    }

    @Test func withoutRacesNoBeastFormOrMountOffset() {
        let beasts = BeastFormWorldAdapter(game: host, stage: nil)
        let mounts = MountWorldAdapter(game: host, stage: nil)
        #expect(!beasts.force(.werewolf))
        #expect(host.fakeInventory.scriptItems.scriptUnequipAllCalls.isEmpty)
        #expect(
            mounts.dismountOffset(of: PackageRuntimeFixture.key(0x20))
                == RaceProperties.MountOffsets.fallbackDismount
        )
    }

    @Test func withoutAPackageStoreAPackageHasNoIdles() {
        let idles = IdleWorldAdapter(game: host, stage: nil).placement
        #expect(idles.packageIdleList(FormID(0x40)) == nil)
    }

    @Test func aTakenMountDrivesWithTheRecordsConfiguration() {
        let mounts = MountWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        host.fakeStreamer.actors.takeRiddenActorResult = NPCRiddenHold(
            actor: key, formID: FormID(0x20),
            placement: PlacedReference.Placement(position: .zero, rotation: .zero),
            scale: 1, feetPosition: .one, yaw: 0.5
        )
        let bound = SIMD3<Float>(31.82, 103.29, 84.52)
        host.fakeStreamer.actors.npcBodyHalfExtents = { _ in bound }
        host.fakeStreamer.actors.npcWaterPushRace = { _ in WaterPushRace(strongCurrent: 6.25) }
        host.fakeStreamer.actors.npcMovementSpeeds = { _ in
            var speeds = ActorMovementSpeeds()
            speeds.tiltsFrontBack = true
            return speeds
        }
        var place = ReferenceTransformOverride(
            placement: PlacedReference.Placement(position: .zero, rotation: .zero), scale: 1
        )
        place.tilt = SIMD2(-0.3, 0)
        host.fakeStreamer.actors.npcTransformResult = place
        let start = mounts.takeMount(key, kind: .horse, saddleBone: "SaddleBone")
        #expect(start?.feet == .one)
        #expect(start?.yaw == 0.5)
        #expect(start?.shape == ActorBodyShape(halfExtents: bound, sizing: .creature, scale: 1))
        #expect(start?.tiltFlags == GroundTiltFlags(frontBack: true))
        #expect(start?.tilt == GroundTilt(pitch: -0.3))
        #expect(start?.waterPushRace.strongCurrent == 6.25)
    }

    @Test func thePlayerRigAndGraphReadTheRecords() {
        let player = PlayerWorldAdapter(game: host, stage: nil)
        host.cellRunner = FakeSerialCellBuildRunnerPort()
        host.fakeWorldState.componentResult = PlayerIdentityState(
            race: FormID(0x13746), isFemale: true, name: "Lydia"
        )
        #expect(player.rigSource() != nil)
        #expect(player.playerBehaviorProject == nil)
    }

    /// An actor that a quest alias named shows that name.
    @Test func aQuestDisplayNameWinsOverTheBaseName() {
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        host.fakeWorldState.componentResult = QuestDisplayName(
            message: FormID(0x90), quest: FormID(0x100), run: 1
        )
        host.fakeMessageWorld.questDisplayNameResult = "Krev the Wise"
        #expect(actors.displayName(of: key, base: FormID(0x30)) == "Krev the Wise")
        #expect(host.fakeMessageWorld.questDisplayNameCalls.last?.baseName.isEmpty == true)
        #expect(actors.questDisplayName(of: key, baseName: "Krev") == "Krev the Wise")
    }

    /// A race that cannot draw in the water refuses a draw only while its actor swims.
    @Test func onlyASwimmingActorRefusesADraw() {
        let runtime = FakeActorValueRuntimePort()
        var baseline = ActorValueBaseline(
            maximums: ActorValues(repeating: 100), regenPercentPerSecond: ActorValues(repeating: 0)
        )
        baseline.drawsInWater = false
        runtime.baselineResult = baseline
        host.fakeActorValues.runtime = runtime
        host.fakeStreamer.residents.residentActorPlacementResult = ResidentActorPlacement(
            base: FormID(0x30), cell: nil
        )
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        #expect(actors.combatActor(key: key)?.refusesDraw == false)
        host.fakeStreamer.actors.npcMovement.isSwimmingResult = true
        #expect(actors.combatActor(key: key)?.refusesDraw == true)
    }

    /// The draw event of an actor whose graph still loads would be lost.
    @Test func anActorWhoseGraphStillLoadsRefusesADraw() {
        host.fakeStreamer.residents.residentActorPlacementResult = ResidentActorPlacement(
            base: FormID(0x30), cell: nil
        )
        let actors = ActorWorldAdapter(game: host, stage: nil)
        let key = PackageRuntimeFixture.key(0x20)
        let graphs = FakeActorGraphPort()
        graphs.isStartingResult = true
        host.fakeActorGraphWorld.graphs = graphs
        #expect(actors.combatActor(key: key)?.refusesDraw == false, "it has no graph to wait for")
        host.fakeActorGraphWorld.canRunGraphResult = true
        #expect(actors.combatActor(key: key)?.refusesDraw == true)
    }
}

@MainActor
struct DragonMountWorldspaceTests {
    /// The player mounts a dragon only in a worldspace of the default object's list.
    @Test func onlyAListedWorldspaceAllowsDragonMounts() throws {
        let records = FakeActorRecords()
        records.worldspaceIDs = [
            "Tamriel": ResolvedFormID(plugin: "base.esm", objectID: 0x3C),
            "Sovngarde": ResolvedFormID(plugin: "base.esm", objectID: 0x3D)
        ]
        #expect(!records.allowsDragonMounts(inWorldspace: "Tamriel"), "no list is named")
        records.dragonMountWorldspaces = ResolvedFormID(plugin: "base.esm", objectID: 0x900)
        #expect(!records.allowsDragonMounts(inWorldspace: "Tamriel"), "the list is missing")
        let file = try ESMFixture.plugin(records: [
            FormListFixture.recordBytes(formID: 0x900, entries: [0x3C])
        ])
        records.formListStore = FormListStore(plugins: [("base.esm", file)])
        #expect(records.allowsDragonMounts(inWorldspace: "Tamriel"))
        #expect(!records.allowsDragonMounts(inWorldspace: "Sovngarde"))
        #expect(!records.allowsDragonMounts(inWorldspace: "Nowhere"))
    }
}
