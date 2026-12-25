// UseWeapon: walk to the use location, then attack in barrages with a pause after each
// (docs/skyrim/ai/use-weapon-procedure.md).

public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// One attack a UseWeapon procedure asks for.
nonisolated public struct PackageWeaponUse: Equatable, Sendable {
    /// The weapon input; target kind 6 is the item in the hand.
    public var weapon: Package.Target?
    public var target: ReferenceKey?
    public var options: WeaponUseOptions = []
    /// The head follows the target.
    public var headtracks = false
    /// The last attack of the last barrage.
    public var isLast = false

    public init(weapon: Package.Target?, target: ReferenceKey?) {
        self.weapon = weapon
        self.target = target
    }
}

/// How often a UseWeapon procedure attacks.
nonisolated struct WeaponBarrages: Equatable, Sendable {
    var neverEnds = false
    /// "End after this many Barrages".
    var limit = 1
    /// Attacks in one barrage, the maximum not included; nil without "Pause between Barrages?".
    var size: (minimum: Int, maximum: Int)?
    var pause: (minimum: Float, maximum: Float) = (0, 0)

    static func == (left: Self, right: Self) -> Bool {
        left.neverEnds == right.neverEnds && left.limit == right.limit
            && left.size?.minimum == right.size?.minimum
            && left.size?.maximum == right.size?.maximum && left.pause == right.pause
    }
}

nonisolated struct WeaponBarrageProgress: Equatable, Sendable {
    var done = 0
    var attacksLeft = 0
}

nonisolated extension PackageProcedureMachine {
    /// At the use location.
    mutating func startBarrages() -> [PackageProcedureCommand] {
        guard setup.barrages.neverEnds || barrage.done < setup.barrages.limit else {
            state = .complete
            return []
        }
        return attackWithWeapon()
    }

    /// The next attack of the barrage, or the first of a new one.
    mutating func attackWithWeapon() -> [PackageProcedureCommand] {
        if barrage.attacksLeft <= 0 {
            barrage.attacksLeft = nextBarrageSize()
        }
        guard var use = setup.weaponUse else {
            state = .failed
            return []
        }
        use.weapon = setup.selector
        use.target = setup.targets.first
        use.isLast = barrage.attacksLeft == 1 && !setup.barrages.neverEnds
            && barrage.done + 1 >= setup.barrages.limit
        return act(.useWeapon(use))
    }

    mutating func weaponAnswered(_ result: PackageActionResult) -> [PackageProcedureCommand] {
        switch result {
        case let .retry(seconds):
            state = .preparing(secondsRemaining: seconds)
            return []
        case .done:
            barrage.attacksLeft -= 1
            return barrage.attacksLeft > 0 ? attackWithWeapon() : endBarrage()
        default:
            state = .failed
            return []
        }
    }

    private mutating func endBarrage() -> [PackageProcedureCommand] {
        barrage.done += 1
        guard setup.barrages.neverEnds || barrage.done < setup.barrages.limit else {
            state = .complete
            return []
        }
        guard setup.barrages.size != nil else { return attackWithWeapon() }
        let pause = setup.barrages.pause
        let unit = Float(random.next() & 0xFFFF) / Float(UInt16.max)
        state = .preparing(secondsRemaining: pause.minimum + unit * (pause.maximum - pause.minimum))
        return []
    }

    private mutating func nextBarrageSize() -> Int {
        guard let size = setup.barrages.size else { return 1 }
        guard size.maximum > size.minimum else { return size.minimum }
        return size.minimum + Int(random.next() % UInt64(size.maximum - size.minimum))
    }
}

extension PackageProcedureInputs {
    /// The positions of the UseWeapon switches and counts in the `PKC2` list.
    private enum WeaponInput {
        static let switches: [(position: Int, option: WeaponUseOptions)] = [
            (3, .alwaysHits), (7, .dealsNoDamage), (8, .holdsWhenBlocked), (15, .aimsOnly),
            (16, .powerAttacksOnly)
        ]
        static let neverEnds = 4
        static let pauses = 5
        static let minimumPause = 9
        static let maximumPause = 10
        static let barrages = 11
        static let minimumAttacks = 12
        static let maximumAttacks = 13
        static let startsCombat = 14
        static let headtracks = 17
    }

    func weaponSetup(
        _ setup: PackageProcedureSetup,
        place: SIMD3<Float>?
    ) -> PackageProcedureSetup {
        var setup = setup
        var use = PackageWeaponUse(weapon: nil, target: nil)
        for (position, option) in WeaponInput.switches where isOn(position) {
            use.options.insert(option)
        }
        if !isOn(WeaponInput.startsCombat) {
            use.options.insert(.hidesAttacker)
        }
        use.headtracks = isOn(WeaponInput.headtracks)
        setup.weaponUse = use
        setup.barrages.neverEnds = isOn(WeaponInput.neverEnds)
        setup.barrages.limit = integer(WeaponInput.barrages)
        if isOn(WeaponInput.pauses) {
            setup.barrages.size = (
                integer(WeaponInput.minimumAttacks), integer(WeaponInput.maximumAttacks)
            )
            setup.barrages.pause = (
                number(at: WeaponInput.minimumPause) ?? 0, number(at: WeaponInput.maximumPause) ?? 0
            )
        }
        // The actor walks to the use location, never to the target.
        setup.destination = place
        setup.walks = place != nil
        setup.lacksPlace = setup.lacksPlace || place == nil
        return setup
    }

    private func isOn(_ position: Int) -> Bool {
        (number(at: position) ?? 0) != 0
    }

    private func integer(_ position: Int) -> Int {
        number(at: position).flatMap { Int(exactly: $0.rounded()) } ?? 0
    }
}
