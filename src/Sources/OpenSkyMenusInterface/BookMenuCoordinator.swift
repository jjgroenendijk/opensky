import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF

/// A book read where it lies: the bar offers to take it.
/// The turn and scale of the placed book, which its 3D model starts its glide with.
nonisolated public struct BookGlideStart: Equatable, Sendable {
    /// Record euler angles, in radians.
    public var rotation: SIMD3<Float>
    public var scale: Float

    /// A reference without a 3D model gives no turn and scale 1.
    public init(rotation: SIMD3<Float> = .zero, scale: Float = 1) {
        self.rotation = rotation
        self.scale = scale
    }
}

public struct BookTakeOffer {
    public var isTheft: Bool
    /// The placed book, so its scripts get `OnRead`.
    public var reference: FormID?
    public var start: BookGlideStart
    public var take: () -> Void

    public init(
        isTheft: Bool, reference: FormID? = nil, start: BookGlideStart = BookGlideStart(),
        take: @escaping () -> Void
    ) {
        self.isTheft = isTheft
        self.reference = reference
        self.start = start
        self.take = take
    }
}
