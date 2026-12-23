// What a fighter's body does now: its block, kill move, seat, and drawn weapon.

public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension FakeCombatWorld {
    public func combatBlock(of key: ReferenceKey) -> MeleeBlockKind? {
        blocks[key]
    }

    public func combatIsInKillMove(_ actor: ReferenceKey) -> Bool {
        inKillMove.contains(actor)
    }

    public func combatUsesFurniture(_ actor: ReferenceKey) -> Bool {
        furnitureUsers.contains(actor)
    }

    public func combatGraphIsEquipping(_ actor: ReferenceKey) -> Bool {
        equipping.contains(actor)
    }

    public func combatHoldPlace(of key: ReferenceKey) -> CombatHoldPlace? {
        holdPlaces[key]
    }

    public func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
        packageWeaponDrawn
    }
}
