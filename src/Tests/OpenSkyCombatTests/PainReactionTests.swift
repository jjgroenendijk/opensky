// The pain reaction waits `fPainDelay` per actor, and damaging water costs health only to
// an actor wet to 1 % of its height.

import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct PainReactionTests {
    @Test func eachActorWaitsThePainDelay() {
        var waits = PainWaits()
        let npc = ReferenceKey.generated(4)
        let first = waits.react(.player, delay: 1.5)
        let again = waits.react(.player, delay: 1.5)
        let other = waits.react(npc, delay: 1.5)
        #expect(first && !again)
        #expect(other, "another actor has its own wait")
        waits.advance(by: 1.4)
        let early = waits.react(.player, delay: 1.5)
        waits.advance(by: 0.2)
        let late = waits.react(.player, delay: 1.5)
        #expect(!early && late)
    }

    /// docs/skyrim/rendering/image-space.md#blur-effects: matched on its first 15 characters.
    @Test func aHitShaderKeyMatchesItsFirstFifteenCharactersInAnyCase() {
        #expect(HitShaderKey.matches("Enum: HitShader"))
        #expect(HitShaderKey.matches("ENUM: hitshaderX"))
        #expect(!HitShaderKey.matches("Enum: HitShade"))
        #expect(!HitShaderKey.matches("Sound: HitShader"))
    }

    @Test func aHitShaderKeyIsStrongerNearerThePlayer() throws {
        var settings = PainSettings.vanilla
        let near = try #require(HitShaderKey.strength(distance: 1000, settings: settings))
        #expect(abs(near - 4.02) < 1e-4)
        #expect(HitShaderKey.strength(distance: 0, settings: settings) == 5)
        #expect(HitShaderKey.strength(distance: 5000, settings: settings) == 0.1)
        #expect(HitShaderKey.strength(distance: 5001, settings: settings) == nil)
        settings.hitShaderMaxDistance = 0
        #expect(HitShaderKey.strength(distance: 0, settings: settings) == nil)
    }

    @Test func drowningSpeaksNoHitLine() {
        #expect(!PainCause.drowning.speaksHitLine)
        #expect(PainCause.damagingWater.speaksHitLine)
    }

    /// Water with damage 20 costs 20 health a second before the difficulty scale.
    @Test func damagingWaterCostsItsDamageEachSecond() {
        #expect(DamagingWater.loss(
            wetness: (10, 128), damagePerSecond: 20, seconds: 0.5, walksOnWater: false
        ) == 10)
    }

    @Test func waterSparesGodModeGhostsAndInvulnerableNPCsButNotInAKillMove() {
        func spares(
            player: Bool, god: Bool = false, invulnerable: Bool = false, ghost: Bool = false,
            killMove: Bool = false
        ) -> Bool {
            DamagingWater.spares(DamagingWater.Actor(
                isPlayer: player, godMode: god, invulnerable: invulnerable, ghost: ghost,
                inKillMove: killMove
            ))
        }
        #expect(spares(player: true, god: true) && spares(player: true, ghost: true))
        #expect(!spares(player: true, invulnerable: true), "the player's base flag is not read")
        #expect(spares(player: false, invulnerable: true) && spares(player: false, ghost: true))
        #expect(!spares(player: false, god: true), "god mode is the player's only")
        #expect(!spares(player: true, god: true, killMove: true))
        #expect(!spares(player: false))
    }

    @Test func aDryOrWaterWalkingActorLosesNothing() {
        #expect(DamagingWater.loss(
            wetness: (1, 128), damagePerSecond: 20, seconds: 1, walksOnWater: false
        ) == 0)
        #expect(DamagingWater.loss(
            wetness: (50, 128), damagePerSecond: 20, seconds: 1, walksOnWater: true
        ) == 0)
        #expect(DamagingWater.loss(
            wetness: (50, 128), damagePerSecond: 0, seconds: 1, walksOnWater: false
        ) == 0)
    }
}

@MainActor
struct PainCoordinatorTests {
    private static let npc = ReferenceKey.generated(7)

    @Test func aReactionQueuesItsCommandAndKeepsTheLastOnes() {
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: Self.npc, feet: .zero)]
        let combat = CombatCoordinator(world: world, data: nil)
        #expect(combat.reactToPain(.player, cause: .drowning))
        #expect(!combat.reactToPain(.player, cause: .drowning), "within fPainDelay")
        #expect(combat.reactToPain(Self.npc, cause: .hardLanding))
        #expect(combat.painReactions.map(\.actor) == [.player, Self.npc])
        #expect(combat.painSettings.hitShaderMaxDistance == 5000)
        let commands = combat.takeCommands()
        #expect(commands.count == 2)
        #expect(commands.first == .painReaction(PainReaction(
            actor: .player, cause: .drowning, settings: PainSettings.vanilla
        )))
    }

    @Test func theSkippedActorsShowNoPain() {
        let world = FakeCoordinatorWorld()
        let combat = CombatCoordinator(world: world, data: nil)
        #expect(!combat.reactToPain(Self.npc, cause: .hostileEffect), "not at full AI detail")
        world.actors = [CombatActorObservation(key: Self.npc, feet: .zero, isDead: true)]
        #expect(!combat.reactToPain(Self.npc, cause: .hostileEffect), "dead")
        world.actors = [CombatActorObservation(key: Self.npc, feet: .zero)]
        world.painless = [Self.npc]
        #expect(!combat.reactToPain(Self.npc, cause: .hostileEffect))
        world.painless = []
        world.knockedDown = [Self.npc]
        #expect(!combat.reactToPain(Self.npc, cause: .hostileEffect), "in a knock state")
        world.knockedDown = []
        world.healths[Self.npc] = (0, 100)
        #expect(!combat.reactToPain(Self.npc, cause: .hostileEffect), "dying")
        world.healths[Self.npc] = (10, 100)
        #expect(combat.reactToPain(Self.npc, cause: .hostileEffect))
    }

    @Test func theCoordinatorAnswersWhoIsInAKillMove() {
        let world = FakeCoordinatorWorld()
        world.inKillMove = [Self.npc]
        let combat = CombatCoordinator(world: world, data: nil)
        #expect(combat.isInKillMove(Self.npc) && !combat.isInKillMove(.player))
    }

    @Test func environmentDamageSkipsZeroAndHitsEachActor() {
        let world = FakeCoordinatorWorld()
        let combat = CombatCoordinator(world: world, data: nil)
        #expect(!combat.applyEnvironmentDamage(0, to: .player))
        #expect(combat.applyEnvironmentDamage(10, to: .player))
        #expect(combat.applyEnvironmentDamage(10, to: Self.npc))
        #expect(world.damage.map(\.0) == [.player, Self.npc])
    }
}

struct PainSettingsTests {
    @Test func thePainSettingsComeFromTheGameSettings() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fPainDelay": .float(2), "fGetHitPainMult": .float(1),
            "fRumblePainStrength": .float(0.5), "fRumblePainTime": .float(0.25)
        ])
        let settings = PainSettings.resolve(store: GameSettingStore(plugins: [("P.esp", file)]))
        #expect(settings.delaySeconds == 2 && settings.flashStrength == 1)
        #expect(settings.rumbleStrength == 0.5 && settings.rumbleSeconds == 0.25)
    }
}
