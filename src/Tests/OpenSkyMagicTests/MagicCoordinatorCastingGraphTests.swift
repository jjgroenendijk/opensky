// A cast through the coordinator raises its start event on the player's graph a step
// after it began, and the readout names the last graph event.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct MagicCoordinatorCastingGraphTests {
    @Test func aCastRaisesItsStartEventOnThePlayersGraph() throws {
        let world = FakeMagicWorld()
        let coordinator = try MagicCoordinatorTests.castingWired(world)
        let panels = coordinator.controlPanels
        _ = panels.readSpellTome(
            FormID(SpellbookFixture.Book.healingTome),
            spell: FormID(SpellbookFixture.Spell.healing)
        )
        _ = panels.selectNextKnownSpell()
        _ = panels.useSelectedSpell(.rightAttack)
        let step = coordinator.frameStep
        var events: [String] = []
        for _ in 0 ..< 3 {
            for case let .playerGraphEvent(name) in step.advanceCasting(
                CastingIntent(rightHeld: true, deltaTime: 0.1),
                isPlayerControlled: true,
                weaponsDrawn: true
            ) {
                events.append(name)
            }
        }
        let start = try #require(events.first)
        #expect(start.hasPrefix("MRh_Spell"))
        #expect(start.hasSuffix("Start"))
        #expect(panels.castingControlSnapshot.castingCueText.contains("graph: "))
        let right = try #require(coordinator.playerCasting()?.hands.first { $0.hand == .right })
        #expect(right.phase != .idle)
        #expect(right.readied != nil)
        #expect(right.pressed)
        #expect(right.wantsCast)
    }

    /// The start event goes out as an answer to the graph update that began the cast, not with
    /// the next frame's commands.
    @Test func theHandAnswersTheGraphsBeginCastAtOnce() throws {
        let coordinator = try MagicCoordinatorTests.castingWired(FakeMagicWorld())
        let caster = try #require(coordinator.caster)
        let healing = SpellbookFixture.key(SpellbookFixture.Spell.healing)
        caster.spellbook.learn(healing, on: .player)
        try caster.spellbook.equip(healing, in: .right, on: .player)
        let step = coordinator.frameStep
        var intent = CastingIntent(rightHeld: true, deltaTime: 0.1)
        intent.hasGraph = true
        let advance = {
            step.advanceCasting(intent, isPlayerControlled: true, weaponsDrawn: true)
                .contains { if case .playerGraphEvent = $0 { true } else { false } }
        }
        #expect(!advance())
        #expect(step.hearPlayerGraph(["FootLeft"]).isEmpty)
        let answers = step.hearPlayerGraph(["BeginCastRight"])
        #expect(answers.first?.hasPrefix("MRh_Spell") == true)
        #expect(answers.first?.hasSuffix("Start") == true)
        #expect(step.hearPlayerGraph(["BeginCastRight"]).isEmpty)
        #expect(step.hearPlayerGraph(["InterruptCast"]) == ["MRh_Equipped_Event"])
    }

    /// A spell in the `BothHands` slot leaves from the left hand, whichever button is held.
    @Test(arguments: [(true, false), (false, true)])
    func eitherButtonCastsATwoHandSpellWithTheLeftHand(left: Bool, right: Bool) throws {
        let coordinator = try MagicCoordinatorTests.castingWired(FakeMagicWorld())
        let caster = try #require(coordinator.caster)
        let heal = SpellbookFixture.key(SpellbookFixture.Spell.masterHeal)
        caster.spellbook.learn(heal, on: .player)
        try caster.spellbook.equip(heal, in: .right, on: .player)
        _ = coordinator.frameStep.advanceCasting(
            CastingIntent(leftHeld: left, rightHeld: right, deltaTime: 0.1),
            isPlayerControlled: true, weaponsDrawn: true
        )
        #expect(caster.state(of: .left).spell == heal)
        #expect(caster.state(of: .right).spell == nil)
    }

    @Test func theCastingReadoutIsEmptyWithoutACaster() {
        let coordinator = MagicCoordinator(world: FakeMagicWorld())
        #expect(coordinator.playerCasting() == nil)
    }
}
