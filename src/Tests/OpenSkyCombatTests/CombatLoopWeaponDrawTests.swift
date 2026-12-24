// The combat loop's weapon draw: when an NPC draws and sheathes, what its graph hears, and
// what holds the draw. Shared setup is in `CombatLoopFixture`.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct CombatLoopWeaponDrawTests {
    private typealias Fixture = CombatLoopFixture

    @Test func anNPCDrawsWhenItsFightStartsAndSheathesWhenItEnds() {
        let (runtime, world) = Fixture.session()
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
        #expect(runtime.drawState(of: .player) == nil)
        Fixture.engage(runtime, world)
        Self.step(runtime, while: .sheathed)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawing)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        // A calmed actor does not pick the fight up again, as a stopped one would.
        runtime.setHostility(.neutral, on: Fixture.opponent)
        Self.step(runtime, while: .drawn)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathing)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
        #expect(runtime.weaponDraws.isEmpty)
        // The actor's graph hears the draw, with its hands, and the sheathe.
        let events = world.actorEvents.filter { $0.key == Fixture.opponent }.map(\.name)
            .filter { [CombatGraphNames.weapEquip, CombatGraphNames.unequip].contains($0) }
        #expect(events == [CombatGraphNames.weapEquip, CombatGraphNames.unequip])
        let hands = world.actorVariables[Fixture.opponent]
        #expect(
            hands?[CombatGraphNames.rightHandType]
                == world.combatWeapon(of: Fixture.opponent).handType.graphValue
        )
        #expect(hands?[CombatGraphNames.leftHandType] == CombatHandType.shield.graphValue)
        // The sheathe empties the drawn hands, which the jump and sprint selectors read.
        #expect(hands?[CombatGraphNames.rightHandEquipped] == .int(0))
        #expect(hands?[CombatGraphNames.leftHandEquipped] == .int(0))
    }

    @Test func aDrawnNPCKeepsTheTypeOfTheHandItChanged() {
        let (runtime, world) = Fixture.session()
        world.weapons[Fixture.opponent] = MeleeWeaponProfile(
            damage: 10, reach: 1, handType: .sword
        )
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.weapons[Fixture.opponent] = MeleeWeaponProfile(
            damage: 10, reach: 1, handType: .mace
        )
        Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds * 2)
        let hands = runtime.actionFacts(of: Fixture.opponent)?.replacedHands
        #expect(hands?.itemType(source: 1) == 1)
        #expect(hands?.itemType(source: 0) == -1)
        runtime.setHostility(.neutral, on: Fixture.opponent)
        Self.step(runtime, while: .drawn)
        #expect(runtime.replacedHands[Fixture.opponent]?.itemType(source: 1) == -1)
    }

    @Test func aDeadActorsGraphHearsNoSheathe() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.kill(Fixture.opponent)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.weaponDraws[Fixture.opponent] == nil)
        let names = world.actorEvents.filter { $0.key == Fixture.opponent }.map(\.name)
        #expect(!names.contains(CombatGraphNames.unequip))
    }

    @Test func anEmptyLeftHandIsZeroToTheGraph() {
        let (runtime, world) = Fixture.session()
        world.shieldless = [Fixture.opponent]
        Fixture.engage(runtime, world)
        Self.step(runtime, while: .sheathed)
        #expect(world.actorVariables[Fixture.opponent]?[CombatGraphNames.leftHandType] == .int(0))
    }

    @Test func aSheathedNPCReadsItsHandTypesWithoutAFight() {
        let (runtime, world) = Fixture.session()
        Fixture.run(runtime, seconds: 0.2)
        let hands = world.actorVariables[Fixture.opponent]
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
        #expect(
            hands?[CombatGraphNames.rightHandType]
                == world.combatWeapon(of: Fixture.opponent).handType.graphValue
        )
        #expect(hands?[CombatGraphNames.leftHandType] == CombatHandType.shield.graphValue)
        // Writing the types does not draw: the drawn-hand variables stay unwritten.
        #expect(hands?[CombatGraphNames.rightHandEquipped] == nil)
    }

    @Test func anEquipChangeOutsideACombatWritesTheNewNumberAtOnce() {
        let (runtime, world) = Fixture.session()
        Fixture.run(runtime, seconds: 0.2)
        let bow = MeleeWeaponProfile(damage: 6, reach: 1, handType: .bow)
        world.weapons[Fixture.opponent] = bow
        Fixture.run(runtime, seconds: 0.2)
        let hands = world.actorVariables[Fixture.opponent]
        #expect(hands?[CombatGraphNames.rightHandType] == .int(7))
        #expect(hands?[CombatGraphNames.leftHandType] == .int(7))
    }

    @Test func aTorchInTheLeftHandReadsEleven() {
        let (runtime, world) = Fixture.session()
        world.shieldless = [Fixture.opponent]
        world.torchBearers = [Fixture.opponent]
        Fixture.run(runtime, seconds: 0.2)
        let hands = world.actorVariables[Fixture.opponent]
        #expect(hands?[CombatGraphNames.leftHandType] == CombatHandType.torch.graphValue)
    }

    @Test func anActorWithoutAGraphGetsNoHandTypes() {
        let (runtime, world) = Fixture.session()
        world.graphless = [Fixture.opponent]
        Fixture.run(runtime, seconds: 0.2)
        #expect(world.actorVariables[Fixture.opponent]?[CombatGraphNames.rightHandType] == nil)
    }

    /// The draw waits for the mark of the equip clip, however long the clip is.
    @Test func theClipsMarkEndsTheDrawAndLetsTheActorAttack() {
        let (runtime, world) = Fixture.session()
        world.drawClips[Fixture.opponent] = .playing
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1.5)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawing)
        #expect(runtime.behaviors[Fixture.opponent]?.attackCount == 0)
        runtime.hearGraphEvent("BeginWeaponDraw", from: Fixture.opponent)
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawing, "a mark at the clip's start")
        runtime.hearGraphEvent(CombatGraphNames.weaponDraw, from: Fixture.opponent)
        Fixture.run(runtime, seconds: 3)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        #expect(runtime.behaviors[Fixture.opponent]?.attackCount ?? 0 > 0)
    }

    /// A refused draw keeps the wish, so the graph is asked again.
    @Test func aRefusedDrawIsAskedAgain() {
        let (runtime, world) = Fixture.session()
        world.drawClips[Fixture.opponent] = .refused
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.2)
        let asked = world.actorEvents.filter { $0.name == CombatGraphNames.weapEquip }.count
        #expect(asked > 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawing)
        world.drawClips[Fixture.opponent] = .playing
        Fixture.run(runtime, seconds: 0.2)
        #expect(
            world.actorEvents.filter { $0.name == CombatGraphNames.weapEquip }.count <= asked + 1
        )
    }

    /// A sheathe would pull the attacker's graph out of the paired clip.
    @Test func aKillMoveKeepsTheWeaponOutAfterTheFightEnds() {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 1)
        world.inKillMove = [Fixture.opponent]
        runtime.setHostility(.neutral, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.inKillMove = []
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) != .drawn)
    }

    /// The game starts an attack only from a graph state that reports `IsAttackReady`.
    @Test func aGraphNotReadyToAttackHoldsEveryAttack() {
        let (runtime, world) = Fixture.session()
        world.notAttackReady = [Fixture.opponent]
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 3)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        #expect(runtime.behaviors[Fixture.opponent]?.attackCount == 0)
        world.notAttackReady = []
        Fixture.run(runtime, seconds: 3)
        #expect(runtime.behaviors[Fixture.opponent]?.attackCount ?? 0 > 0)
    }

    /// A package that holds the weapon drawn draws it out of combat, and the next update
    /// under another package puts it away.
    @Test func aPackageHoldsTheWeaponDrawnWithoutAFight() {
        let (runtime, world) = Fixture.session()
        world.packageWeaponDrawn = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.packageWeaponDrawn = []
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
    }

    /// Steps for at most two seconds while the opponent's weapon stays `state`.
    private static func step(_ runtime: CombatLoopRuntime, while state: WeaponDrawState) {
        for _ in 0 ..< 120 where runtime.drawState(of: Fixture.opponent) == state {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
        }
    }
}

// MARK: - Followers, furniture, and packages

extension CombatLoopWeaponDrawTests {
    /// A follower matches the player's drawn weapon within 2,000 units.
    @Test func aFollowerDrawsAndSheathesWithThePlayer() {
        let (runtime, world) = Fixture.session()
        world.combatPlayerWeaponOut = true
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed, "no follower")
        world.teammates = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.combatPlayerWeaponOut = false
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
    }

    @Test func aFarFollowerKeepsItsWeaponAwayUnlessItsPackageHoldsItDrawn() {
        let (runtime, world) = Fixture.session(feet: Fixture.farFeet)
        world.combatPlayerWeaponOut = true
        world.teammates = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
        world.packageWeaponDrawn = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
    }

    @Test func theFollowerDistanceIsBelowTwoThousand() {
        func draws(_ distance: Float, playerWeaponOut: Bool = true) -> Bool {
            FollowerDrawRule.draws(
                playerWeaponOut: playerWeaponOut, isTeammate: true, distance: distance,
                limit: CombatAISettings.vanilla.teammateDrawDistance
            )
        }
        #expect(draws(1999))
        #expect(!draws(2000))
        #expect(!draws(1, playerWeaponOut: false))
    }

    /// Of two equal swords it takes the dearer one. A weapon in the hand stays there.
    @Test func aFollowerWithEmptyHandsEquipsItsBestWeapon() {
        let sword = MeleeWeaponProfile(damage: 20, reach: 1, handType: .sword)
        let dagger = MeleeWeaponProfile(damage: 4, reach: 1)
        func equipped(holdsDagger: Bool) -> [FormID] {
            let (runtime, world) = Fixture.session()
            world.carriedWeapons[Fixture.opponent] = [
                CombatCarriedWeapon(
                    item: FormID(1), profile: dagger, flags: [], isEquipped: holdsDagger, value: 900
                ),
                CombatCarriedWeapon(
                    item: FormID(2), profile: sword, flags: [], isEquipped: false, value: 50
                ),
                CombatCarriedWeapon(
                    item: FormID(3), profile: sword, flags: [], isEquipped: false, value: 10
                )
            ]
            world.combatPlayerWeaponOut = true
            world.teammates = [Fixture.opponent]
            Fixture.run(runtime, seconds: 1)
            return world.carriedWeapons[Fixture.opponent]?.filter(\.isEquipped).map(\.item) ?? []
        }
        #expect(equipped(holdsDagger: false) == [FormID(2)])
        #expect(equipped(holdsDagger: true) == [FormID(1)])
    }

    @Test func aFollowerInFurnitureKeepsItsWeaponAway() {
        let (runtime, world) = Fixture.session()
        world.combatPlayerWeaponOut = true
        world.teammates = [Fixture.opponent]
        world.furnitureUsers = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
    }

    /// An actor in furniture neither draws nor sheathes: it keeps the weapon as it is.
    @Test func anActorThatSitsKeepsADrawnWeaponOut() {
        let (runtime, world) = Fixture.session()
        world.packageWeaponDrawn = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        world.furnitureUsers = [Fixture.opponent]
        world.packageWeaponDrawn = []
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.furnitureUsers = []
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
    }

    /// Before a draw for its package an actor with empty hands takes its best weapon. Its
    /// package can also give the weapon back while it holds a worse one.
    @Test func aPackagePutsTheBestWeaponInTheHand() {
        let sword = MeleeWeaponProfile(damage: 20, reach: 1, handType: .sword)
        let dagger = MeleeWeaponProfile(damage: 4, reach: 1)
        func carried(holdsDagger: Bool) -> [CombatCarriedWeapon] {
            [
                CombatCarriedWeapon(
                    item: FormID(1), profile: dagger, flags: [], isEquipped: holdsDagger, value: 1
                ),
                CombatCarriedWeapon(
                    item: FormID(2), profile: sword, flags: [], isEquipped: false, value: 50
                )
            ]
        }
        let (runtime, world) = Fixture.session()
        world.carriedWeapons[Fixture.opponent] = carried(holdsDagger: false)
        world.packageWeaponDrawn = [Fixture.opponent]
        Fixture.run(runtime, seconds: 1)
        #expect(world.carriedWeapons[Fixture.opponent]?.last?.isEquipped == true)
        world.carriedWeapons[Fixture.opponent] = carried(holdsDagger: true)
        runtime.equipBestWeapon(of: Fixture.opponent)
        #expect(world.carriedWeapons[Fixture.opponent]?.last?.isEquipped == true)
    }

    /// Its race cannot draw in the water, so it draws when it leaves the water. A weapon
    /// that is out stays out in the water.
    @Test func aRefusedSwimmerDrawsAfterItsSwim() throws {
        let (runtime, world) = Fixture.session()
        let index = try #require(world.actors.firstIndex { $0.key == Fixture.opponent })
        world.packageWeaponDrawn = [Fixture.opponent]
        world.actors[index].refusesDraw = true
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .sheathed)
        world.actors[index].refusesDraw = false
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        world.actors[index].refusesDraw = true
        Fixture.run(runtime, seconds: 1)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
    }
}
