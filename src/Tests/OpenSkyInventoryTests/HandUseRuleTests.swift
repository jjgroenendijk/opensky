// The tables of docs/skyrim/items/hands.md: the hand of each input, and what a second press does.

import OpenSkyGameData
@testable import OpenSkyInventoryInterface
import Testing

struct HandUseRuleTests {
    struct Case: Sendable {
        let kind: HandCandidate.Kind
        var held: HandSlots = []
        var copies: Int32 = 1
        let press: HandPress
        let result: HandAction
    }

    private func action(_ entry: Case, filled: HandSlots? = nil) -> HandAction {
        var candidate = HandCandidate(kind: entry.kind, slot: .choice(.bothHands))
        candidate.held = entry.held
        candidate.copies = entry.copies
        return HandUseRule.action(entry.press, on: candidate, filled: filled ?? entry.held)
    }

    @Test(arguments: [
        Case(kind: .scroll, press: .activate, result: .ready(.leftHand)),
        Case(kind: .spell, press: .activate, result: .ready(.leftHand)),
        Case(kind: .oneHanded, press: .activate, result: .ready(.rightHand)),
        Case(kind: .scroll, press: .rightAttack, result: .ready(.rightHand)),
        Case(kind: .oneHanded, press: .leftAttack, result: .ready(.leftHand)),
        Case(kind: .scroll, press: .hotkey, result: .ready(.leftHand)),
        Case(kind: .oneHanded, press: .hotkey, result: .ready(.rightHand))
    ])
    func eachInputPicksItsHand(_ entry: Case) {
        #expect(action(entry) == entry.result)
    }

    @Test func aScrollGoesRightOnlyWhenJustTheLeftHandIsFilled() {
        let entry = Case(kind: .scroll, press: .activate, result: .nothing)
        #expect(action(entry, filled: .leftHand) == .ready(.rightHand))
        #expect(action(entry, filled: .rightHand) == .ready(.leftHand))
        #expect(action(entry, filled: .bothHands) == .ready(.leftHand))
    }

    @Test(arguments: [HandCandidate.Kind.scroll, .oneHanded])
    func aReadiedItemIsTakenOffOrGoesToTheOtherHand(_ kind: HandCandidate.Kind) {
        let right = HandSlots.rightHand
        let left = HandSlots.leftHand
        let rows = [
            Case(kind: kind, held: right, press: .activate, result: .takeOff(right)),
            Case(kind: kind, held: right, press: .rightAttack, result: .takeOff(right)),
            Case(kind: kind, held: right, press: .leftAttack, result: .ready(left)),
            Case(kind: kind, held: left, press: .activate, result: .takeOff(left)),
            Case(kind: kind, held: left, press: .rightAttack, result: .ready(right)),
            Case(kind: kind, held: left, press: .leftAttack, result: .takeOff(left)),
            Case(
                kind: kind, held: .bothHands, copies: 2, press: .activate,
                result: .takeOff(.bothHands)
            ),
            Case(
                kind: kind, held: .bothHands, copies: 2, press: .rightAttack,
                result: .takeOff(right)
            ),
            Case(
                kind: kind, held: .bothHands, copies: 2, press: .leftAttack,
                result: .takeOff(left)
            )
        ]
        for row in rows {
            #expect(action(row) == row.result, "\(row)")
        }
    }

    @Test(arguments: [
        Case(kind: .spell, held: .leftHand, press: .activate, result: .ready(.rightHand)),
        Case(kind: .spell, held: .leftHand, press: .leftAttack, result: .takeOff(.leftHand)),
        Case(kind: .spell, held: .rightHand, press: .activate, result: .ready(.leftHand)),
        Case(kind: .spell, held: .rightHand, press: .rightAttack, result: .takeOff(.rightHand)),
        Case(kind: .spell, held: .bothHands, press: .activate, result: .takeOff(.leftHand)),
        Case(kind: .spell, held: .bothHands, press: .rightAttack, result: .takeOff(.rightHand))
    ])
    func aSpellIsTakenOffOnlyFromTheHandOfThePress(_ entry: Case) {
        #expect(action(entry) == entry.result)
    }

    @Test func aSpellInTheLeftHandIsTakenOffWhenTheRightHoldsSomethingElse() {
        let entry = Case(kind: .spell, held: .leftHand, press: .activate, result: .nothing)
        #expect(action(entry, filled: .bothHands) == .takeOff(.leftHand))
    }

    @Test(arguments: [
        Case(
            kind: .scroll,
            held: .leftHand,
            copies: 3,
            press: .hotkey,
            result: .takeOff(.leftHand)
        ),
        Case(kind: .oneHanded, held: .rightHand, press: .hotkey, result: .takeOff(.rightHand)),
        Case(
            kind: .oneHanded, held: .rightHand, copies: 2, press: .hotkey,
            result: .ready(.leftHand)
        ),
        Case(kind: .oneHanded, held: .bothHands, copies: 2, press: .hotkey, result: .nothing),
        Case(kind: .scroll, held: .bothHands, copies: 2, press: .hotkey, result: .nothing),
        Case(kind: .spell, held: .leftHand, press: .hotkey, result: .ready(.rightHand)),
        Case(kind: .spell, held: .rightHand, press: .hotkey, result: .ready(.leftHand)),
        Case(kind: .spell, held: .bothHands, press: .hotkey, result: .nothing)
    ])
    func aHotkeyFollowsItsOwnTable(_ entry: Case) {
        #expect(action(entry) == entry.result)
    }

    @Test(arguments: [HandPress.activate, .rightAttack, .leftAttack, .hotkey])
    func aThingWithOnePlaceGoesThereAndComesOff(_ press: HandPress) {
        for kind in [HandCandidate.Kind.scroll, .fixed] {
            var candidate = HandCandidate(kind: kind, slot: .fixed(.bothHands))
            #expect(
                HandUseRule.action(press, on: candidate, filled: []) == .ready(.bothHands)
            )
            candidate.held = .bothHands
            #expect(
                HandUseRule.action(press, on: candidate, filled: .bothHands)
                    == .takeOff(.bothHands)
            )
        }
    }

    @Test func aHotkeyLeavesASpellForBothHandsReadied() {
        var candidate = HandCandidate(kind: .spell, slot: .fixed(.bothHands))
        candidate.held = .bothHands
        #expect(HandUseRule.action(.hotkey, on: candidate, filled: .bothHands) == .nothing)
        #expect(
            HandUseRule.action(.leftAttack, on: candidate, filled: .bothHands)
                == .takeOff(.bothHands)
        )
    }

    @Test func aRaceWithoutTwoWeaponsTreatsBothButtonsAsActivate() {
        var candidate = HandCandidate(kind: .oneHanded, slot: .choice(.rightHand))
        #expect(HandUseRule.action(.leftAttack, on: candidate, filled: []) == .ready(.rightHand))
        candidate.held = .rightHand
        #expect(
            HandUseRule.action(.leftAttack, on: candidate, filled: .rightHand)
                == .takeOff(.rightHand)
        )
    }
}
