import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import simd

/// Where the 3D book starts its opening glide, which its close glide goes back to.
/// See docs/skyrim/ui/books.md#animation.
nonisolated public enum BookGlideStart: Equatable, Sendable {
    /// Read where it lies: the reference's record euler angles, in radians, and its scale.
    case placed(rotation: SIMD3<Float>, scale: Float)
    /// Read from a menu: the item preview's origin, turn, and scale in the interface scene.
    case preview(origin: SIMD3<Float>, turn: simd_quatf, scale: Float)

    /// A reference without a 3D model.
    public static let unplaced = Self.placed(rotation: .zero, scale: 1)
    /// A menu whose preview shows no model.
    public static let noPreview = Self.preview(
        origin: .zero, turn: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), scale: 1
    )
}

/// A book read where it lies: the bar offers to take it.
public struct BookTakeOffer {
    public var isTheft: Bool
    /// The placed book, so its scripts get `OnRead`.
    public var reference: FormID?
    public var take: () -> Void

    public init(isTheft: Bool, reference: FormID? = nil, take: @escaping () -> Void) {
        self.isTheft = isTheft
        self.reference = reference
        self.take = take
    }
}
