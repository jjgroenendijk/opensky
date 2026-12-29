// Each hand's attack loop: a styled NPC with a weapon in each hand rolls per hand, a
// left-hand roll swings the left hand, and a dual-wield pick swings both.
// Rules: docs/skyrim/combat/blocking.md ("Loops that run together").

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyPhysics
import Testing

@MainActor
struct NPCHandLoopTests {
    private static let opponent = CombatLoopFixture.opponent

    private static func attack(
        _ event: String, _ flags: RaceAttack.Flags = [], chance: Float = 1
    ) -> RaceAttack {
        var data = RaceAttack.Properties()
        data.flags = flags
        data.attackChance = chance
        data.strikeAngle = 180
        return RaceAttack(properties: data, event: event)
    }

    /// Every attack roll passes, and nothing blocks.
    private static var certain: CombatBehaviorSettings {
        var settings = CombatBehaviorFixture.unblocking
        settings.attackChance = 1
        settings.movesByStyle = true
        return settings
    }

    @Test func eachHandRollsAndTheFirstToPassAttacks() {
        var settings = CombatBehaviorFixture.unblocking.tuned(by: .neutral)
        settings.blockLoop = nil
        settings.attackChance = 0.4
        var machine = CombatBehaviorFixture.machine(settings: settings)
        var inputs = CombatBehaviorFixture.inputs()
        inputs.holdsWeapon = true
        inputs.holdsLeftWeapon = true
        inputs.weaponOut = true
        var hands: [MeleeStrikeHand?] = []
        for step in CombatBehaviorFixture.run(&machine, seconds: 30, inputs: inputs)
            where step.startedAttack
        {
            hands.append(step.attackHand)
        }
        #expect(hands.contains(.right))
        #expect(hands.contains(.left))
        #expect(!hands.contains(nil))
        inputs.holdsLeftWeapon = false
        var single = CombatBehaviorFixture.machine(settings: settings)
        let steps = CombatBehaviorFixture.run(&single, seconds: 10, inputs: inputs)
        #expect(steps.filter(\.startedAttack).allSatisfy { $0.attackHand == nil })
    }

    /// Both hands pass every roll, so the first of the race's slots starts each attack.
    @Test func theRaceSlotOrderSaysWhichHandRollsFirst() {
        for leftFirst in [false, true] {
            var machine = CombatBehaviorFixture.machine(settings: Self.certain)
            var inputs = CombatBehaviorFixture.inputs()
            inputs.holdsWeapon = true
            inputs.holdsLeftWeapon = true
            inputs.leftHandFirst = leftFirst
            let steps = CombatBehaviorFixture.run(&machine, seconds: 5, inputs: inputs)
            let hands = steps.filter(\.startedAttack).map(\.attackHand)
            #expect(!hands.isEmpty)
            #expect(hands.allSatisfy { $0 == (leftFirst ? .left : .right) })
        }
    }

    /// The hand whose pick found nothing waits, and the other one rolls in the next step.
    @Test func aCancelledAttackHoldsOnlyItsOwnHand() {
        var machine = CombatBehaviorFixture.machine(settings: Self.certain)
        var inputs = CombatBehaviorFixture.inputs()
        inputs.holdsWeapon = true
        inputs.holdsLeftWeapon = true
        CombatBehaviorFixture.run(&machine, until: { $0.phase == .windup }, inputs: inputs)
        #expect(machine.attackHand == .right)
        machine.cancelAttack()
        #expect(machine.handRolls.right > 0.2)
        let next = machine.step(seconds: CombatBehaviorFixture.step, inputs: inputs)
        #expect(next.startedAttack)
        #expect(next.attackHand == .left)
    }

    /// The graph takes no dual-wield attack, so the pick draws the plain one.
    @Test func anAttackTheGraphRefusesIsDrawnAgain() {
        let (runtime, world) = CombatLoopFixture.session()
        let sword = MeleeWeaponProfile(damage: 12, reach: 1, handType: .sword)
        world.weapons[Self.opponent] = sword
        world.leftWeapons[Self.opponent] = sword
        world.styles[Self.opponent] = .neutral
        world.graphActors.insert(Self.opponent)
        world.tookEvents["attackStartDualWield"] = false
        world.raceAttacks[Self.opponent] = [
            Self.attack("attackStartDualWield"), Self.attack("attackStart", chance: 0.1)
        ]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 20)
        #expect(world.raised.contains("attackStartDualWield"))
        #expect(world.raised.contains("attackStart"))
        let events = Set(runtime.attackUses[Self.opponent, default: [:]].keys)
        #expect(events == ["attackstart"])
    }

    /// A shield blocks beside anything; without one only a one-handed weapon but a dagger
    /// does, beside an empty left hand.
    @Test func whatTheHandsHoldSaysWhoMayBlock() throws {
        let (runtime, world) = CombatLoopFixture.session()
        let reads = CombatLoopRuntime.BehaviorInputReads(owner: runtime)
        let actor = try #require(world.combatActor(key: Self.opponent))
        let target = MeleeTarget(
            key: .player, feet: world.combatPlayer.feet, capsule: world.combatPlayer.capsule
        )
        func blocks(_ hand: CombatHandType, shield: Bool = false, torch: Bool = false) -> Bool {
            world.weapons[Self.opponent] = MeleeWeaponProfile(damage: 9, reach: 1, handType: hand)
            world.shieldless = shield ? [] : [Self.opponent]
            world.torchBearers = torch ? [Self.opponent] : []
            var inputs = CombatBehaviorFixture.inputs()
            reads.fillBlockInputs(&inputs, of: (actor, target), world: world)
            return inputs.canBlock
        }
        #expect(blocks(.sword, shield: true))
        #expect(blocks(.handToHand, shield: true))
        #expect(blocks(.sword))
        #expect(blocks(.mace))
        for hand in [CombatHandType.dagger, .handToHand, .greatsword, .battleaxe, .bow, .staff] {
            #expect(!blocks(hand), "\(hand)")
        }
        #expect(!blocks(.sword, torch: true))
        world.leftWeapons[Self.opponent] = MeleeWeaponProfile(
            damage: 9, reach: 1, handType: .dagger
        )
        #expect(!blocks(.sword))
    }

    @Test func aDualWieldAttackNeedsAWeaponInEachHand() {
        let entries = [Self.attack("attackStartDualWield"), Self.attack("attackStart")]
        var situation = NPCAttackSituation()
        #expect(NPCAttackPick.candidates(entries, situation: situation).map(\.attack.event)
            == ["attackStart"])
        situation.holdsTwoWeapons = true
        #expect(NPCAttackPick.candidates(entries, situation: situation).count == 2)
        var strikes = NPCStrikes()
        strikes.start(dual: true, hand: .left)
        #expect(strikes.hand == .left)
        strikes.swingBoth()
        #expect(strikes.hand == .dual)
        strikes.start(dual: false, hand: .left)
        #expect(strikes.hand == .left, "a weapon beside a spell swings alone")
    }

    /// A styled dual-wielder whose only attacks are a left-hand one and a dual-wield one.
    @Test func aStyledDualWielderSwingsItsLeftHandAndBoth() {
        let (runtime, world) = CombatLoopFixture.session()
        let sword = MeleeWeaponProfile(damage: 12, reach: 1, handType: .sword)
        world.weapons[Self.opponent] = sword
        world.leftWeapons[Self.opponent] = sword
        world.styles[Self.opponent] = .neutral
        world.raceAttacks[Self.opponent] = [
            Self.attack("attackStartLeftHand", .leftHand), Self.attack("attackStartDualWield")
        ]
        CombatLoopFixture.engage(runtime, world)
        CombatLoopFixture.run(runtime, seconds: 20)
        #expect(world.clips.contains { $0.clip == .leftAttack })
        let events = Set(runtime.attackUses[Self.opponent, default: [:]].keys)
        #expect(events.contains("attackstartlefthand"))
        #expect(events.contains("attackstartdualwield"))
    }
}
