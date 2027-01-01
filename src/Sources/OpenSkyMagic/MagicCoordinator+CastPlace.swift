// Tests the place of a cast at a location while the player holds it, for the red look of
// the HUD. See docs/skyrim/ui/hud.md#the-alert-look.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// The last test of the place the player casts at.
struct CastPlaceCheck {
    static let interval: Float = 0.2

    /// The hands that cast at a location, the one that started first in front.
    private(set) var hands: [SpellHand] = []
    private(set) var isBad = false
    private var waited: Float = 0

    /// The hand to test now, or nil between two tests.
    mutating func advance(casting: [SpellHand], delta: Float) -> SpellHand? {
        hands = hands.filter(casting.contains) + casting.filter { !hands.contains($0) }
        guard let first = hands.first else {
            self = CastPlaceCheck()
            return nil
        }
        waited += max(0, delta)
        guard waited >= Self.interval else { return nil }
        waited = 0
        return first
    }

    mutating func record(isBad: Bool) {
        self.isBad = isBad
    }
}

extension MagicCoordinator {
    /// The player holds a cast at a location where the spell cannot be placed.
    public var castsAtBadPlace: Bool {
        castingState.placeCheck.isBad
    }
}

extension MagicCoordinator.RunePlacement {
    func checkCastPlace(delta: Float) {
        let casting = SpellHand.allCases.filter { locationSpell(in: $0) != nil }
        guard
            let hand = coordinator.castingState.placeCheck.advance(casting: casting, delta: delta),
            let spell = locationSpell(in: hand)
        else { return }
        var payload = spell.payload(caster: .player)
        payload.hand = hand
        let aim = coordinator.world.aimedLocationTarget(
            within: targetLocationReach(of: spell, caster: .player), of: payload
        )
        coordinator.castingState.placeCheck.record(
            isBad: !aim.hitSomething || (payload.projectile != nil && !aim.hitFixedSurface)
        )
    }

    private func locationSpell(in hand: SpellHand) -> ResolvedSpell? {
        guard
            let caster = coordinator.caster,
            case let state = caster.state(of: hand, on: .player), state.phase.isCasting,
            let spell = state.spell.flatMap(caster.castable),
            spell.data?.delivery == .targetLocation
        else { return nil }
        return spell
    }
}
