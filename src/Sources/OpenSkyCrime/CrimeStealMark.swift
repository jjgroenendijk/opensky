// Which rows of a container list show their name in red. The mark is no theft test: it also
// counts friendship with an owner that is a person.
// See docs/skyrim/ui/inventory-menu.md#list-data.

import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CrimeOwnershipWorld {
    /// Whether a copy worth `value` in `container` gets the mark. `mark` is the copy's own
    /// owner. An actor owns what it carries.
    func marksTheft(of mark: ItemOwner?, value: Int32, in container: ReferenceKey) -> Bool {
        let holder: ReferenceOwner? = if
            world.references?.referenceEntry(key: container)?.placedActor != nil
        {
            actorBaseKey(of: container).map(ReferenceOwner.actor)
        } else {
            crimeOwner(of: container)
        }
        guard let holder, mark?.isPlayer != true else { return false }
        let owner = mark.flatMap(crimeOwner(of:)) ?? holder
        guard !crimeActor(.player).mayUse(owner) else { return false }
        let allowance: Int32? = switch owner {
        case let .actor(base):
            runtime?.settings.favourAllowance(forRank: playerRank(withBase: base))
        case let .faction(faction, _):
            favourAllowance(in: faction)
        }
        return allowance.map { value > $0 } ?? true
    }
}

extension CrimeCoordinator {
    public func marksTheft(
        of mark: ItemOwner?, value: Int32, in container: ReferenceKey
    ) -> Bool {
        owners.marksTheft(of: mark, value: value, in: container)
    }
}
