// The combat world reports hits to crime, perception, and dialogue, and runs kill cams.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCamera
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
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
        let back = ScriptHitEvent(target: .player, aggressor: Self.foe, damage: 30)
        adapter.reporter.reportScriptHit(back)
        #expect(host.fakeDialogue.combatLineCalls.map(\.speaker) == [Self.foe, Self.foe])
    }

    /// A trap's arrow with a cause: the cause is the attacker, not the trap.
    @Test func aCausedHitIsBlamedOnItsCause() {
        var hit = ScriptHitEvent(target: Self.foe, aggressor: Self.ally, damage: 30)
        hit.cause = .player
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeEffectsWorld.noteTrapHitCalls.map(\.cause) == [.player])
        #expect(host.fakeEffectsWorld.noteTrapHitCalls.map(\.victim) == [Self.foe])
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
    }

    /// A trap with no cause attacks for nobody.
    @Test func aHitByAnObjectIsNobodysAssault() {
        let hit = ScriptHitEvent(target: Self.foe, aggressor: Self.ally, damage: 30)
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeEffectsWorld.noteTrapHitCalls.isEmpty)
    }

    /// The arrow of a trap names nobody and no projectile; its spell names the cause.
    @Test func scriptsNeverSeeAnObjectAsTheAggressor() {
        var arrow = ScriptHitEvent(
            target: Self.foe, aggressor: Self.ally, source: FormID(0x40),
            projectile: FormID(0x50)
        )
        #expect(arrow.scriptAggressor == Self.ally && arrow.scriptProjectile == FormID(0x50))
        arrow.isFromObject = true
        arrow.cause = .player
        #expect(arrow.scriptAggressor == nil && arrow.scriptProjectile == nil)

        var spell = ScriptHitEvent(
            target: Self.foe, aggressor: Self.ally, projectile: FormID(0x50)
        )
        spell.isFromObject = true
        #expect(spell.scriptAggressor == nil)
        spell.cause = .player
        #expect(spell.scriptAggressor == .player && spell.scriptProjectile == FormID(0x50))
    }

    @Test func aNonHostileWeaponHitReportsNoAssault() {
        var hit = ScriptHitEvent(target: Self.foe, aggressor: .player, damage: 30)
        hit.isNonHostile = true
        adapter.reporter.reportScriptHit(hit)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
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
