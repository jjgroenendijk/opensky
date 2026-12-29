// Magic items for the suites of the NPC magic, built in code.

@testable import OpenSkyCombat
import OpenSkyFormatsESM

enum CombatMagicFixture {
    /// A spell for either hand that costs 20 `Magicka`.
    static func spell(
        _ kind: CombatMagicKind = .attack, id: UInt64 = 40, duration: Float = 0, area: Float = 0,
        rating: Float = 30
    ) -> CombatMagicItem {
        let key = ReferenceKey.generated(id)
        var item = CombatMagicItem(
            item: .spell(key), spell: key, slots: .eitherHand,
            use: CombatMagicUse(kind: kind, duration: duration, area: area), rating: rating
        )
        item.cost = 20
        return item
    }

    /// An aimed attack spell with a range of 256 to 2048 units.
    static func bolt(id: UInt64 = 41, isHeld: Bool = false) -> CombatMagicItem {
        var item = spell(.attack, id: id)
        item.needsAim = true
        item.range = .ranged(minimum: 256, maximum: 2048)
        item.isConcentration = isHeld
        return item
    }

    static func staff(_ item: FormID = FormID(0x70), cost: Float = 10) -> CombatMagicItem {
        var staff = CombatMagicItem(
            item: .staff(item), spell: .generated(70), slots: .eitherHand,
            use: CombatMagicUse(kind: .attack), rating: 30
        )
        staff.cost = cost
        return staff
    }

    static func potion(
        _ kind: CombatMagicKind = .restoreHealth, _ item: FormID = FormID(0x71)
    ) -> CombatMagicItem {
        var potion = CombatMagicItem(
            item: .potion(item), spell: .generated(71), slots: .fixed(.potion),
            use: CombatMagicUse(kind: kind), rating: 25
        )
        potion.targetsSelf = true
        potion.restores = 25
        return potion
    }

    static func shout(_ kind: CombatMagicKind = .attack) -> CombatMagicItem {
        CombatMagicItem(
            item: .shout(.generated(80)), spell: .generated(81), slots: .fixed(.voice),
            use: CombatMagicUse(kind: kind), rating: 30
        )
    }
}
