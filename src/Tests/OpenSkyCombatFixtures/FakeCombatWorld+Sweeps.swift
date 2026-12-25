public import OpenSkyCombat
public import OpenSkyFormatsESM

extension FakeCombatWorld {
    public func combatSweeps(_ blow: CombatBlow) -> Bool {
        sweepers.contains(blow.attacker)
    }

    public func noteGrips(of attacker: ReferenceKey) {
        notedGrips.append(attacker)
    }

    public func strikeSurface(_ swing: SurfaceSwing) -> ReferenceKey? {
        surfaceSwings.append(swing)
        return struckObject
    }

    public func isGhost(_ key: ReferenceKey) -> Bool {
        ghosts.contains(key)
    }
}
