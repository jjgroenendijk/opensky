// The idle fakes of a world where nobody uses furniture.

import OpenSkyConditions
import OpenSkySessionTesting

extension FakeIdlePort {
    static func standing() -> FakeIdlePort {
        let idles = FakeIdlePort()
        idles.furnitureResolution = .empty
        return idles
    }
}

extension FakeIdleWorldPort {
    static func standing() -> FakeIdleWorldPort {
        let world = FakeIdleWorldPort()
        world.idles = FakeIdlePort.standing()
        return world
    }
}
