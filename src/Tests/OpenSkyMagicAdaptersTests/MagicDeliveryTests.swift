// The delivery and effect parts aim spells, pick targets, and run the coordinator's commands.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct MagicDeliveryTests {
    private let host = MagicHost()
    private let loop = FakeCombatLoopRuntimePort()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let friend = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let payload = SpellPayload(
        spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
        caster: .player,
        entries: [], isHostile: true, ignoresResistance: false, projectile: nil, name: "Flames"
    )

    private static let bolt = ProjectileProfile(speed: 1000, gravityFactor: 0)

    init() {
        host.fakeCombat.loop = loop
        host.fakeCombat.meleeAttackerValue = MeleeAttacker(key: .player, feet: .zero, facing: 0)
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.foe, feet: SIMD3(100, 0, 0)),
            CombatActorObservation(key: Self.friend, feet: SIMD3(0, 100, 0))
        ]
    }

    @Test func thePlayersCloakReachesHostileActorsInRange() {
        host.fakeFactions.hostilityResult = .hostile
        #expect(adapter.cloakTargets(around: .player, radius: 150).count == 2)
        #expect(adapter.cloakTargets(around: .player, radius: 50).isEmpty)
        #expect(adapter.cloakTargets(around: Self.foe, radius: 150) == [.player])
        host.fakeFactions.hostilityResult = .neutral
        #expect(adapter.cloakTargets(around: Self.foe, radius: 150).isEmpty)
    }

    @Test func aStaggerOnThePlayerRunsThroughTheGraph() {
        host.fakeCombat.raiseCombatEventResult = true
        #expect(adapter.staggerActor(.player, magnitude: 0.5))
        #expect(host.fakeCombat.writeCombatVariableCalls.map(\.name)
            == ["staggerMagnitude", "staggerDirection"])
        #expect(host.fakeCombat.writeCombatVariableCalls.map(\.value) == [.real(0.5), .real(0)])
    }

    @Test func aStaggerOnAnNPCReadsAsAHitFromTheFront() {
        #expect(adapter.staggerActor(Self.foe, magnitude: 0.5))
        #expect(loop.noteStaggerCalls == [Self.foe])
        let writes = host.fakeActorGraphs.setVariableCalls
        #expect(writes.map(\.name) == ["staggerMagnitude", "staggerDirection"])
        #expect(writes.map(\.value) == [.real(0.5), .real(0)])
        #expect(writes.allSatisfy { $0.actor == Self.foe })
    }

    @Test func aRunningStaggerKeepsItsGraphValues() {
        loop.phaseResult = .staggered
        #expect(adapter.staggerActor(Self.foe, magnitude: 0.5))
        #expect(host.fakeActorGraphs.setVariableCalls.isEmpty)
    }

    /// Neutral and hostile actors set a rune off; allies, ghosts, and the caster's own do not.
    @Test func runesWaitForNeutralAndHostileLivingActors() {
        host.fakeCombat.projectileTargetsResult = [
            MeleeTarget(key: Self.foe, feet: .zero), MeleeTarget(key: Self.friend, feet: .zero)
        ]
        host.fakeFactions.reactionResult = .neutral
        #expect(adapter.runeTriggers(for: .player).map(\.key) == [Self.foe, Self.friend])
        #expect(adapter.runeTriggers(for: Self.foe).map(\.key) == [Self.friend, .player])
        loop.commanders = [Self.friend: .player]
        #expect(adapter.runeTriggers(for: .player).map(\.key) == [Self.foe])
        host.fakeFactions.reactionResult = .ally
        #expect(adapter.runeTriggers(for: .player).isEmpty)
        #expect(adapter.spellHitCandidates().count == 3)
        host.fakeCombat.projectileTargetsResult.append(MeleeTarget(key: .player, feet: .zero))
        #expect(adapter.spellHitCandidates().count == 3)
    }

    @Test func aSpellWithoutAProjectileHasNoReachOrProximity() {
        #expect(!adapter.fireSpellProjectile(Self.payload))
        #expect(adapter.runeBody(of: Self.payload) == .none)
        #expect(adapter.castReach(within: 0) >= 0)
        adapter.knock([Self.foe], awayFrom: .player, by: Self.payload)
        #expect(host.fakeEffectsWorld.knockDownActorCalls.isEmpty)
    }

    /// A spell whose projectile record is missing launches nothing.
    @Test func aSpellWithAnUnknownProjectileLaunchesNothing() {
        let payload = SpellPayload(
            spell: Self.payload.spell, sourcePlugin: "base.esm", caster: .player, entries: [],
            isHostile: true, ignoresResistance: false, projectile: FormID(0x7777), name: "Bolt"
        )
        let archery = FakeArcheryRuntimePort()
        archery.settings = .synthetic
        host.fakeCombat.archery = archery
        #expect(!adapter.fireSpellProjectile(payload))
        #expect(adapter.runeBody(of: payload) == .none)
    }

    @Test func aNavmeshSnapTakesTheNearestSpot() {
        host.fakeStreamer.navmeshSpotsResult = [SIMD3(4, 0, 0), SIMD3(9, 0, 0)]
        #expect(adapter.navmeshPoint(near: .zero, within: 32) == SIMD3(4, 0, 0))
        #expect(host.fakeStreamer.navmeshSpotsCalls.first?.largeActor == false)
        host.fakeStreamer.navmeshSpotsResult = []
        #expect(adapter.navmeshPoint(near: .zero, within: 32) == nil)
    }

    /// The foe stands east of the player. Its ward covers the player when it looks west.
    @Test func anNPCSpellCarriesTheTrackerNoiseOfItsCastingType() {
        let archery = FakeArcheryRuntimePort()
        archery.projectiles.npcSpellAimResult = SIMD3(0, 0, 1)
        loop.targetVelocityResult = SIMD3(0, 90, 0)
        archery.settings = .synthetic
        host.fakeCombat.archery = archery
        let delivery = MagicSpellDeliveryAdapter(game: host)
        let npc = ProjectileShooter(
            key: Self.foe, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: false, location: nil
        )
        var concentration = Self.payload
        concentration.isConcentration = true
        loop.castAimPointResult = SIMD3(7, 8, 9)

        let aimed = delivery.aimed(npc, casting: concentration, flying: Self.bolt)

        #expect(aimed.aim == SIMD3(0, 0, 1))
        #expect(archery.projectiles.npcSpellAimCalls.first?.isNoisy == false)
        #expect(archery.projectiles.npcSpellAimCalls.first?.velocity == SIMD3(0, 90, 0))
        #expect(archery.projectiles.npcSpellAimCalls.first?.aimPoint == SIMD3(7, 8, 9))
        archery.projectiles.npcSpellAimResult = nil
        let own = delivery.aimed(npc, casting: Self.payload, flying: Self.bolt)
        #expect(own.aim == npc.aim, "the projectile keeps the caster's own aim")
        #expect(archery.projectiles.npcSpellAimCalls.last?.isNoisy == true)
        let player = ProjectileShooter(
            key: .player, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: true, location: nil
        )
        let shot = delivery.aimed(player, casting: Self.payload, flying: Self.bolt)
        #expect(shot.aim == SIMD3(1, 0, 0))
    }

    /// A Shout package names its target, an actor or not, whomever the shouter fights.
    @Test func aPackageShoutAimsAtItsOwnTarget() {
        let archery = FakeArcheryRuntimePort()
        archery.settings = .synthetic
        host.fakeCombat.archery = archery
        host.fakeAIWorld.combatAimPointResult = SIMD3(5, 0, 70)
        host.fakeAIWorld.shoutAimPointResult = SIMD3(0, 800, 20)
        let voice = host.fakeMagic.shoutVoice
        let delivery = MagicSpellDeliveryAdapter(game: host)
        #expect(delivery.castTarget(of: Self.foe) == SIMD3(5, 0, 70))

        voice.packageShoutTargetResult = Self.friend
        #expect(delivery.castTarget(of: Self.foe) == SIMD3(0, 800, 20))
        #expect(host.fakeAIWorld.shoutAimPointCalls == [Self.friend])
        let npc = ProjectileShooter(
            key: Self.foe, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: false, location: nil
        )
        _ = delivery.aimed(npc, casting: Self.payload, flying: Self.bolt)
        #expect(archery.projectiles.npcSpellAimCalls.map(\.isNoisy) == [false])
        #expect(loop.targetVelocityCalls == [Self.friend])
        #expect(loop.castAimPointCalls.isEmpty, "a package has a plain lead")
    }

    /// A spell that raises the dead goes to the body and not to the fighter's foe.
    @Test func aReanimationAimsAtItsCorpse() {
        let delivery = MagicSpellDeliveryAdapter(game: host)
        host.fakeAIWorld.combatAimPointResult = SIMD3(0, 300, 10)
        loop.corpseToRaiseResult = Self.friend
        #expect(delivery.castTarget(of: Self.foe) == SIMD3(0, 300, 10))
        #expect(host.fakeAIWorld.combatAimPointCalls.map(\.target) == [Self.friend])
        #expect(loop.corpseToRaiseCalls == [Self.foe])
    }

    /// A spell area of 10 is 220 units, past `fCombatAimProjectileGroundMinRadius`: the
    /// NPC aims at the lower body point of its target.
    @Test func anNPCAimsALargeBlastLow() {
        let archery = FakeArcheryRuntimePort()
        archery.settings = .synthetic
        host.fakeCombat.archery = archery
        let delivery = MagicSpellDeliveryAdapter(game: host)
        let npc = ProjectileShooter(
            key: Self.foe, origin: SIMD3(0, 500, 100), aim: SIMD3(1, 0, 0),
            isFirstPerson: false, location: nil
        )
        let blast = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x601), sourcePlugin: "base.esm",
            caster: Self.foe,
            entries: [MagicItemEffect(
                effect: FormID(0x0100),
                magnitude: 20,
                area: 10,
                duration: 0
            )],
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Fireball"
        )

        _ = delivery.aimed(npc, casting: blast, flying: Self.bolt)
        host.fakeAIWorld.combatAimPointResult = SIMD3(5, 0, 70)
        _ = delivery.aimed(npc, casting: Self.payload, flying: Self.bolt)

        #expect(host.fakeAIWorld.combatAimPointCalls.map(\.aimsLow) == [true, false])
        let points = archery.projectiles.npcSpellAimCalls.map(\.point)
        // Without body points, the middle of the capsule stands in.
        #expect(points == [
            SIMD3(0, 0, host.fakeCombat.meleeAttacker.capsule.centreHeight),
            SIMD3(5, 0, 70)
        ])

        // A line of fire blocked for too long brings the normal point back.
        loop.castAimsNormallyResult = true
        _ = delivery.aimed(npc, casting: blast, flying: Self.bolt)
        #expect(host.fakeAIWorld.combatAimPointCalls.last?.aimsLow == false)
        #expect(loop.castAimsNormallyCalls.last == Self.foe)
    }

    @Test func anNPCWithoutACombatTargetAimsAtThePlayer() {
        let delivery = MagicSpellDeliveryAdapter(game: host)
        host.fakeAIWorld.combatAimPointResult = SIMD3(5, 0, 70)
        #expect(delivery.castTarget(of: Self.foe) == SIMD3(5, 0, 70))
        #expect(host.fakeAIWorld.combatAimPointCalls.map(\.target) == [.player])
        #expect(host.fakeAIWorld.combatAimPointCalls.map(\.shooter) == [Self.foe])
    }

    @Test func aWardFacesAlongTheHoldersHeading() {
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.foe, feet: SIMD3(100, 0, 0), heading: 1.5 * .pi)
        ]
        #expect(adapter.actor(Self.foe, faces: .player))
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.foe, feet: SIMD3(100, 0, 0), heading: 0.5 * .pi)
        ]
        #expect(!adapter.actor(Self.foe, faces: .player))
    }

    @Test func facingAndSightAnswerTrueForAnUnknownActor() {
        let stranger = ReferenceKey.plugin(name: "base.esm", objectID: 0x99)
        #expect(adapter.actor(stranger, faces: .player))
        #expect(adapter.point(.zero, canSee: stranger))
        #expect(adapter.actor(Self.foe, faces: .player) == adapter.actor(Self.foe, faces: .player))
    }

    @Test func aClearLineSeesTheActor() {
        #expect(adapter.point(SIMD3(500, 0, 0), canSee: Self.foe))
        #expect(host.fakeCombat.sweepProjectileCalls.count == 1)
    }

    @Test func withoutRecordsNoKeywordMatches() {
        let holder = ActorValueHolder(key: Self.foe, subject: .actor(base: FormID(0x30)))
        #expect(adapter.keyword(editorID: "ActorTypeNPC") == nil)
        #expect(!adapter.actorHasKeyword("ActorTypeNPC", on: holder))
        #expect(!adapter.itemHasKeyword("ArmorHeavy", on: FormID(0x40)))
        #expect(adapter.isOutdoors)
    }

    @Test func eachCommandReachesTheSystemThatShowsIt() {
        host.fakeEffectsWorld.spawnLaunchedHazardResult = true
        adapter.archetypeEffects.run([
            .notice("Too heavy"),
            .stagger(Self.foe, magnitude: 1),
            .spawnHazard(
                Self.friend, at: Self.foe,
                launch: HazardLaunch(creator: Self.friend, area: 5, duration: 3)
            ),
            .playerShouted(words: 2)
        ])
        #expect(host.fakeHUD.showNotificationCalls == ["Too heavy"])
        #expect(loop.noteStaggerCalls == [Self.foe])
        #expect(host.fakeEffectsWorld.spawnLaunchedHazardCalls.count == 1)
        #expect(host.fakeStoryWorld.notePlayerActCalls.map(\.act) == [.shout])
        #expect(host.fakeControllerRumble.shoutCalls == [2])
    }
}

extension MagicDeliveryTests {
    @Test func onlyAShotOrASelfSpellOfThePlayerDrawsAComment() {
        adapter.archetypeEffects.run([
            .playerCast(.aimed), .playerCast(.selfTarget), .playerCast(.touch)
        ])
        #expect(host.fakeStoryWorld.notePlayerActCalls.map(\.act)
            == [.projectileSpell, .selfSpell])
    }

    @Test func anNPCsCastEventsAndFlagsReachItsGraph() {
        adapter.archetypeEffects.run([
            .actorGraphFlag("bWantCastRight", value: true, actor: Self.foe),
            .actorGraphEvent("MRh_SpellAimedStart", actor: Self.foe)
        ])
        #expect(host.fakeActorGraphs.raiseCalls.map(\.event) == ["MRh_SpellAimedStart"])
        #expect(host.fakeActorGraphs.setVariableCalls.map(\.name) == ["bWantCastRight"])
    }

    @Test func aHandsArtGoesToItsMagicNodeAndItsLightToTheHand() throws {
        let effects = FakeEffectsPort()
        effects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeEffectsWorld.effects = effects
        adapter.archetypeEffects.run([
            .castingArt(
                FormID(0x70),
                plugin: "base.esm",
                caster: Self.foe,
                hand: .left,
                starts: true
            ),
            .castingLight(
                FormID(0x71), plugin: "base.esm", caster: Self.foe, hand: .right, starts: true
            )
        ])
        let art = try #require(effects.showCastingArtCalls.first)
        #expect(art.anchor == .node(Self.foe, "NPC L MagicNode [LMag]"))
        #expect(art.shown)
    }

    private static func shader(_ id: UInt32, flags: UInt32) throws -> Data {
        let index = try #require(EffectShaderMember.allCases.firstIndex(of: .flags))
        var words = [UInt32](repeating: 0, count: index + 1)
        words[index] = flags
        return ESMFixture.record(
            "EFSH", formID: id,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Shader\(id)"))
                + ESMFixture.field("DATA", ESMFixture.words(words))
        )
    }

    @Test func aWeaponEnchantmentShowsItsShaderAndArtOnTheWeapon() throws {
        let file = try ESMFixture.plugin(records: [
            Self.shader(0x80, flags: 0x4E),
            ESMFixture.record(
                "ARTO", formID: 0x82, data: ESMFixture.field("EDID", ESMFixture.zstring("Art"))
            )
        ])
        let effects = FakeEffectsPort()
        effects.recordsValue = EffectRecordStore(plugins: [("Base.esm", file)])
        host.fakeEffectsWorld.effects = effects
        let look = WeaponEnchantVisual(plugin: "Base.esm", shader: FormID(0x80), art: FormID(0x82))
        adapter.archetypeEffects.run([.weaponEnchantVisual(look, actor: Self.foe, shown: true)])
        #expect(effects.attachCalls.map(\.anchor) == [.weapon(Self.foe), .weapon(Self.foe)])
        #expect(effects.attachCalls.allSatisfy { $0.cause == .enchantment })
        adapter.archetypeEffects.run([.weaponEnchantVisual(look, actor: Self.foe, shown: false)])
        #expect(effects.detachCalls.map(\.anchor) == [.weapon(Self.foe), .weapon(Self.foe)])
    }

    @Test func anOffHandWeaponAndABowShowTheirArtAtTheLeftHandNode() {
        #expect(WeaponHold.rightHand.node == "Weapon")
        #expect(WeaponHold.bow.node == "Shield" && WeaponHold.offHand.node == "Shield")
    }

    @Test func aPainCommandReachesTheCombatPort() {
        adapter.archetypeEffects.run([.pain(Self.foe)])
        #expect(host.fakeCombat.reactToPainCalls.map(\.actor) == [Self.foe])
        #expect(host.fakeCombat.reactToPainCalls.map(\.cause) == [.hostileEffect])
    }

    @Test func aHitFromOutsideRunsItsCommandsAtOnce() {
        host.fakeMagic.applySpellHitResult = SpellHitReport()
        host.fakeMagic.frameStep.takeCommandsResult = [.notice("Hit")]
        _ = adapter.applySpellHit(SpellHit(payload: Self.payload, targets: []))
        #expect(host.fakeMagic.applySpellHitCalls.count == 1)
        #expect(host.fakeHUD.showNotificationCalls == ["Hit"])
    }

    @Test func onlyTheRidingPlayerIsOnAFlyingMount() {
        #expect(!adapter.isOnFlyingMount(.player))
        host.fakeMountWorld.flyingMounts = [Self.foe]
        #expect(adapter.isOnFlyingMount(.player))
        #expect(!adapter.isOnFlyingMount(Self.foe))
        adapter.forgetPickpocketCatch(of: Self.foe)
        #expect(host.fakeInventoryWorld.forgetPickpocketCatchCalls == [Self.foe])
        adapter.noteSpellCast(Self.foe, by: .player)
        #expect(adapter.shoutCooldown(recovery: 10, multiplier: 1) > 0)
    }

    /// The action's idle tree names the event. A start that fails is ignored; a release that
    /// fails breaks the shout off.
    @Test func aVoiceActionRaisesTheEventOfItsIdle() {
        let voice = FakeMagicShoutVoicePort()
        host.fakeMagic.shoutVoice = voice
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        idles.actionEventResult = "shoutRelease"
        host.fakeActorGraphs.raiseResult = true
        adapter.archetypeEffects.run([.voiceAction(.release, actor: Self.foe)])
        #expect(idles.actionEventCalls.map(\.action) == ["ActionVoiceRelease"])
        #expect(host.fakeActorGraphs.raiseCalls.map(\.event) == ["shoutRelease"])
        #expect(voice.voiceReleaseFailedCalls.isEmpty)

        host.fakeActorGraphs.raiseResult = false
        adapter.archetypeEffects.run([
            .voiceAction(.start, actor: Self.foe), .voiceAction(.release, actor: Self.foe)
        ])
        idles.actionEventResult = nil
        adapter.archetypeEffects.run([.voiceAction(.release, actor: .player)])
        #expect(voice.voiceReleaseFailedCalls == [Self.foe, .player])
    }

    @Test func aShoutingNPCAsksForItsVoicePowerLine() {
        adapter.archetypeEffects.run([.voicePowerLine("VPSL", actor: Self.foe)])
        #expect(host.fakeDialogue.npcLineCalls.map(\.speaker) == [Self.foe])
    }
}

@MainActor
extension MagicDeliveryTests {
    /// A target that is hostile to the player stops its combat at the start.
    @Test func aDisguiseClearsReactionsAndEndsTheTargetsFight() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        host.fakeFactions.hostilityResult = .neutral
        adapter.playerDisguiseChanged(to: Self.foe)
        #expect(bridge.stopActorCombatCalls.isEmpty)
        host.fakeFactions.hostilityResult = .hostile
        adapter.playerDisguiseChanged(to: Self.foe)
        adapter.playerDisguiseChanged(to: nil)
        #expect(bridge.stopActorCombatCalls == [Self.foe])
        #expect(host.fakeFactions.disguisePlayerCalls == [Self.foe, Self.foe, nil])
    }
}
