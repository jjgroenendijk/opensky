// The magic of the fighters of `FakeCombatWorld`. A begun cast is charged at once, and a held
// one runs at once, so a test steps only the loop.

@testable public import OpenSkyCombat
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
@testable public import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

@MainActor
public final class FakeCombatMagic: CombatMagicWorld {
    public struct Begin {
        public let hand: SpellHand
        public let dual: Bool
        public let key: ReferenceKey
    }

    /// What each fighter could cast, shout, or drink. An item is held when the fighter's hands
    /// ready its spell.
    public var items: [ReferenceKey: [CombatMagicItem]] = [:]
    /// The fighters with a caster runtime.
    public var casters: [ReferenceKey: CombatCaster] = [:]
    public var beginsCasts = true
    public var releasesCasts = true
    public var takesShouts = true
    public var isDark = false
    public var shoutAim = CombatShoutAim()
    public var disarmable: Set<ReferenceKey> = []
    public var heldRanges: [ReferenceKey: Float] = [:]
    public var shotsOnTheirWay: Set<ReferenceKey> = []
    /// Where each fighter's spells start. Its feet without an entry.
    public var launchPoints: [ReferenceKey: SIMD3<Float>] = [:]

    public private(set) var begins: [Begin] = []
    public private(set) var releases: [(hand: SpellHand, key: ReferenceKey)] = []
    public private(set) var stops: [(hand: SpellHand, key: ReferenceKey)] = []
    public private(set) var lostPayments = 0
    public private(set) var shouts: [ReferenceKey] = []
    public private(set) var drinks: [FormID] = []

    public init() {}

    /// Gives `key` a caster with `magicka` and these items.
    public func give(_ items: [CombatMagicItem], magicka: Float, to key: ReferenceKey) {
        self.items[key] = items
        var caster = CombatCaster()
        caster.magicka = magicka
        caster.magickaMaximum = magicka
        caster.voice.isReady = true
        casters[key] = caster
    }

    func hold(_ set: CombatHeldSet, on key: ReferenceKey) {
        casters[key]?.readied = set.spells
    }

    public func facts(of key: ReferenceKey, against _: ReferenceKey) -> CombatMagicFacts {
        var facts = CombatMagicFacts()
        guard let caster = casters[key] else { return facts }
        facts.magicka = caster.magicka
        facts.magickaMaximum = caster.magickaMaximum
        facts.magickaRegeneration = caster.magickaRegeneration
        facts.staffCharge = caster.staffCharge
        facts.isReanimated = caster.isReanimated
        facts.items = (items[key] ?? []).map { item in
            var item = item
            let hands = caster.readied.filter { $0.value == item.spell }.keys
            item.heldIn.formUnion(CombatEquipmentSlots(hands.map(CombatEquipmentSlots.init)))
            return item
        }
        return facts
    }

    public func caster(of key: ReferenceKey) -> CombatCaster? {
        casters[key]
    }

    public func refreshed(
        _ item: CombatMagicItem, of key: ReferenceKey, against _: ReferenceKey
    ) -> CombatMagicItem {
        items[key]?.first { $0.item == item.item } ?? item
    }

    public func isDark(for _: ReferenceKey) -> Bool {
        isDark
    }

    public func shoutAim(of _: ReferenceKey, with _: ReferenceKey) -> CombatShoutAim {
        shoutAim
    }

    public func canBeDisarmed(_ key: ReferenceKey) -> Bool {
        disarmable.contains(key)
    }

    public func heldRange(of key: ReferenceKey) -> Float? {
        heldRanges[key]
    }

    public func hasShotOnItsWay(to key: ReferenceKey) -> Bool {
        shotsOnTheirWay.contains(key)
    }

    public func aimPoint(of line: CombatFireLine) -> SIMD3<Float> {
        line.target.feet
    }

    public func launchPoint(of line: CombatFireLine) -> SIMD3<Float> {
        launchPoints[line.shooter.key] ?? line.shooter.feet
    }

    public func begin(in hand: SpellHand, dual: Bool, by key: ReferenceKey) -> Bool {
        begins.append(Begin(hand: hand, dual: dual, key: key))
        guard beginsCasts, let caster = casters[key] else { return false }
        let isHeld = items[key]?.first { $0.spell == caster.readied[hand] }?.isConcentration
        casters[key]?.phases[hand] = isHeld == true ? .concentrating : .ready
        return true
    }

    public func release(in hand: SpellHand, by key: ReferenceKey) -> Bool {
        releases.append((hand, key))
        casters[key]?.phases[hand] = .idle
        return releasesCasts
    }

    public func stop(in hand: SpellHand, by key: ReferenceKey, losesPayment: Bool) {
        stops.append((hand, key))
        lostPayments += losesPayment ? 1 : 0
        casters[key]?.phases[hand] = .idle
    }

    public func shout(_ spell: ReferenceKey, by _: ReferenceKey) -> Bool {
        shouts.append(spell)
        return takesShouts
    }

    public func drink(_ item: FormID, by _: ReferenceKey) -> Bool {
        drinks.append(item)
        return true
    }
}
