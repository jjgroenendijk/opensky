// The shout loop of an NPC fighter (docs/skyrim/combat/npc-shouts.md).

/// What one pass of the shout loop reads.
nonisolated struct CombatShoutInputs {
    let item: CombatMagicItem
    /// The graph's voice is ready, the recovery is over, and the actor does not stagger.
    var isReady = true
    var passes = true
    var isInRange = true
    var isInSight = true
    /// A hand runs a cast, one that is held ready included.
    var isHandCasting = false
    /// The voice cast runs now.
    var isShouting = false
    /// In the air or in a move between the air and the ground.
    var isFlying = false
    var offensive: Float = 0
}

nonisolated struct CombatShoutLoop: Equatable {
    static let waitSeconds: Float = 1
    static let normalAngle: Float = 15 * .pi / 180
    /// The widest cone counts this much to each side.
    static let widestAngle: Float = 90 * .pi / 180
    static let movingSpeed: Float = 5

    private(set) var wait: Float = 0
    private(set) var isShouting = false

    /// One step. True when the shout must start.
    mutating func step(
        by seconds: Float, _ inputs: CombatShoutInputs, aims: () -> Bool, roll: () -> Float
    ) -> Bool {
        if isShouting {
            guard !inputs.isShouting else { return false }
            isShouting = false
            let cast = CombatCastInputs(shout: inputs)
            wait = max(Self.waitSeconds, CombatHandCast.waitAfter(cast, roll: roll))
            return false
        }
        wait -= seconds
        guard wait <= 0 else { return false }
        wait = CombatHandCast.retrySeconds
        let chance = inputs.isFlying
            ? 1 : CombatHandCast.chance(of: inputs.item, offensive: inputs.offensive)
        guard roll() < chance, inputs.isReady, !inputs.isShouting else { return false }
        let isSeen = inputs.item.targetsSelf || inputs.isInSight
        guard inputs.isInRange, isSeen, inputs.passes, !inputs.isHandCasting else { return false }
        return !inputs.item.needsAim || aims()
    }

    /// A step in which no pass is due.
    mutating func pass(_ seconds: Float) {
        wait -= seconds
    }

    mutating func began() {
        isShouting = true
    }

    /// The angle to each side a shouter aims within. A race that casts along its magic node
    /// has the cone of its head.
    static func aimAngle(
        alignsWithNode: Bool, tracksHead: Bool, headingMaximum: Float, speed: Float
    ) -> Float {
        guard alignsWithNode, tracksHead, headingMaximum.isFinite else { return normalAngle }
        let half = headingMaximum * (speed >= movingSpeed ? 0.5 : 0.9)
        return min(max(half, normalAngle), widestAngle)
    }
}

nonisolated extension CombatCastInputs {
    fileprivate init(shout: CombatShoutInputs) {
        self.init(item: shout.item)
        offensive = shout.offensive
    }
}

/// The potion loop of an NPC fighter (docs/skyrim/combat/npc-potions.md#how-often).
nonisolated struct CombatPotionLoop: Equatable {
    static let drinkSeconds: Float = 3

    private(set) var wait: Float = 0

    /// One step. True when the fighter may drink now.
    mutating func isDue(after seconds: Float) -> Bool {
        wait -= seconds
        guard wait <= 0 else { return false }
        wait = CombatHandCast.retrySeconds
        return true
    }

    mutating func drank() {
        wait = Self.drinkSeconds
    }
}
