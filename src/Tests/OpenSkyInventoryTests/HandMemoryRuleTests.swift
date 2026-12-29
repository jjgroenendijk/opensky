// What comes back when a thing for both hands goes (docs/skyrim/items/hands.md#what-it-replaces).

import OpenSkyFormatsESM
@testable import OpenSkyInventoryInterface
import Testing

struct HandMemoryRuleTests {
    private let sword = HeldForm.item(FormID(1))
    private let shield = HeldForm.item(FormID(2))
    private let greatsword = HeldForm.item(FormID(3))
    private let battleaxe = HeldForm.item(FormID(4))
    private let dagger = HeldForm.item(FormID(5))

    private var pair: HeldForms {
        HeldForms(left: shield, right: sword)
    }

    private func both(_ form: HeldForm) -> HeldForms {
        HeldForms(left: form, right: form, fillsBoth: true)
    }

    /// The memory and what came back, after the hands went through `steps`.
    private func run(
        _ steps: [HeldForms], leftIsShield: Bool = false
    ) -> (state: HandMemoryState, back: HeldForms) {
        var state = HandMemoryState()
        var back = HeldForms()
        for step in steps {
            (state, back) = HandMemoryRule.settle(state, now: step, leftIsShield: leftIsShield)
        }
        return (state, back)
    }

    @Test func bothThingsComeBackWhenTheTwoHandedThingGoes() {
        let filled = run([pair, both(greatsword)])
        #expect(filled.state.remembered == pair)
        #expect(filled.back.isEmpty)
        let emptied = run([pair, both(greatsword), HeldForms()])
        #expect(emptied.back == pair)
        #expect(emptied.state.remembered.isEmpty)
    }

    @Test func aSecondTwoHandedThingKeepsTheOlderMemory() {
        let result = run([pair, both(greatsword), both(battleaxe), HeldForms()])
        #expect(result.back == pair)
    }

    @Test func aThingForOneHandBringsBackOnlyTheOtherOne() {
        let result = run([pair, both(greatsword), HeldForms(right: dagger)])
        #expect(result.back == HeldForms(left: shield))
        #expect(result.state.remembered.isEmpty)
    }

    @Test func aShieldBringsBackTheLeftThingAndLeavesTheRightHandEmpty() {
        let result = run(
            [HeldForms(left: dagger, right: sword), both(greatsword), HeldForms(left: shield)],
            leftIsShield: true
        )
        #expect(result.back == HeldForms(left: dagger))
        #expect(result.state.remembered.isEmpty)
    }

    @Test func theFirstCheckAfterALoadOnlyLooks() {
        let loaded = HandMemoryState(remembered: pair)
        let result = HandMemoryRule.settle(loaded, now: HeldForms(), leftIsShield: false)
        #expect(result.back.isEmpty)
        #expect(result.state.remembered == pair)
    }

    @Test func oneHandedChangesRememberNothing() {
        let result = run([pair, HeldForms(left: shield, right: dagger), HeldForms()])
        #expect(result.back.isEmpty)
        #expect(result.state.remembered.isEmpty)
    }
}
