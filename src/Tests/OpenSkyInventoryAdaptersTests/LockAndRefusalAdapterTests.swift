// The lock and refused-activation adapters gather their facts from the session ports.

import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
@testable import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct LockAndRefusalAdapterTests {
    private let host = InventoryHost()
    private static let key = InventoryAdapterFixture.key

    @Test func lockFactsComeFromTheirPorts() {
        let locks = LockWorldAdapter(game: host, stage: nil)
        let locked = InventoryAdapterFixture.interaction(
            .open, lock: LockData(level: .novice, key: nil)
        )
        host.fakePerks.modifiedValueAtOnLockResult = 2
        host.fakePerks.modifiedValueAtOnGivenResult = 1
        host.fakeProgression.reportSkillUseResult = 5
        host.fakeCrime.reportLockpickingResult = 10
        host.fakeInventory.nameResult = "Lockpick"
        host.fakeStreamer.residents.residentInteractions = [
            locked,
            InventoryAdapterFixture.interaction(.take)
        ]
        #expect(locks.lockpickingSkill == 0)
        #expect(locks.encounterLevel(of: Self.key) == 1)
        #expect(locks.perkValue(1, at: .modLockpickSweetSpot, lock: Self.key, level: 25) == 2)
        #expect(locks.activationFilter(of: Self.key) == 1)
        let use = SkillUseEvent(actor: .player, action: .lockpick, amount: 1)
        #expect(locks.reportSkillUse(use) == 5)
        #expect(locks.reportLockpickingCrime(on: Self.key) == 10)
        locks.countLockPicked()
        #expect(locks.lockables() == [locked])
        #expect(locks.itemName(FormID(0xA)) == "Lockpick")
        #expect(host.fakeWorldState.incrementMiscStatCalls.map(\.name) == ["Locks Picked"])
        #expect(host.fakePerks.modifiedValueAtOnLockCalls.map(\.lock.level) == [25])
    }

    @Test func eachFrameStepsTheLockpickingBoard() {
        LockWorldAdapter(game: host).stepLockpicking()
        #expect(host.fakeLockpickingMenu.tickCallCount == 1)
    }

    @Test func anUnplacedTargetHasNoFacts() {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        host.fakeActorWorld.isInCombatResult = true
        let bed = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.use))
        #expect(refusal.facts(for: bed) == ActivationFacts())
    }

    @Test func aTalkTargetGathersTheActorState() throws {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.actorEntry()
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence(isParalysed: true)
        host.fakeMagic.reanimatedActors = [Self.key]
        host.fakeScenes.blocksActivationResult = true
        host.fakeRagdoll.isDownedEssentialResult = true
        host.fakeIdles.furnitureResolutionValue = FurnitureConditionResolution(uses: [
            Self.key: FurnitureUse(
                sitState: .readyToStand, animationType: 0, entry: 0, furniture: nil
            )
        ])
        let talk = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.talk))
        let actor = try #require(refusal.facts(for: talk).actor)
        #expect(actor.sceneBlocks)
        #expect(actor.isParalysed)
        #expect(actor.isReanimated)
        #expect(actor.isBleedingOut)
        #expect(actor.isChangingSeat)
        #expect(!actor.isInCombat)
        #expect(!actor.isFleeing)
        #expect(!actor.isUnconscious)
    }

    /// The bodies fade in the render poses, and the End scripts run in the script world. Both
    /// also hold up the search of a dead body.
    @Test func aFadingBodyAndALineEndReachLivingAndDeadActors() throws {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        let entry = try InventoryAdapterFixture.actorEntry()
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        host.fakeIdles.furnitureResolutionValue = .empty
        let session = FakeGameSessionPort()
        var poses = RenderInstancePoses()
        session.instancePosesValue = poses
        host.gameSession = session
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState()
        bridge.isLineEndRunning = false
        host.fakeScripts.bridge = bridge
        let talk = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.talk))
        let search = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.search))
        #expect(refusal.facts(for: search) == ActivationFacts(actor: ActorActivationState()))

        poses.bodyFades = [entry.formID.rawValue: 0]
        session.instancePosesValue = poses
        #expect(refusal.facts(for: talk).actor?.isFading == true)
        #expect(refusal.facts(for: search).actor?.isFading == true)
        poses.bodyFades = [:]
        poses.fades = [entry.formID.rawValue: 0.5]
        session.instancePosesValue = poses
        #expect(refusal.facts(for: talk).actor?.isFading == true)

        bridge.isLineEndRunning = true
        #expect(refusal.facts(for: search).actor?.lineEndRuns == true)
    }

    @Test func aChairIsFullWhenOtherActorsHoldEveryPlace() throws {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        let ledger = FakeFurnitureSeatLedgerPort()
        host.fakeFurniture.ledger = ledger
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.referenceEntry()
        let chair = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(
            .activate, seats: [InventoryAdapterFixture.seat()]
        ))
        #expect(refusal.facts(for: chair).furniture?.isFull == false)
        ledger.holdersResult = [0: .generated(9)]
        #expect(refusal.facts(for: chair).furniture?.isFull == true)
        ledger.holdersResult = [0: .player]
        #expect(refusal.facts(for: chair).furniture?.isFull == false)
    }

    @Test func aSeatedPlayerGetsUpFromAnyFurniture() {
        let interactions = InventoryInteractions(hosts: host)
        let seat = InventoryAdapterFixture.seat()
        let chair = InventoryAdapterFixture.interaction(.activate, seats: [seat])
        let refusedWhileStanding = !interactions.leaveSeat(chair)
        #expect(refusedWhileStanding)
        host.fakeFurniture.occupancies[.player] = FurnitureOccupancy(
            seat: PackageSeat(furniture: .generated(9), index: 0, seat: seat), entry: 1
        )
        #expect(!interactions.leaveSeat(InventoryAdapterFixture.interaction(.take)))
        #expect(host.fakeFurniture.standCalls.isEmpty)
        #expect(interactions.leaveSeat(chair))
        #expect(host.fakeFurniture.standCalls.map(\.actor) == [.player])
    }

    @Test func theCombatLoopSaysWhomAnActorFightsAndFollows() throws {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        host.fakeStreamer.referenceEntryFormIDResult = try InventoryAdapterFixture.actorEntry()
        let talk = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.talk))
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        host.fakeIdles.furnitureResolutionValue = .empty
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        #expect(refusal.facts(for: talk).actor?.fightsPlayersGroup == false)
        #expect(refusal.facts(for: talk).actor?.isCommanded == false)

        loop.commanders = [Self.key: .generated(7)]
        loop.targets = [Self.key: .player]
        #expect(refusal.facts(for: talk).actor?.fightsPlayersGroup == true)
        #expect(refusal.facts(for: talk).actor?.isCommanded == true)

        loop.commanders = [Self.key: .player, .generated(8): .player]
        loop.targets = [Self.key: .generated(8)]
        #expect(refusal.facts(for: talk).actor?.fightsPlayersGroup == true)
        #expect(refusal.facts(for: talk).actor?.isCommanded == true)

        loop.targets = [Self.key: .generated(9)]
        #expect(refusal.facts(for: talk).actor?.fightsPlayersGroup == false)
    }

    @Test func aFailedPressPlaysTheNoActivationSoundFlat() throws {
        let refusal = ActivationRefusalWorldAdapter(game: host, stage: nil)
        let director = FakeWorldAudioSoundDirectorPort()
        host.fakeAudio.soundDirector = director
        refusal.soundFailedPress(nil)
        #expect(director.playInterfaceSoundCalls.isEmpty)

        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(
            from: ESMFile(data: InventoryBaselineFixture.pluginBytes())
        )
        host.fakeInventory.runtime = runtime
        refusal.soundFailedPress(nil)
        let door = InventoryAdapterFixture.target(InventoryAdapterFixture.interaction(.open))
        refusal.soundFailedPress(ActivationRefusalEvent(target: door, refusal: .blocked))
        refusal.soundFailedPress(ActivationRefusalEvent(target: door, refusal: .mounted))
        let sound = InventoryBaselineFixture.noActivationSound
        #expect(director.playInterfaceSoundCalls == [sound, sound])
    }
}
