// The side the camera of a downed player starts from
// (docs/skyrim/physics/bleedout.md#the-bleedout-camera).

import OpenSkyFormatsCore

public final class DownedCameraSides {
    private let stream = RandomStream(seed: 0xB1EED)

    public init() {}

    /// An angle of the whole turn, in radians.
    public func next() -> Float {
        stream.float(in: 0 ..< 2 * .pi)
    }
}
