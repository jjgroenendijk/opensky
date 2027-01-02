// Soul trap: the soul an actor's level and keywords give, the smallest gem that holds
// it, and a death under the effect filling the player's gem. Rules: UESP "Skyrim:Souls"
// and "Skyrim:Soul Trap (effect)", cited at `SoulTrap`.

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct SoulTrapTests {
    private typealias Gems = SoulGemFixture
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)

    private static func candidates(_ items: [FormID]) throws -> [SoulGemCandidate] {
        let store = try Gems.resolver().items
        return try items.map { item in
            try SoulGemCandidate(
                item: item,
                gem: #require(store.soulGems[item.rawValue]),
                copy: .plain
            )
        }
    }

    @Test func aCreaturesLevelSetsItsSoulAndAnNPCsIsBlack() {
        let settings = SoulTrapSettings.vanilla
        #expect(SoulTrap.soul(level: 3, isNPC: false, settings: settings).size == .petty)
        #expect(SoulTrap.soul(level: 4, isNPC: false, settings: settings).size == .lesser)
        #expect(SoulTrap.soul(level: 27, isNPC: false, settings: settings).size == .common)
        #expect(SoulTrap.soul(level: 38, isNPC: false, settings: settings).size == .grand)
        #expect(SoulTrap.soul(level: 1, isNPC: true, settings: settings)
            == TrappedSoul(size: .grand, isBlack: true))
    }

    @Test func theSmallestEmptyGemThatHoldsTheSoulIsChosen() throws {
        let all = try Self.candidates([Gems.black, Gems.grand, Gems.common, Gems.petty])
        let lesser = TrappedSoul(size: .lesser, isBlack: false)
        #expect(SoulTrap.gem(for: lesser, among: all)?.item == Gems.common)
        let grand = TrappedSoul(size: .grand, isBlack: false)
        #expect(SoulTrap.gem(for: grand, among: all)?.item == Gems.grand)
        let black = TrappedSoul(size: .grand, isBlack: true)
        #expect(SoulTrap.gem(for: black, among: all)?.item == Gems.black)
        let whiteOnly = try Self.candidates([Gems.grand])
        let filled = try Self.candidates([Gems.grandFilled])
        #expect(SoulTrap.gem(for: black, among: whiteOnly) == nil)
        #expect(SoulTrap.gem(for: grand, among: filled) == nil)
    }

    private struct Session {
        let coordinator: MagicCoordinator
        let world: FakeMagicWorld
        let inventory: FakeInventory
    }

    private static let mage = ReferenceKey.plugin(name: "base.esm", objectID: 0x0902)
    private static let mageHolder = ActorValueHolder(
        key: mage, subject: .actor(base: FormID(0x0F02)), cell: nil
    )

    private func session(
        _ gems: [FormID], caster: ActorValueHolder = .player
    ) throws -> Session {
        let world = FakeMagicWorld()
        let inventory = try FakeInventory(baselines: Gems.resolver())
        for gem in gems {
            try inventory.add(gem, count: 1, to: InventoryHolder(actor: caster))
        }
        world.inventory = inventory
        world.residents = [Self.victim]
        if caster.key != .player {
            world.holders[caster.key] = caster
        }
        world.holders[Self.victim] = ActorValueHolder(
            key: Self.victim, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        var data = MagicSessionData()
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + ActiveEffectFixture.archetypeRecords
        )
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        let holder = try #require(world.holders[Self.victim])
        let coordinator = MagicCoordinator(world: world, data: data)
        coordinator.withEffects { runtime in
            runtime.apply(
                [MagicItemEffect(
                    effect: FormID(ActiveEffectFixture.Archetype.soulTrap), magnitude: 0, area: 0,
                    duration: 60, conditions: ConditionList()
                )],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell,
                    record: .plugin(name: "base.esm", objectID: 0x600)
                ),
                caster: caster.key,
                on: holder
            )
        }
        return Session(coordinator: coordinator, world: world, inventory: inventory)
    }

    /// A level 1 creature's petty soul goes into the petty gem, which keeps it per copy.
    @Test func aDeathUnderTheEffectFillsTheSmallestGem() throws {
        let trap = try session([Gems.common, Gems.petty])
        let outcome = trap.coordinator.soulTrapping.noteDeath(of: Self.victim)
        #expect(outcome == .trapped(TrappedSoul(size: .petty, isBlack: false), gem: Gems.petty))
        #expect(trap.inventory.copies(of: Gems.petty, in: .player) == [ItemCopy(soul: 1)])
        #expect(trap.inventory.copies(of: Gems.common, in: .player) == [.plain])
        #expect(trap.world.notifications == ["Soul captured!"])
        #expect(trap.coordinator.journalStat("Souls Trapped") == 1)
    }

    /// A black gem links its filled record, so the trap swaps the item as the game does.
    @Test func anNPCsSoulFillsABlackGemAndSwapsItsRecord() throws {
        let trap = try session([Gems.grand, Gems.black])
        trap.world.npcs = [Self.victim]
        trap.coordinator.soulTrapping.noteDeath(of: Self.victim)
        #expect(trap.inventory.count(of: Gems.black, in: .player) == 0)
        #expect(trap.inventory.count(of: Gems.blackFilled, in: .player) == 1)
        #expect(trap.inventory.count(of: Gems.grand, in: .player) == 1)
    }

    /// An NPC's trap fills the NPC's own gem and shows the player nothing.
    @Test func anNPCCasterFillsAGemItCarries() throws {
        let trap = try session([Gems.common, Gems.petty], caster: Self.mageHolder)
        try trap.inventory.add(Gems.petty, count: 1, to: .player)
        let outcome = trap.coordinator.soulTrapping.noteDeath(of: Self.victim)
        #expect(outcome == .trapped(TrappedSoul(size: .petty, isBlack: false), gem: Gems.petty))
        let mage = InventoryHolder(actor: Self.mageHolder)
        #expect(trap.inventory.copies(of: Gems.petty, in: mage) == [ItemCopy(soul: 1)])
        #expect(trap.inventory.copies(of: Gems.petty, in: .player) == [.plain])
        #expect(trap.world.notifications.isEmpty)
        #expect(trap.coordinator.journalStat("Souls Trapped") == 0)
    }

    @Test func anNPCCastersBlackGemIsSwappedInItsOwnInventory() throws {
        let trap = try session([Gems.black], caster: Self.mageHolder)
        trap.world.npcs = [Self.victim]
        trap.coordinator.soulTrapping.noteDeath(of: Self.victim)
        let mage = InventoryHolder(actor: Self.mageHolder)
        #expect(trap.inventory.count(of: Gems.black, in: mage) == 0)
        #expect(trap.inventory.count(of: Gems.blackFilled, in: mage) == 1)
        #expect(trap.inventory.count(of: Gems.blackFilled, in: .player) == 0)
    }

    /// A soul that filled a gem fills no second one, until the actor leaves the loaded area.
    @Test func aTakenSoulFillsNoSecondGem() throws {
        let trap = try session([Gems.petty, Gems.common])
        let souls = trap.coordinator.soulTrapping
        souls.noteDeath(of: Self.victim)
        #expect(souls.trapSoul(of: Self.victim, by: .player) == .notFilled)
        let holder = try #require(trap.world.holders[Self.victim])
        let actions = trap.coordinator.weaponArchetypes
        #expect(actions.worldRefusal(.soulTrap, on: holder) == .wrongTarget(.soulTrap))
        #expect(trap.world.notifications == ["Soul captured!"])
        trap.world.residents = []
        trap.coordinator.summonCommands.dropAbsentSouls()
        #expect(actions.worldRefusal(.soulTrap, on: holder) == nil)
    }

    @Test func aDeadCastersTrapFillsNothing() throws {
        let trap = try session([Gems.petty], caster: Self.mageHolder)
        trap.coordinator.soulTrapping.noteDeath(of: Self.mage)
        #expect(trap.coordinator.soulTrapping.noteDeath(of: Self.victim) == nil)
        let mage = InventoryHolder(actor: Self.mageHolder)
        #expect(trap.inventory.copies(of: Gems.petty, in: mage) == [.plain])
    }

    @Test func noGemLargeEnoughFillsNothing() throws {
        let trap = try session([Gems.grand])
        trap.world.npcs = [Self.victim]
        #expect(trap.coordinator.soulTrapping.noteDeath(of: Self.victim)
            == .noGem(TrappedSoul(size: .grand, isBlack: true)))
        #expect(trap.world.notifications == ["No soul gem large enough"])
        #expect(trap.coordinator.soulTrapping.noteDeath(of: .plugin(
            name: "base.esm",
            objectID: 0x0901
        )) == nil)
    }
}
