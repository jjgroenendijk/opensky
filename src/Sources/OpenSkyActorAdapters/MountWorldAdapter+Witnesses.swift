import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import simd

/// Witnesses that forward to the narrow parts of `MountWorldAdapter`.
extension MountWorldAdapter {
    public func mountRefusal(of key: ReferenceKey) -> MountRefusal? {
        let decision = MountRules.decide(mountCandidate(key), isRiding: mounts.isActive)
        guard case let .refuse(reason) = decision else { return nil }
        return reason
    }

    public func lockCandidates() -> [ReferenceKey] {
        dragonRiding.lockCandidates()
    }

    public func switchCandidates() -> [ReferenceKey] {
        dragonRiding.switchCandidates()
    }

    public func allowsFlyingMountLandingRequests() -> Bool {
        dragonRiding.allowsFlyingMountLandingRequests()
    }

    public func livingActorFeet(_ key: ReferenceKey) -> SIMD3<Float>? {
        dragonRiding.livingActorFeet(key)
    }
}
