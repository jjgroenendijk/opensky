public import OpenSkyCombat
public import OpenSkyFormatsESM

/// A world without collision, so a swing has no surface to strike, and without ghosts.
@MainActor
public protocol NoSurfaceWorld: SurfaceStriking {}

extension NoSurfaceWorld {
    public func noteGrips(of _: ReferenceKey) {}

    public func strikeSurface(_: SurfaceSwing) -> ReferenceKey? {
        nil
    }

    public func isGhost(_: ReferenceKey) -> Bool {
        false
    }
}

/// A melee world without a camera, collision, stamina, or shields.
@MainActor
public protocol BareMeleeWorld: MeleeCombatWorld, NoSurfaceWorld {}

extension BareMeleeWorld {
    public var meleeView: (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        nil
    }

    public var hasMeleeStamina: Bool {
        true
    }

    public func payMeleeStamina(_: Float) {}

    public var meleeBashesWithShield: Bool {
        false
    }
}
