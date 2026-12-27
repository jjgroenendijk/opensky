// The combat world reports hits to crime, perception, and dialogue, and runs kill cams.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCamera
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatReportsTests {
    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private var cinematic: CinematicCameraWorldAdapter {
        CinematicCameraWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let ally = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    init() {
        host.fakeDialogue.speechTimersValue = .vanilla
        host.fakeFactions.hostilityResult = .hostile
    }

    @Test func aHitIsReportedAsAnAssaultAndAsksForCombatLines() {
        let hit = ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        #expect(adapter.reporter.reportScriptHit(hit) == 0)
        #expect(host.fakeCrime.reportAssaultCalls.count == 1)
        #expect(host.fakeDialogue.combatLineCalls.map(\.speaker) == [Self.foe])
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.foe, feet: .zero)
        let back = ScriptHitEvent(target: .player, aggressor: Self.foe, damage: 30)
        adapter.reporter.reportScriptHit(back)
        #expect(host.fakeDialogue.combatLineCalls.map(\.speaker) == [Self.foe, Self.foe])
    }

    /// The arrow of a trap attacks for nobody, and nobody gets its kill.
    @Test func aHitByAnObjectIsNobodysAssault() {
        let hit = ScriptHitEvent(target: Self.foe, aggressor: Self.ally, damage: 30)
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeEffectsWorld.noteTrapHitCalls.isEmpty)
        #expect(host.fakeCrime.noteStrikeWithoutKillerCalls == [Self.foe])
    }

    /// A package that allows no combat start: scripts know the attacker, the law does not.
    @Test func aHitThatStartsNoFightIsNoAssault() {
        var hit = ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        hit.startsNoFight = true
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeCrime.noteStrikeWithoutKillerCalls.isEmpty)
        #expect(host.fakeDialogue.combatLineCalls.isEmpty)
        #expect(hit.scriptAggressor == .player)
    }

    /// The arrow of a trap names nobody and no projectile; its spell names its projectile.
    @Test func scriptsNeverSeeAnObjectAsTheAggressor() {
        var arrow = ScriptHitEvent(
            target: Self.foe, aggressor: Self.ally, source: FormID(0x40),
            projectile: FormID(0x50)
        )
        #expect(arrow.scriptAggressor == Self.ally && arrow.scriptProjectile == nil)
        arrow.isFromNobody = true
        #expect(arrow.scriptAggressor == nil && arrow.scriptProjectile == nil)

        var spell = ScriptHitEvent(
            target: Self.foe, aggressor: Self.ally, projectile: FormID(0x50)
        )
        spell.isFromNobody = true
        #expect(spell.scriptAggressor == nil && spell.scriptProjectile == FormID(0x50))
    }

    @Test func aNonHostileWeaponHitReportsNoAssault() {
        var hit = ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        hit.isNonHostile = true
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeFurniture.standCalls.isEmpty)
    }

    @Test func anAttackGetsASeatedActorUpWithTheQuickExit() {
        adapter.reporter.reportScriptHit(
            ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        )
        #expect(host.fakeFurniture.standCalls.map(\.exit) == [.quick])
    }

    /// The death comes after the blow and gets the instant exit, so a killing blow asks for
    /// none. An essential actor lives on.
    @Test(arguments: [
        (Float(1), ActorBase.Flags(), 1), (0, ActorBase.Flags(), 0),
        (0, .essential, 1), (0, .protected, 0)
    ])
    func aKillingBlowLeavesTheSeatToTheDeath(
        health: Float, flags: ActorBase.Flags, stands: Int
    ) {
        let values = FakeActorValueRuntimePort()
        values.currentResult = ActorValues(health: health, magicka: 0, stamina: 0)
        values.maximumsResult = ActorValues(repeating: 100)
        host.fakeActorValues.runtime = values
        host.fakeActorWorld.actorValueHolderResult = ActorValueHolder(
            key: Self.foe, subject: .generated
        )
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = flags
        host.fakeScripts.bridge = bridge
        adapter.reporter.reportScriptHit(
            ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        )
        #expect(host.fakeFurniture.standCalls.count == stands)
    }

    /// The pain reaction of a hostile spell says the hurt line, so the report itself does not.
    @Test func aPainfulSpellHitStartsAPainReactionOnAnyTarget() {
        var spell = ScriptHitEvent(
            target: Self.foe, aggressor: .player, projectile: FormID(0x50)
        )
        spell.causesPain = false
        adapter.reporter.reportScriptHit(spell)
        #expect(host.fakeCombat.reactToPainCalls.isEmpty)
        spell.causesPain = true
        adapter.reporter.reportScriptHit(spell)
        #expect(host.fakeCombat.reactToPainCalls.map(\.actor) == [Self.foe])
        #expect(host.fakeCombat.reactToPainCalls.map(\.cause) == [.hostileEffect])
        #expect(host.fakeDialogue.combatLineCalls.isEmpty)
    }

    @Test func skillUsesAndWeaponMagicGoToTheirPorts() {
        host.fakeProgression.reportSkillUseResult = 2
        #expect(adapter.reporter.reportSkillUse(SkillUseEvent(
            actor: .player,
            action: .blockedBlow,
            amount: 5
        )) == 2)
        #expect(adapter.reporter.applyWeaponEnhancement(attacker: .player, target: Self.foe) == 0)
        #expect(host.fakeMagic.worldArchetypeActions.applyWeaponEnhancementCalls.count == 1)
    }

    @Test func aHostileDeathStartsAKillCamWithTheHostilesLeft() {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.foe, feet: .zero),
            CombatActorObservation(key: Self.ally, feet: .zero)
        ]
        cinematic.actorDied(Self.foe)
        #expect(host.fakeCinematicCamera.playKillCamCalls.map(\.remainingHostiles) == [1])
        cinematic.actorDied(.player)
        host.fakeCinematicCamera.isPlaying = true
        cinematic.actorDied(Self.foe)
        #expect(host.fakeCinematicCamera.playKillCamCalls.count == 1)
    }

    /// An actor placed with heading 0 looks north, a yaw of a quarter turn.
    @Test func anActorsAnchorTurnsWithItsYaw() {
        host.gameSession = FakeGameSessionPort()
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: SIMD3(1, 2, 3), heading: 0
        )
        let anchor = cinematic.cinematicAnchor(of: Self.foe)
        #expect(anchor?.position == SIMD3(1, 2, 3))
        #expect(anchor?.yaw == .pi / 2)
    }

    @Test func withoutASessionTheCameraHasNoAnchors() {
        let camera = cinematic
        #expect(camera.anchorPosition(of: Self.foe) == nil)
        #expect(camera.cinematicAnchor(of: .player) == nil)
        #expect(camera
            .cameraShotFacts(attacker: .player, target: Self.foe, projectile: 1) == .empty)
        #expect(camera.playerPosition == nil)
        #expect(camera.cameraPaths == nil)
        #expect(camera.cameraTrack(model: "Cameras/KillCam.nif") == nil)
        #expect(!camera.startImageSpaceModifier(Self.foe))
        #expect(CinematicCameraWorldAdapter.killCamSettings(nil).baseOdds > 0)
    }
}
