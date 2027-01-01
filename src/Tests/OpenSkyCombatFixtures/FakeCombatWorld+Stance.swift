// What a fighter's body does now: its block, kill move, seat, and drawn weapon.

public import OpenSkyActorsInterface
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

    public func combatGraphTook(_ event: String, on _: ReferenceKey) -> Bool? {
        tookEvents[event]
    }

    public func combatDrawClip(
        of actor: ReferenceKey, isSheathing _: Bool, after _: String?
    ) -> WeaponDrawClip {
        drawClips[actor] ?? .missing
    }

    public func combatHoldPlace(of key: ReferenceKey) -> CombatHoldPlace? {
        holdPlaces[key]
    }

    public func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
        packageWeaponDrawn
    }
}
