// A sound a placed object plays where it stands, such as a light's `SNAM`.
// See docs/skyrim/formats/lighting.md.

public import OpenSkyFormatsESM

/// One placed reference whose sound should play now.
nonisolated public struct PlacedSoundSource: Equatable, Sendable {
    public var key: ReferenceKey
    /// The descriptor, in the load-order FormID space.
    public var sound: FormID
    public var position: SIMD3<Float>

    public init(key: ReferenceKey, sound: FormID, position: SIMD3<Float>) {
        self.key = key
        self.sound = sound
        self.position = position
    }
}
