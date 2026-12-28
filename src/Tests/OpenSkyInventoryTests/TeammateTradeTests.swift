// A follower's trade keeps its starting outfit and its carry weight (UESP "Skyrim:Followers").

import OpenSkyInventory
import OpenSkyInventoryInterface
import Testing

struct TeammateTradeTests {
    /// The game shows no outfit message: the hidden rows keep the outfit instead.
    @Test func aTakeIsNeverRefused() {
        var facts = TeammateTradeFacts()
        facts.capacity = 0
        #expect(TeammateTradeRule.refusal(.take, facts) == nil)
        #expect(TeammateTradeRule.refusal(.buy, facts) == nil)
    }

    @Test func aGiftPastTheCarryWeightIsRefused() {
        var facts = TeammateTradeFacts()
        facts.carriedWeight = 280
        facts.pieceWeight = 20
        #expect(TeammateTradeRule.refusal(.store, facts) == nil)
        facts.capacity = 300
        #expect(TeammateTradeRule.refusal(.store, facts) == nil)
        facts.pieceWeight = 21
        #expect(TeammateTradeRule.refusal(.store, facts) == .overencumbered)
    }

    @Test func aStackIsCutToWhatFits() {
        var facts = TeammateTradeFacts()
        facts.carriedWeight = 290
        facts.pieceWeight = 4
        #expect(TeammateTradeRule.fitting(5, facts) == 5)
        facts.capacity = 300
        #expect(TeammateTradeRule.fitting(5, facts) == 2)
        #expect(TeammateTradeRule.fitting(1, facts) == 1)
        facts.carriedWeight = 400
        #expect(TeammateTradeRule.fitting(5, facts) == 0)
    }

    /// Arrows outside survival mode count -1, so they fit a follower past its limit.
    @Test func aWeightlessItemAlwaysFits() {
        var facts = TeammateTradeFacts()
        facts.carriedWeight = 400
        facts.capacity = 300
        facts.pieceWeight = -1
        #expect(TeammateTradeRule.fitting(50, facts) == 50)
        #expect(TeammateTradeRule.refusal(.store, facts) == nil)
    }
}
