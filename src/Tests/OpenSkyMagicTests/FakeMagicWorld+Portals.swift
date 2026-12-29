// The portals and the touch of the fake magic world.

import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import simd

struct FakePortalLog {
    /// The actor in front of each caster.
    var touchTargets: [ReferenceKey: ReferenceKey] = [:]
    /// The portals of the save, and how far each art was moved on.
    var saved: [KeptSummonPortal] = []
    var skipped: [Int: Float] = [:]
}

extension FakeMagicWorld {
    var touchTargets: [ReferenceKey: ReferenceKey] {
        get { portalLog.touchTargets }
        set { portalLog.touchTargets = newValue }
    }

    func touchTarget(of caster: ReferenceKey) -> ReferenceKey? {
        touchTargets[caster]
    }

    func skipSummonPortal(_ artID: Int, by seconds: Float) {
        portalLog.skipped[artID] = seconds
    }

    func keepPortal(_ portal: KeptSummonPortal, isOpen: Bool) {
        portalLog.saved.removeAll { $0 == portal }
        if isOpen {
            portalLog.saved.append(portal)
        }
    }

    func savedPortals() -> [KeptSummonPortal] {
        portalLog.saved
    }
}
