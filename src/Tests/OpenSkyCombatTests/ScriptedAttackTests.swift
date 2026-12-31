// The attacks a UseWeapon package makes outside a fight
// (docs/skyrim/ai/use-weapon-procedure.md).

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ScriptedAttackTests {
    private static let archer = CombatLoopFixture.opponent
    private static let victim = CombatLoopFixture.second
    private static let victimFeet = SIMD3<Float>(160, 0, 0)

    private let runtime: CombatLoopRuntime
    private let world: FakeCombatWorld

    init() {
        (runtime, world) = CombatLoopFixture.session()
        world.actors.append(CombatActorObservation(
            key: Self.victim, feet: Self.victimFeet, name: "Victim"
        ))
        world.graphActors = [Self.archer]
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 60
        var power = data
        power.flags = .powerAttack
        world.raceAttacks[Self.archer] = [
            RaceAttack(properties: data, event: "attackStart"),
            RaceAttack(properties: power, event: "powerStart")
        ]
        world.clippedAttackEvents[Self.archer] = ["attackstart"]
    }

    private func use(_ options: WeaponUseOptions = []) -> WeaponUse {
        WeaponUse(target: Self.victim, aim: Self.victimFeet, options: options)
    }

    /// Asks once and runs `seconds`.
    @discardableResult
    private func ask(_ use: WeaponUse, seconds: Float = 0.05) -> WeaponUseProgress {
        let progress = runtime.useWeapon(use, by: Self.archer)
        CombatLoopFixture.run(runtime, seconds: seconds)
        return progress
    }

    private var events: [String] {
        world.actorEvents.filter { $0.key == Self.archer }.map(\.name)
    }

    @Test func aSwingCountsAtItsHitFrameAndItsUserStartsNoFight() {
        ask(use(), seconds: 2)
        #expect(runtime.drawState(of: Self.archer) == .drawn)
        #expect(events.last == "attackStart")
        #expect(Set(world.turnKinds[Self.archer] ?? []) == [.aimedWeapon])
        #expect(world.damage[Self.victim] == nil)
        runtime.hearGraphEvent(CombatGraphNames.preHitFrame, from: Self.archer)
        #expect(world.notedGrips == [Self.archer])
        runtime.hearGraphEvent(CombatGraphNames.hitFrame, from: Self.archer)
        #expect(world.damage[Self.victim] == 12)
        let swings = events.count
        #expect(ask(use()) == .counted)
        #expect(events.count == swings, "the next swing waits until it is asked for")
        #expect(ask(use()) == .goesOn)
        #expect(events.count == swings + 1)
        #expect(runtime.behaviors[Self.archer] == nil)
        runtime.endWeaponUse(by: Self.archer)
        #expect(events.last == CombatGraphNames.attackStop)
        CombatLoopFixture.run(runtime, seconds: 0.05)
        #expect(runtime.drawState(of: Self.archer) != .drawn)
    }

    @Test func aRefusedOrLostSwingIsMadeAgain() {
        world.graphActors = []
        ask(use(), seconds: 2)
        let refused = events.filter { $0 == "attackStart" }.count
        #expect(refused > 1)
        world.graphActors = [Self.archer]
        ask(use(), seconds: 9)
        #expect(events.filter { $0 == "attackStart" }.count == refused + 1)
        ask(use(), seconds: 2)
        #expect(events.filter { $0 == "attackStart" }.count == refused + 2)
        #expect(ask(use()) == .goesOn, "a swing without its hit does not count")
        runtime.hearGraphEvent(CombatGraphNames.attackStop, from: Self.archer)
        #expect(ask(use()) == .counted)
    }

    @Test func theSwitchesChangeTheBlow() {
        world.actors[1] = CombatActorObservation(
            key: Self.victim, feet: SIMD3(5000, 0, 0), name: "Victim"
        )
        let far = WeaponUse(target: Self.victim, aim: SIMD3(5000, 0, 0))
        ask(far, seconds: 2)
        runtime.hearGraphEvent(CombatGraphNames.hitFrame, from: Self.archer)
        #expect(world.damage[Self.victim] == nil, "the sword swings at the air")
        var sure = far
        sure.options = [.alwaysHits, .startsNoFight]
        ask(sure)
        ask(sure)
        runtime.hearGraphEvent(CombatGraphNames.hitFrame, from: Self.archer)
        #expect(world.damage[Self.victim] == 12)
        sure.options = [.alwaysHits, .dealsNoDamage]
        ask(sure)
        ask(sure)
        runtime.hearGraphEvent(CombatGraphNames.hitFrame, from: Self.archer)
        #expect(world.damage[Self.victim] == 12)
    }

    @Test func aMeleeAttackerThatOnlyAimsOrHasNoPowerAttackNeverSwings() {
        ask(use(.aimsOnly), seconds: 2)
        ask(use(.powerAttacksOnly), seconds: 1)
        #expect(!events.contains("attackStart"))
        world.clippedAttackEvents[Self.archer] = ["attackstart", "powerstart"]
        ask(use(.powerAttacksOnly))
        #expect(events.last == "powerStart")
    }

    /// No power attack has clips here, so the idle tree is asked. Its event starts only as an
    /// entry of the race's list, and with stamina.
    @Test func theIdleTreesPowerAttackIsAnEntryOfTheRace() {
        world.genericPowerAttack = "unlisted"
        ask(use(.powerAttacksOnly), seconds: 2)
        #expect(!events.contains("unlisted"))
        world.genericPowerAttack = "PowerStart"
        world.staminas[Self.archer] = 0
        ask(use(.powerAttacksOnly))
        #expect(!events.contains("PowerStart"))
        world.staminas[Self.archer] = 10
        ask(use(.powerAttacksOnly))
        #expect(events.last == "PowerStart")
        #expect(runtime.swings.pickedAttacks[Self.archer]?.isPowerAttack == true)
    }

    /// The list has a power attack, but the target stands outside its angle.
    @Test func aPowerAttackOutsideItsAngleStartsNothing() {
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.flags = .powerAttack
        data.attackAngle = 180
        data.strikeAngle = 10
        world.raceAttacks[Self.archer] = [RaceAttack(properties: data, event: "powerStart")]
        world.clippedAttackEvents[Self.archer] = ["powerstart"]
        world.genericPowerAttack = "powerStart"
        ask(use(.powerAttacksOnly), seconds: 2)
        #expect(!events.contains("powerStart"))
    }

    /// The body has no swing for a staff, so the actor holds it ready and nothing leaves.
    @Test func aStaffIsAimedAndNeverCasts() {
        world.weapons[Self.archer] = MeleeWeaponProfile(damage: 0, reach: 1, handType: .staff)
        world.clippedAttackEvents[Self.archer] = []
        #expect(ask(use(), seconds: 12) == .goesOn)
        #expect(ask(use()) == .goesOn)
        #expect(runtime.drawState(of: Self.archer) == .drawn)
        #expect(!events.contains("attackStart"))
        #expect(world.magic.begins.isEmpty)
    }

    @Test func anArrowLeavesAfterTwoSecondsOfFullDraw() {
        world.weapons[Self.archer] = MeleeWeaponProfile(damage: 9, reach: 1, handType: .bow)
        ask(use(), seconds: 2)
        #expect(!events.contains(ArcheryGraphNames.bowAttackStart), "it carries no arrow")
        world.aimPoints[Self.archer] = Self.victimFeet
        ask(use(.aimsOnly))
        #expect(events.last == ArcheryGraphNames.bowAttackStart)
        runtime.hearGraphEvent(ArcheryGraphNames.bowDrawn, from: Self.archer)
        ask(use(.aimsOnly), seconds: 12)
        #expect(events.last == ArcheryGraphNames.bowAttackStart)
        ask(use(.alwaysHits))
        #expect(events.last == ArcheryGraphNames.attackRelease)
        #expect(world.arrowShots.isEmpty)
        runtime.hearGraphEvent(ArcheryGraphNames.arrowRelease, from: Self.archer)
        #expect(world.arrowShots.map(\.target.key) == [Self.victim])
        #expect(world.arrowShots.first?.options == .alwaysHits)
        #expect(world.arrowShots.first?.aim == nil)
        #expect(ask(use()) == .counted)
    }

    /// The bow is in the hand before the equip clip ends, and that clip refuses the draw.
    @Test func aRefusedDrawIsAskedForAgain() {
        world.weapons[Self.archer] = MeleeWeaponProfile(damage: 9, reach: 1, handType: .bow)
        world.aimPoints[Self.archer] = Self.victimFeet
        world.tookEvents[ArcheryGraphNames.bowAttackStart] = false
        ask(use(), seconds: 1)
        let refused = events.filter { $0 == ArcheryGraphNames.bowAttackStart }.count
        #expect(refused > 1)
        world.tookEvents[ArcheryGraphNames.bowAttackStart] = true
        ask(use(), seconds: 1)
        #expect(events.filter { $0 == ArcheryGraphNames.bowAttackStart }.count <= refused + 1)
        runtime.hearGraphEvent(ArcheryGraphNames.bowDrawn, from: Self.archer)
        ask(use(), seconds: 2.1)
        #expect(events.last == ArcheryGraphNames.attackRelease)
    }

    @Test func anArrowAtAThingIsAimedAtItsPoint() {
        let point = SIMD3<Float>(300, 0, 40)
        world.weapons[Self.archer] = MeleeWeaponProfile(damage: 9, reach: 1, handType: .bow)
        world.aimPoints[Self.archer] = point
        let dummy = WeaponUse(target: ReferenceKey.generated(9), aim: point)
        ask(dummy, seconds: 1)
        runtime.hearGraphEvent(ArcheryGraphNames.bowDrawn, from: Self.archer)
        ask(dummy, seconds: 2.1)
        runtime.hearGraphEvent(ArcheryGraphNames.arrowRelease, from: Self.archer)
        #expect(world.arrowShots.map(\.aim) == [point])
    }

    @Test func anActorInTheWayHoldsTheAttack() {
        // Nearer than the target and almost in the line of the aim.
        #expect(ScriptedAttack.isBlocked(targetDistance: 900, others: [(600, 0.1)]))
        #expect(!ScriptedAttack.isBlocked(targetDistance: 900, others: [(600, 0.5)]))
        #expect(!ScriptedAttack.isBlocked(targetDistance: 500, others: [(600, 0.1)]))
        // Beside the attacker.
        #expect(ScriptedAttack.isBlocked(targetDistance: 900, others: [(200, 1.5)]))
        #expect(!ScriptedAttack.isBlocked(targetDistance: 900, others: [(200, 1.7)]))

        world.player = MeleeAttacker(key: .player, feet: SIMD3(100, 0, 0), facing: 0)
        ask(use(.holdsWhenBlocked), seconds: 2)
        #expect(!events.contains("attackStart"))
        world.player = MeleeAttacker(key: .player, feet: SIMD3(-900, 0, 0), facing: 0)
        ask(use(.holdsWhenBlocked))
        #expect(events.last == "attackStart")
    }
}
