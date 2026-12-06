// Target-location casts and runes over synthetic records: the player's rune limit, the
// proximity trigger, and the rune keyword. Sources: UESP "Skyrim:Destruction" and the
// game setting `iMaxPlayerRunes`.

import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import Testing

@MainActor
struct RuneTests {
    private static let runeEffect: UInt32 = 0x70
    private static let runeKeyword: UInt32 = 0x71
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)

    private let world = FakeMagicWorld()

    private static func payload(caster: ReferenceKey = .player) -> SpellPayload {
        SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600),
            sourcePlugin: ActiveEffectFixture.pluginName,
            caster: caster,
            entries: [MagicItemEffect(
                effect: FormID(runeEffect), magnitude: 50, area: 0, duration: 1,
                conditions: ConditionList()
            )],
            isHostile: true,
            ignoresResistance: false,
            projectile: nil,
            name: "Fire Rune"
        )
    }

    /// An armed rune: older than `fMinesDelayMin`.
    private static func rune(at x: Float, caster: ReferenceKey = .player) -> PlacedRune {
        var rune = PlacedRune(
            payload: payload(caster: caster), position: SIMD3(x, 0, 0), proximity: 150
        )
        rune.age = 1
        return rune
    }

    private func makeCoordinator() throws -> MagicCoordinator {
        let file = try ActiveEffectFixture.plugin(records: [
            SpellbookFixture.magicEffect(
                formID: Self.runeEffect, editorID: "RuneFireFFLocation",
                data: ActiveEffectFixture.data(flags: [.hostile, .detrimental]),
                keywords: [Self.runeKeyword]
            )
        ])
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        world.keywords[RuneCore.keyword] = ReferenceKey(resolved: ResolvedFormID(
            plugin: ActiveEffectFixture.pluginName, objectID: Self.runeKeyword
        ))
        return MagicCoordinator(world: world, data: data)
    }

    // MARK: - Rules

    /// `iMaxPlayerRunes` is 1 in the install: a new rune replaces the player's old one.
    @Test func theNewestRuneReplacesThePlayersOldest() {
        var runes = RuneCore.placing(Self.rune(at: 0), in: [], settings: .vanilla)
        let theirs = Self.rune(at: 0, caster: Self.victim)
        runes = RuneCore.placing(theirs, in: runes, settings: .vanilla)
        runes = RuneCore.placing(Self.rune(at: 500), in: runes, settings: .vanilla)
        #expect(runes.map(\.position.x) == [0, 500])
        #expect(runes.map(\.payload.caster) == [Self.victim, .player])
    }

    /// Perk entry point 19 raises the player's limit.
    @Test func aRaisedLimitKeepsMoreOfThePlayersRunes() {
        var runes = RuneCore.placing(Self.rune(at: 0), in: [], settings: .vanilla, playerLimit: 2)
        runes = RuneCore.placing(Self.rune(at: 100), in: runes, settings: .vanilla, playerLimit: 2)
        runes = RuneCore.placing(Self.rune(at: 200), in: runes, settings: .vanilla, playerLimit: 2)
        #expect(runes.map(\.position.x) == [100, 200])
    }

    @Test func theNearestActorInsideTheProximitySetsItOff() {
        let rune = Self.rune(at: 0)
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x901)
        let far = MeleeTarget(key: other, feet: SIMD3(400, 0, 0))
        let near = MeleeTarget(key: Self.victim, feet: SIMD3(100, 0, 0))
        let caster = MeleeTarget(key: .player, feet: .zero)
        #expect(RuneCore.trigger(of: rune, among: [far, caster])?.key == nil)
        #expect(RuneCore.trigger(of: rune, among: [far, near, caster])?.key == Self.victim)
    }

    /// Fire Rune's range is 20 feet, 440 world units at 22 a foot; 0 or less reaches 5000.
    @Test func theRangeIsReadAsFeet() {
        #expect(RuneCore.reach(range: 20) == 440)
        #expect(RuneCore.reach(range: 0) == 5000)
        #expect(RuneCore.reach(range: -1) == 5000)
    }

    @Test func aRuneArmsAfterTheDelayAndOnlyTheSettingLetsItsCasterSetItOff() {
        var rune = Self.rune(at: 0)
        rune.age = 0.1
        let near = MeleeTarget(key: Self.victim, feet: SIMD3(50, 0, 0))
        #expect(RuneCore.trigger(of: rune, among: [near]) == nil)
        rune.age = 0.2
        #expect(RuneCore.trigger(of: rune, among: [near])?.key == Self.victim)
        let caster = MeleeTarget(key: .player, feet: SIMD3(10, 0, 0))
        #expect(RuneCore.trigger(of: rune, among: [caster]) == nil)
        var settings = RuneSettings.vanilla
        settings.casterCanTrigger = 1
        #expect(RuneCore.trigger(of: rune, among: [caster], settings: settings)?.key == .player)
    }

    @Test func aRuneOutdoorsReachesFarther() {
        let settings = RuneSettings.vanilla
        #expect(RuneCore.proximity(100, outdoors: false, settings: settings) == 100)
        #expect(RuneCore.proximity(100, outdoors: true, settings: settings) == 160)
        #expect(RuneCore.proximity(0, outdoors: false, settings: settings) == RuneCore
            .defaultProximity)
    }

    // MARK: - Coordinator

    @Test func aRuneSpellWaitsWhereTheCasterAims() throws {
        let coordinator = try makeCoordinator()
        let aim = SpellAim(target: nil, position: SIMD3(300, 0, 0), candidates: [])
        #expect(coordinator.runePlacement.land(Self.payload(), at: aim) == 0)
        #expect(coordinator.runeState.runes.map(\.position) == [SIMD3(300, 0, 0)])
        #expect(coordinator.runeState.runes.first?.proximity == RuneCore.defaultProximity)
        #expect(coordinator.runeMarkers.map(\.position) == [SIMD3(300, 0, 0)])
        #expect(coordinator.runeMarkers.first?.isLit == false)
    }

    @Test func aHostileActorSetsTheRuneOff() throws {
        let coordinator = try makeCoordinator()
        let aim = SpellAim(target: nil, position: SIMD3(300, 0, 0), candidates: [])
        coordinator.runePlacement.land(Self.payload(), at: aim)
        coordinator.runePlacement.advanceRunes(delta: 1)
        #expect(coordinator.runeState.runes.count == 1)

        world.runeTargets = [MeleeTarget(key: Self.victim, feet: SIMD3(350, 0, 0))]
        coordinator.runePlacement.advanceRunes(delta: 1)
        #expect(coordinator.runeState.runes.isEmpty)
        #expect(coordinator.runeState.detonatedRunes == 1)
        let detonation = MagicCommand.detonateRune(Self.payload(), at: SIMD3(300, 0, 0))
        let commands = coordinator.frameStep.takeCommands()
        #expect(commands.last == detonation)
        guard case let .spellHit(hit)? = commands.first else {
            Issue.record("The rune's hit leaves as a command: \(commands)")
            return
        }
        #expect(hit.hit.targets.map(\.key) == [Self.victim])
    }

    /// Calculate Mine Explode Chance at 0: the player fails the roll at an NPC's rune.
    @Test func thePlayerCanFailTheRollAtAHostileRune() throws {
        let coordinator = try makeCoordinator()
        world.perkValues[.calculateMineExplodeChance] = 0
        coordinator.mineRoll = { 10 }
        let aim = SpellAim(target: nil, position: SIMD3(300, 0, 0), candidates: [])
        coordinator.runePlacement.land(Self.payload(caster: Self.victim), at: aim)
        world.runeTargets = [MeleeTarget(key: .player, feet: SIMD3(320, 0, 0))]
        coordinator.runePlacement.advanceRunes(delta: 1)
        #expect(coordinator.runeState.runes.first?.fuse.ignoresPlayer == true)
        #expect(world.perkOwners[.calculateMineExplodeChance] == .player)
        #expect(coordinator.runePlacement.runeText.contains("0 burning"))
    }

    /// Without the rune keyword the spell lands at once on whoever stands there.
    @Test func aPlainTargetLocationSpellLandsAtOnce() throws {
        let coordinator = try makeCoordinator()
        world.keywords = [:]
        let aim = SpellAim(target: nil, position: SIMD3(300, 0, 0), candidates: [])
        coordinator.runePlacement.land(Self.payload(), at: aim)
        #expect(coordinator.runeState.runes.isEmpty)
    }

    @Test func runeAndSummonSettingsReadTheirGameSettings() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "iMaxPlayerRunes": .integer(3),
            "fMinesDelayMin": .float(0.5),
            "fMineExteriorRadiusMult": .float(2),
            "iProjectileMineShooterCanTrigger": .integer(1),
            "fSummonedCreatureFadeOutSeconds": .float(4)
        ])
        let store = GameSettingStore(plugins: [("Runes.esp", file)])
        let runes = RuneSettings.resolve(store: store)
        #expect(runes.maximumPlayerRunes == 3)
        #expect(runes.armSeconds == 0.5)
        #expect(runes.exteriorProximityMult == 2)
        #expect(runes.casterCanTrigger == 1)
        #expect(SummonSettings.resolve(store: store).fadeOutSeconds == 4)
        #expect(RuneSettings.resolve(store: GameSettingStore(plugins: [])) == .vanilla)
    }
}
