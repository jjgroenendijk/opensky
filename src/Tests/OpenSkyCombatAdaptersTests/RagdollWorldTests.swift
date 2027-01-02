// The ragdoll world runs the coordinator's commands and reads bodies, health, and deaths.

import Foundation
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct RagdollWorldTests {
    private let host = CombatHost()
    private let graphs = FakeActorGraphPort()
    private var adapter: RagdollWorldAdapter {
        RagdollWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    init() {
        host.fakeActorGraphWorld.graphs = graphs
    }

    @Test func withoutRecordsThereIsNoSessionData() {
        #expect(adapter.sessionData() == nil)
    }

    /// The crosshair touches an animated actor's hit bodies, and a ragdoll's own bodies.
    @Test func theHitBodiesFollowTheAnimationOrTheRagdoll() throws {
        #expect(adapter.hitBodies(of: Self.actor).isEmpty)
        let box = DynamicBodyColliderShape(
            transform: matrix_identity_float4x4, geometry: .box(halfExtents: [4, 4, 4]),
            material: nil
        )
        let definition = RagdollDefinition(bones: [RagdollBoneDefinition(
            boneName: "NPC Head", boneIndex: 0,
            body: DynamicBodyDefinition(volumes: [], mass: 1, colliderShapes: [box]),
            bindBoneMatrix: matrix_identity_float4x4
        )], joints: [])
        host.fakeRagdoll.ragdollDefinitionResult = definition
        let cell = CellSceneLocation.interior(FormID(0x10))
        let pose = RagdollActorPose(
            reference: FormID(0x20), cell: cell, scale: 1,
            actorToWorld: MatrixMath.translation(SIMD3(100, 0, 0)), skeletonMeshPath: "",
            skeleton: HKASkeleton(
                name: nil, bones: [HKABone(name: "NPC Head", lockTranslation: false)],
                parentIndices: [-1],
                referencePose: [HKABonePose(transform: matrix_identity_float4x4)]
            ),
            animatedBoneMatrices: [matrix_identity_float4x4]
        )
        let posed = RagdollWorldAdapter.HitBodies(owner: adapter).posed(of: Self.actor, at: pose)
        #expect(posed.map(\.reference) == [FormID(0x20)])
        let head = try #require(posed.first?.bounds.centre)
        #expect(simd_distance(head, SIMD3(100, 0, 0)) < 0.01)

        let instance = try #require(RagdollInstance(
            definition: definition, animatedBoneMatrices: [matrix_identity_float4x4],
            actorToWorld: MatrixMath.translation(SIMD3(0, 70, 0)), blendDuration: 0,
            cell: cell, actor: FormID(0x20), key: Self.actor
        ))
        var world = RagdollWorld()
        world.add(instance, for: Self.actor, in: cell)
        let runtime = FakeRagdollRuntimePort()
        runtime.worldValue = world
        host.fakeRagdoll.runtime = runtime
        let fallen = try #require(adapter.hitBodies(of: Self.actor).first?.bounds.centre)
        #expect(simd_distance(fallen, SIMD3(0, 70, 0)) < 0.01)
    }

    @Test func theKillCamHearsOfADeath() {
        adapter.run([.actorDied(Self.actor)])
        #expect(host.fakeCinematicWorld.actorDiedCalls == [Self.actor])
    }

    @Test func theKillEndsTheBleedout() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        bridge.scriptedStateResult = ScriptedReferenceState()
        adapter.run([.actorDied(Self.actor)])
        #expect(bridge.updateScriptedStateCalls.isEmpty)
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.bleedingOut: true]
        )
        adapter.run([.actorDied(Self.actor)])
        #expect(bridge.updateScriptedStateCalls == [Self.actor])
    }

    @Test func aPlayerRagdollWithoutABodyIsDropped() {
        adapter.run([.publishPlayerRagdoll(["NPC Head": matrix_identity_float4x4])])
        #expect(host.fakeCrime.reportMurderCalls.isEmpty)
    }

    @Test func bleedoutAndKnockdownRaiseTheActorGraph() {
        adapter.run([
            .enterBleedout(Self.actor, isPlain: false),
            .leaveBleedout(Self.actor, fillsHealth: false), .enterKnockdown(Self.actor),
            .getUp(Self.actor, feet: SIMD3(1, 2, 3), yaw: 0.5), .endKnockdown(Self.actor)
        ])
        #expect(graphs.raiseCalls.map(\.event) == [
            RagdollGraphNames.bleedOutStart, RagdollGraphNames.bleedOutStop,
            RagdollGraphNames.ragdollInstant, RagdollGraphNames.getUpStart
        ])
        #expect(host.fakeStreamer.actors.takeFallenActorCalls == [Self.actor])
        #expect(host.fakeStreamer.actors.steerRiddenActorCalls.count == 1)
        #expect(host.fakeStreamer.actors.releaseRiddenActorCalls == [Self.actor])
    }

    @Test func thePlayerKnockdownNeedsASession() {
        adapter.run([
            .enterKnockdown(.player), .getUp(.player, feet: .zero, yaw: nil), .endKnockdown(.player)
        ])
        #expect(graphs.raiseCalls.isEmpty)
        #expect(host.fakeStreamer.actors.releaseRiddenActorCalls.isEmpty)
    }

    @Test func withoutABridgeAZeroHealthActorDies() {
        #expect(adapter.zeroHealthOutcome(of: Self.actor, killer: .player) == .dies)
        #expect(!adapter.blocksBleedoutRecovery(of: Self.actor))
        #expect(adapter.bleedoutHealth(of: Self.actor) == nil)
        #expect(!adapter.timesBleedout(of: Self.actor))
        #expect(adapter.canBleedOutPlainly(Self.actor))
        adapter.refillInBleedout(share: 0.5, seconds: 1, of: Self.actor)
        #expect(adapter.getUpDuration(of: Self.actor) == nil)
        #expect(adapter.getUpDuration(of: .player) == nil)
        #expect(adapter.placedDeath(of: Self.actor) == nil, "no placed actor")
    }

    @Test func poseReadsNeedLoadedActors() {
        host.fakeStreamer.residentCellLocations = [.interior(FormID(0x100))]
        #expect(adapter.residentRagdollCells == [.interior(FormID(0x100))])
        #expect(adapter.holder(of: .player) == .player)
        #expect(adapter.holder(of: Self.actor) == nil)
        #expect(!adapter.hasZeroHealth(Self.actor))
        #expect(adapter.ragdollPose(of: Self.actor) == nil)
        #expect(adapter.ragdollPose(of: .player) == nil)
        #expect(adapter.animatedPose(of: .player) == nil)
        #expect(adapter.animatedPose(of: Self.actor) == nil)
        #expect(!adapter.raisePlayerGraphEvent("GetUpStart"))
        adapter.restartPlayerGraph()
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 5)
        #expect(adapter.ragdollStepWorld.water?.sample(.zero)?.surface == 5)
    }

    @Test func aDeathResetRestartsThePlayersGraphs() {
        let session = FakeGameSessionPort()
        let locomotion = FakeLocomotionBridgePort()
        session.locomotion = locomotion
        host.gameSession = session
        adapter.restartPlayerGraph()
        #expect(locomotion.restartGraphsCallCount == 1)
    }

    /// A walked actor's bodies spawn where it walked to, at its drawn height.
    @Test func theRagdollFrameIsWhereAndHowBigTheActorDraws() {
        let placed = PlacedReference.Placement(position: SIMD3(0, 0, 0), rotation: .zero)
        let moved = ReferenceTransformOverride(
            placement: PlacedReference.Placement(position: SIMD3(800, 0, 0), rotation: .zero),
            scale: 1
        )
        let frame = ActorDrawnFrame(
            placed: placed, scale: 1, moved: moved, height: 1.3
        )
        #expect(frame.scale == 1.3)
        #expect(frame.actorToWorld.columns.3.x == 800)
        #expect(abs(frame.actorToWorld.columns.0.x - 1.3) < 1e-5)
        let still = ActorDrawnFrame(
            placed: placed, scale: 2, moved: nil, height: 1
        )
        #expect(still.scale == 2)
        #expect(still.actorToWorld.columns.3.x == 0)
    }

    @Test func remainsWithoutRecordsKeepTheCorpseAndShowNoBlood() {
        #expect(!adapter.dropWeapon(of: Self.actor))
        #expect(adapter.decapitationCut(of: Self.actor) == nil)
        #expect(adapter.isCorpseKept(Self.actor))
        #expect(!adapter.hasAshPile(Self.actor))
        adapter.removeCorpse(Self.actor)
        adapter.showDecapitation(of: Self.actor)
        #expect(host.fakeEffects.attachCalls.isEmpty)
    }

    @Test func theHoldsAndTheKillerComeFromMagicAndTheIdles() {
        let idles = FakeIdlePort.standing()
        host.fakeIdleWorld.idles = idles
        idles.pairs = [PairedAnimationPlay(
            lead: .player, partner: Self.actor, idle: "Kill", event: "pa_Kill", start: 0
        )]
        idles.furnitureResolution = FurnitureConditionResolution(uses: [
            Self.actor: FurnitureUse(
                sitState: .sitting, animationType: 0, entry: 0, furniture: nil
            )
        ])
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence(isParalysed: true)
        #expect(adapter.pairedKillers == [Self.actor: .player])
        #expect(adapter.isOnFurniture(Self.actor))
        #expect(!adapter.isOnFurniture(.player))
        #expect(adapter.isParalysed(Self.actor))
        #expect(!adapter.isGrabbed(Self.actor))
    }

    @Test func aDeathIsReportedToTheStoryAndMagic() {
        #expect(adapter.beginDying(Self.actor, killer: .player, manner: []) == 0)
        #expect(host.fakeStoryWorld.reportDyingCalls.map(\.victim) == [Self.actor])
        #expect(host.fakeMagic.soulTrapping.noteDeathCalls.map(\.victim) == [Self.actor])
        #expect(adapter.selectedRagdollActor == nil)
        #expect(adapter.playerFeetPosition == nil)
        #expect(!adapter.searchCorpse(Self.actor))
        #expect(host.fakeStoryWorld.reportDeathCalls.isEmpty)
        #expect(adapter.finishDeath(of: Self.actor, killer: .player) == 0)
        #expect(host.fakeStoryWorld.reportDeathCalls.map(\.killer) == [.player])
    }

    /// A raised actor dies again with no `OnDeath`, murder, or death item.
    @Test func aSecondDeathHasNoDeadMoment() {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.deathHandled: true]
        )
        host.fakeScripts.bridge = bridge
        _ = adapter.beginDying(Self.actor, killer: nil, manner: [])
        #expect(host.fakeStoryWorld.reportDyingCalls.map(\.killer) == [nil])
        #expect(bridge.recordKillCalls.map(\.killer) == [nil])
        #expect(adapter.finishDeath(of: Self.actor, killer: nil) == 0)
        #expect(host.fakeStoryWorld.reportDeathCalls.isEmpty)
        #expect(bridge.updateScriptedStateCalls.isEmpty)
    }

    @Test func aKillByACommandedActorCountsForItsCommander() {
        let loop = FakeCombatLoopRuntimePort()
        loop.commanders = [Self.actor: .player]
        host.fakeCombat.loop = loop
        host.fakeMagicWorld.actorHasKeywordResult = true
        _ = adapter.beginDying(.player, killer: Self.actor, manner: [])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name).contains("People Killed"))
    }

    @Test func aSilentKillIsReportedAsOne() {
        _ = adapter.beginDying(Self.actor, killer: nil, manner: .silent)
        #expect(host.fakeStoryWorld.reportDyingCalls.map(\.isSilent) == [true])
    }

    @Test func aDeathNamesTheWeaponOfTheKillersOwnHit() {
        var hit = CombatHitRecord(damage: 10, kind: .melee, attacker: .player)
        hit.weapon = FormID(0x0A01)
        host.fakeRagdoll.lastHitResult = hit
        _ = adapter.beginDying(Self.actor, killer: .player, manner: [])
        _ = adapter.beginDying(Self.actor, killer: nil, manner: [])
        #expect(host.fakeMagic.soulTrapping.noteDeathCalls.map(\.weapon) == [FormID(0x0A01), nil])
    }
}

extension RagdollWorldTests {
    /// The race's `ONAM` opens and `LNAM` closes; with no corpse or player position
    /// placed, nothing plays.
    @Test func aCorpseLootSoundComesFromItsRace() throws {
        let data = Data(count: 128)
        let fields = ESMFixture.field("DATA", data)
            + ESMFixture.field("ONAM", ESMFixture.u32(0x03DE35))
            + ESMFixture.field("LNAM", ESMFixture.u32(0x03DE39))
        let race = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE",
                formID: 0x13746,
                data: fields
            )),
            localized: false
        )
        #expect(RagdollDeathsAdapter.lootSound(of: race, closing: false) == FormID(0x03DE35))
        #expect(RagdollDeathsAdapter.lootSound(of: race, closing: true) == FormID(0x03DE39))
        #expect(RagdollDeathsAdapter.lootSound(of: nil, closing: true) == nil)
        host.fakeEffectsWorld.raceResult = race
        adapter.playLootSound(of: Self.actor, closing: false)
        adapter.playLootSound(of: Self.actor, closing: true)
        #expect(adapter.deaths.corpsePosition(of: Self.actor) == nil)
    }

    @Test func aKillByThePlayerCountsTheVictimsActorTypes() {
        host.fakeMagicWorld.actorHasKeywordResult = true
        _ = adapter.beginDying(.player, killer: .player, manner: [])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == [
            "People Killed", "Animals Killed", "Undead Killed", "Daedra Killed",
            "Automatons Killed"
        ])
        host.fakeWorldState.incrementMiscStatCalls = []
        _ = adapter.beginDying(.player, killer: Self.actor, manner: [])
        #expect(host.fakeWorldState.incrementMiscStatCalls.isEmpty, "only the player's kills count")
    }

    @Test func aBeastFormKillOfABunnyMaulsAndCountsTheBunny() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        bridge.isInFactionResult = true
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.beastForm: true]
        )
        let records = FakeCombatRecords()
        records.miscStatSources = MiscStatSources(bunnyFaction: .generated(9))
        host.combatRecords = records
        host.fakeMagicWorld.actorHasKeywordResult = false
        _ = adapter.beginDying(.player, killer: .player, manner: [])
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == [
            "Mauls", "Bunnies Slaughtered"
        ])
        #expect(bridge.isInFactionCalls.map(\.faction) == [.generated(9)])
    }

    /// The `ACBS` bleedout override is in health points, so it becomes a share of the
    /// permanent maximum; an actor with no health has none.
    @Test func theBleedoutOverrideIsAShareOfMaximumHealth() {
        #expect(RagdollRecoveryAdapter.RecoveryReads.share(points: 40, maximum: 200) == 0.2)
        #expect(RagdollRecoveryAdapter.RecoveryReads.share(points: 40, maximum: 0) == 0)
    }
}

extension RagdollWorldTests {
    /// A corpse's new graph enters its ragdoll state before the reanimate get-up starts.
    @Test func aCorpseRisesOutOfTheRagdollState() {
        func start() -> CorpseRiseStart {
            adapter.startCorpseRise(Self.actor, feet: SIMD3(1, 2, 3), yaw: 0.5)
        }
        #expect(start() == .unavailable, "it can run no graph")
        host.fakeActorGraphWorld.canRunGraphResult = true
        #expect(start() == .waiting, "its graph has not started")
        #expect(graphs.raiseCalls.isEmpty)
        graphs.instanceResult = BehaviorFixture.instance(root: nil, table: BehaviorObjectTable())
        graphs.raiseResult = true
        #expect(start() == .waiting)
        graphs.handledResult = true
        #expect(start() == .playing)
        #expect(graphs.raiseCalls.map(\.event) == [
            RagdollGraphNames.ragdollInstant, RagdollGraphNames.getUpBegin
        ])
        #expect(graphs.setVariableCalls.map(\.name) == ["iGetUpType"])
        #expect(graphs.setVariableCalls.map(\.value) == [.int(0)])
        #expect(host.fakeStreamer.actors.takeRiddenActorCalls == [Self.actor])
        #expect(host.fakeStreamer.actors.steerRiddenActorCalls.count == 1)
        graphs.handledResult = false
        #expect(start() == .unavailable, "a graph without a ragdoll state")
    }

    /// Both graphs of the player hear a bleedout start and stop.
    @Test func thePlayersGraphHearsABleedout() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        host.fakeRagdoll.advancePlayerDeathResult = [
            .enterBleedout, .leaveBleedout
        ]
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(repeating: 0)
        host.fakeActorValues.runtime = values
        host.fakeMapWorld.settingTextsResult = GameSettingTexts<PlayerDeathText>.vanilla
        adapter.playerFall.advancePlayerDeath(delta: 1 / 60)
        #expect(session.locomotion.raiseCalls == [
            RagdollGraphNames.bleedOutStart, RagdollGraphNames.bleedOutStop
        ])
        #expect(session.setDownedViewCalls.count == 2)
        #expect(session.setDownedViewCalls.last == .end)
    }

    /// A trap dealt the blow: the death has no killer.
    @Test func anObjectIsNeverAKiller() throws {
        let trap = try EffectsTrapControlTests.placedTrap()
        host.fakeStreamer.referenceEntryKeyResult = trap
        _ = adapter.beginDying(Self.actor, killer: trap.key, manner: [])
        _ = adapter.beginDying(Self.actor, killer: .player, manner: [])
        #expect(host.fakeStoryWorld.reportDyingCalls.map(\.killer) == [nil, .player])
    }

    /// The menu's tab shows the name the prompt shows.
    @Test func aSearchedCorpseKeepsItsName() throws {
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x20), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeInventory.runtime = FakeWorldItemRuntimePort()
        host.fakeActorWorld.displayNameResult = "Gunjar"
        #expect(adapter.searchCorpse(Self.actor))
        host.fakeActorWorld.displayNameResult = nil
        #expect(adapter.searchCorpse(Self.actor))
        #expect(host.fakeContainerMenu.targetCalls.map(\.name) == ["Gunjar", ""])
    }
}
