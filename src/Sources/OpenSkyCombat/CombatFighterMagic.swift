// The spells, scrolls, and staffs in the hands of one NPC fighter, its shout, and its potion,
// with the state of their loops (docs/skyrim/combat/npc-casting.md#two-hands).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface

nonisolated struct CombatFighterMagic: Equatable {
    /// Where a restore came from.
    enum Place: Equatable {
        case hand(SpellHand)
        case voice
        case potion
    }

    struct Hand: Equatable {
        var item: CombatMagicItem
        var cast = CombatHandCast()
        /// How long the way to the target has been blocked, for a spell with a large blast.
        var line = BlockedFireLine()
        /// Whether the newest test of the line aimed at the normal point, which the cast keeps.
        var aimsNormally = false
        /// The point the newest clear test aimed at, which the cast copies.
        var aim: SIMD3<Float>?
        /// How long the release takes until the spell leaves. Nil until the graph can tell.
        var releaseSeconds: Float?
        /// What the item gave back since it came in the hand or last started the pause.
        var restored: Float = 0

        /// The sum, with what a held cast under way gave so far.
        var restoredNow: Float {
            restored + item.restores * cast.runningSeconds
        }
    }

    private(set) var hands: [SpellHand: Hand] = [:]
    private(set) var shout: CombatMagicItem?
    private(set) var potion: CombatMagicItem?
    var shoutLoop = CombatShoutLoop()
    /// From the start of the shout until its spell leaves.
    var shoutReleaseSeconds: Float = 0
    var potionLoop = CombatPotionLoop()
    private(set) var pauses: [CombatMagicKind: Float] = [:]
    /// What the shout and the potion gave back, counted as `Hand.restored` is.
    private var voiceRestored: Float = 0
    private var potionRestored: Float = 0
    /// Whether the newest look found a dangerous projectile, and the seconds to the next one.
    private(set) var isShotComing = false
    private var untilShotLook: Float = 0
    var secondsSinceThreat: Float = .infinity

    /// The hands whose item casts, so they swing no weapon.
    var castingHands: Set<SpellHand> {
        Set(hands.keys)
    }

    /// The spell in a hand that is aimed at the target to hurt it.
    var aimedAttack: ReferenceKey? {
        [SpellHand.right, .left].compactMap { hands[$0]?.item }
            .first { $0.use.kind == .attack && $0.needsAim }?.spell
    }

    /// The dead body that a cast under way raises.
    var corpse: ReferenceKey? {
        hands.values.first { $0.cast.isCasting && $0.item.use.kind == .reanimate }?.item.corpse
    }

    /// The hand that lets go now aims at the normal point, because its way was blocked.
    var aimsNormally: Bool {
        releasingHand?.aimsNormally ?? false
    }

    var aimPoint: SIMD3<Float>? {
        releasingHand?.aim
    }

    /// The delay of the spell that aims until it leaves: a shout, or the cast a hand keeps up.
    var liveReleaseSeconds: Float {
        let running = hands.values.first { $0.cast.isCasting && $0.item.isConcentration }
        return shoutLoop.isShouting ? shoutReleaseSeconds : running?.releaseSeconds ?? 0
    }

    private var releasingHand: Hand? {
        hands.values.first { $0.cast.stage == .releasing } ?? hands.values.first
    }

    var isHandCasting: Bool {
        hands.values.contains { $0.cast.isCasting }
    }

    var isWarding: Bool {
        hands.values.contains { $0.item.use.kind == .ward } || shout?.use.kind == .ward
    }

    var isEmpty: Bool {
        hands.isEmpty && shout == nil && potion == nil
    }

    /// What `state assist` shows of each chosen item.
    func readout(of actor: ReferenceKey) -> [CombatAssistReadout.Magic] {
        func row(_ item: CombatMagicItem, _ place: String, casts: Bool) -> CombatAssistReadout
            .Magic
        {
            .init(
                actor: actor, place: place, spell: item.spell, use: item.use.kind.rawValue,
                isCasting: casts
            )
        }
        let held = [(SpellHand.right, "right"), (.left, "left")].compactMap { hand, place in
            hands[hand].map { row($0.item, place, casts: $0.cast.isCasting) }
        }
        return held + [
            shout.map { row($0, "voice", casts: shoutLoop.isShouting) },
            potion.map { row($0, "potion", casts: false) }
        ].compactMap(\.self)
    }

    mutating func advance(by seconds: Float) {
        secondsSinceThreat += seconds
        untilShotLook -= seconds
        for hand in hands.keys {
            hands[hand]?.line.pass(seconds)
        }
        pauses = pauses.mapValues { $0 - seconds }.filter { $0.value > 0 }
    }

    /// Takes the items of a new choice. A hand with another item starts a fresh loop.
    /// - Returns: the hands whose cast the change breaks off.
    mutating func take(_ items: [CombatMagicItem], holding set: CombatHeldSet) -> [SpellHand] {
        var broken: [SpellHand] = []
        for hand in SpellHand.allCases {
            let new = items.first { set.holds($0, in: hand) }
            guard hands[hand]?.item.item != new?.item else {
                if let new {
                    hands[hand]?.item = new
                }
                continue
            }
            if let old = hands[hand] {
                if old.cast.isCasting {
                    broken.append(hand)
                }
                pauseRestore(old.item.use.kind)
            }
            hands[hand] = new.map { Hand(item: $0) }
        }
        return broken
    }

    /// Looks for dangerous projectiles again when the last look is old enough.
    mutating func lookForShots(_ look: () -> Bool) {
        guard untilShotLook <= 0 else { return }
        untilShotLook = CombatMagicTest.shotLookSeconds
        isShotComing = look()
    }

    mutating func select(shout new: CombatMagicItem?, potion newPotion: CombatMagicItem?) {
        for (old, new) in [(shout, new), (potion, newPotion)] {
            if let old, old.item != new?.item {
                pauseRestore(old.use.kind)
            }
        }
        if shout?.item != new?.item, !shoutLoop.isShouting {
            shoutLoop = CombatShoutLoop()
        }
        voiceRestored = shout?.item == new?.item ? voiceRestored : 0
        potionRestored = potion?.item == newPotion?.item ? potionRestored : 0
        shout = new
        potion = newPotion
    }

    /// The item left the hand, such as a scroll that was used up.
    mutating func empty(_ hand: SpellHand) {
        if let old = hands.removeValue(forKey: hand) {
            pauseRestore(old.item.use.kind)
        }
    }

    mutating func update(_ hand: SpellHand, _ change: (inout Hand) -> Void) {
        guard var state = hands[hand] else { return }
        let before = state
        change(&state)
        if before.cast.runningSeconds > 0, state.cast.runningSeconds == 0 {
            state.restored = before.restoredNow
        }
        hands[hand] = state
    }

    mutating func resetHands() {
        for hand in hands.keys {
            update(hand) { $0.cast.reset() }
        }
    }

    // MARK: - Pauses

    /// One pause holds every restore back. A new one replaces the old, also when it is shorter.
    private mutating func pauseRestore(_ kind: CombatMagicKind) {
        guard kind.isRestore, let pause = kind.pause else { return }
        pauses[.restoreHealth] = pause
        pauses[.restoreMagicka] = pause
    }

    /// `item` was cast, shouted, or drunk.
    mutating func noteUse(of item: CombatMagicItem) {
        let kind = item.use.kind
        if kind == .script {
            pauses[kind] = item.scriptDelay
        } else if !kind.isRestore, let pause = kind.pause {
            pauses[kind] = pause
        }
    }

    /// Counts one use of a restore. Over `cap` the pause starts.
    mutating func noteRestored(_ item: CombatMagicItem, in place: Place, cap: Float) {
        guard item.use.kind.isRestore else { return }
        let amount = item.isConcentration || !item.restores.isFinite ? 0 : max(item.restores, 0)
        switch place {
        case let .hand(hand):
            hands[hand]?.restored += amount
            guard hands[hand]?.restoredNow ?? 0 > cap else { return }
            hands[hand]?.restored = 0
        case .voice:
            voiceRestored += amount
            guard voiceRestored > cap else { return }
            voiceRestored = 0
        case .potion:
            potionRestored += amount
            guard potionRestored > cap else { return }
            potionRestored = 0
        }
        pauseRestore(item.use.kind)
    }
}

nonisolated extension CombatRestoreLimits {
    func limit(of kind: CombatMagicKind) -> Float {
        kind == .restoreHealth ? health : magicka
    }
}
