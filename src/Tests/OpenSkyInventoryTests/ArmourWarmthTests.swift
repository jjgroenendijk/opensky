// The warmth of an armour piece comes from its body part and warm or cold keywords.

import OpenSkyFormatsESM
@testable import OpenSkyInventory
import Testing

struct ArmourWarmthTests {
    @Test(arguments: [
        (["ArmorBoots"], 13), (["ClothingFeet", "Survival_ArmorWarm"], 24),
        (["ArmorCuirass", "ArmorHelmet"], 45), (["ClothingBody", "Survival_ArmorCold"], 17),
        (["ArmorGauntlets", "Survival_ArmorCold"], 7), (["Survival_ArmorWarm"], 0), ([], 0)
    ] as [(Set<String>, Int)])
    func eachBodyPartAddsItsBonus(keywords: Set<String>, points: Int) {
        #expect(ArmourWarmth.points(keywords) == points)
        #expect(keywords.isSubset(of: ArmourWarmth.keywords))
    }

    /// A worn piece counts once, however many of the slots it covers.
    @Test func theChangeTakesAwayWhatTheItemReplaces() {
        let hood = (slots: BodySlots(rawValue: 0b0011), points: 29)
        let ring = (slots: BodySlots(rawValue: 0b0100), points: 0)
        let slots = BodySlots(rawValue: 0b0011)
        #expect(ArmourWarmth.change(points: 18, slots: slots, worn: [hood, ring]) == -11)
        #expect(ArmourWarmth.change(points: 18, slots: slots, worn: [ring]) == 18)
    }
}
