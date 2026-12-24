// The warmth number of an armour card in survival mode.
// See docs/skyrim/ui/item-card.md#warmth.

import OpenSkyFormatsESM

nonisolated public enum ArmourWarmth {
    private static let warmKeyword = "Survival_ArmorWarm"
    private static let coldKeyword = "Survival_ArmorCold"

    private struct Part {
        let armour: String
        let clothing: String
        let normal: Int
        let warm: Int
        let cold: Int
    }

    private static let parts = [
        Part(armour: "ArmorCuirass", clothing: "ClothingBody", normal: 27, warm: 54, cold: 17),
        Part(armour: "ArmorHelmet", clothing: "ClothingHead", normal: 18, warm: 29, cold: 8),
        Part(armour: "ArmorGauntlets", clothing: "ClothingHands", normal: 13, warm: 24, cold: 7),
        Part(armour: "ArmorBoots", clothing: "ClothingFeet", normal: 13, warm: 24, cold: 7)
    ]

    /// The editor IDs of the keywords the number depends on.
    public static let keywords = parts.flatMap { [$0.armour, $0.clothing] }
        + [warmKeyword, coldKeyword]

    static func points(_ keywords: Set<String>) -> Int {
        parts.filter { keywords.contains($0.armour) || keywords.contains($0.clothing) }
            .map { part in
                if keywords.contains(warmKeyword) {
                    part.warm
                } else if keywords.contains(coldKeyword) {
                    part.cold
                } else {
                    part.normal
                }
            }
            .reduce(0, +)
    }

    /// `points` of an item over `slots`, less those of each worn piece that shares a slot.
    static func change(
        points: Int, slots: BodySlots, worn: [(slots: BodySlots, points: Int)]
    ) -> Int {
        points - worn.filter { $0.slots.overlaps(slots) }.map(\.points).reduce(0, +)
    }
}
