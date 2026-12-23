// Which look slot wins, how long a target that went stays the default target, and when the
// body may turn (docs/skyrim/animation/head-tracking.md#what-an-actor-looks-at).

@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

struct HeadLookSlotsTests {
    private static let one = ReferenceKey.generated(1)
    private static let two = ReferenceKey.generated(2)
    private static let three = ReferenceKey.generated(3)

    /// One frame at `clock`, with every target loaded.
    private func fill(
        _ slots: inout HeadLookSlots, _ facts: HeadLookFacts = .none, at clock: Float
    ) {
        slots.fill(facts, at: clock, hold: 5) { _ in true }
    }

    private func choose(
        _ slots: inout HeadLookSlots, _ facts: HeadLookFacts = .none, deltaTime: Float = 0.1
    ) -> ReferenceKey? {
        slots.choose(facts, deltaTime: deltaTime, settings: .vanilla)
    }

    @Test func theHighestFilledSlotWins() {
        var slots = HeadLookSlots()
        slots.fallback = Self.three
        #expect(choose(&slots) == Self.three)
        slots.set(Self.one, in: .actor, until: nil)
        let facts = HeadLookFacts(targets: [.combat: Self.two])
        fill(&slots, facts, at: 0)
        #expect(slots.highest == .combat)
        #expect(choose(&slots, facts) == Self.two)
        slots.set(Self.three, in: .exact, until: nil)
        fill(&slots, facts, at: 0.1)
        #expect(choose(&slots, facts) == Self.three)
    }

    @Test func aTargetThatWentStaysTheDefaultForTheHoldTime() {
        var slots = HeadLookSlots()
        slots.set(Self.one, in: .dialogue, until: nil)
        fill(&slots, at: 0)
        #expect(!slots.picksDefault(at: 0))
        slots.clear(.dialogue)
        fill(&slots, at: 1)
        #expect(choose(&slots) == Self.one)
        #expect(!slots.picksDefault(at: 5.9))
        #expect(slots.picksDefault(at: 6))
    }

    @Test func aFightLeavesNoDefaultTargetAndItsStartEndsAnExactLook() {
        var slots = HeadLookSlots()
        slots.set(Self.one, in: .exact, until: nil)
        fill(&slots, HeadLookFacts(targets: [.combat: Self.two]), at: 0)
        #expect(slots.target(in: .exact) == nil)
        fill(&slots, at: 1)
        #expect(slots.fallback == nil)
        #expect(slots.picksDefault(at: 1))
    }

    @Test func aTimedTargetLetsGoOnItsOwn() {
        var slots = HeadLookSlots()
        slots.set(Self.one, in: .actor, until: 1)
        fill(&slots, at: 0.9)
        #expect(slots.highest == .actor)
        fill(&slots, at: 1)
        #expect(slots.highest == nil)
    }

    @Test func aTargetThatUnloadedIsForgotten() {
        var slots = HeadLookSlots()
        slots.set(Self.one, in: .script, until: nil)
        fill(&slots, at: 0)
        slots.fallback = Self.one
        slots.fill(.none, at: 1, hold: 5) { _ in false }
        #expect(slots.highest == nil && slots.fallback == nil)
    }

    /// The script slot lets a new default target be picked, for the look away.
    @Test func onlyTheScriptSlotLeavesTheDefaultFree() {
        var slots = HeadLookSlots()
        #expect(slots.picksDefault(at: 0))
        fill(&slots, HeadLookFacts(targets: [.script: Self.one]), at: 0)
        #expect(slots.picksDefault(at: 0))
        slots.set(Self.two, in: .actor, until: nil)
        #expect(!slots.picksDefault(at: 0))
    }

    /// The look-away cycle runs only in a scene, for an actor that says nothing.
    @Test func onlyAQuietActorInASceneLooksAwayFromItsScriptTarget() {
        func looksAway(_ change: (inout HeadLookFacts) -> Void) -> Bool {
            var slots = HeadLookSlots()
            slots.fallback = Self.two
            slots.set(Self.one, in: .script, until: nil)
            var facts = HeadLookFacts(isInScene: true)
            change(&facts)
            fill(&slots, facts, at: 0)
            slots.set(Self.one, in: .script, until: nil)
            fill(&slots, facts, at: 0.1)
            return choose(&slots, facts, deltaTime: 21) == Self.two
        }
        #expect(looksAway { _ in })
        #expect(!looksAway { $0.isInScene = false })
        #expect(!looksAway { $0.saysLine = true })
        #expect(!looksAway { $0.isInCharGen = true })
    }

    @Test func theEndOfASceneEmptiesTheScriptSlotWithoutAHold() {
        var slots = HeadLookSlots()
        let scene = HeadLookFacts(isInScene: true)
        fill(&slots, scene, at: 0)
        slots.set(Self.one, in: .script, until: nil)
        fill(&slots, scene, at: 1)
        #expect(slots.highest == .script)
        fill(&slots, at: 2)
        #expect(slots.highest == nil && slots.fallback == nil)
    }

    @Test func aStuckOrBusyBodyDoesNotTurn() {
        #expect(BodyTurnFacts().allowsTurn(in: .dialogue, isPlayer: true))
        #expect(!BodyTurnFacts(isStuck: true).allowsTurn(in: .dialogue, isPlayer: true))
        #expect(!BodyTurnFacts(isBusy: true).allowsTurn(in: .dialogue, isPlayer: true))
        let unseen = BodyTurnFacts(missesPlayer: true)
        #expect(!unseen.allowsTurn(in: .dialogue, isPlayer: true))
        #expect(unseen.allowsTurn(in: .dialogue, isPlayer: false))
    }

    @Test func thePackageSaysWhenTheBodyTurns() {
        #expect(!BodyTurnFacts(package: .never).allowsTurn(in: .exact, isPlayer: false))
        #expect(BodyTurnFacts(package: .whileStill).allowsTurn(in: .actor, isPlayer: false))
        #expect(!BodyTurnFacts(isMoving: true, package: .whileStill)
            .allowsTurn(in: .actor, isPlayer: false))
        let marker = BodyTurnFacts(package: .unlessPlaceHolds, placeHolds: true)
        #expect(!marker.allowsTurn(in: .dialogue, isPlayer: true))
        #expect(marker.allowsTurn(in: .exact, isPlayer: true))
        #expect(BodyTurnFacts(package: .unlessPlaceHolds).allowsTurn(in: .actor, isPlayer: false))
    }
}
