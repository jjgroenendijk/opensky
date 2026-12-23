public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

nonisolated public enum PackageActionResult: Equatable, Sendable {
    case done
    /// An activation was made or refused; it counts for this many of Number to Activate.
    case activated(count: Int)
    /// The world cannot do it, or it went wrong; the procedure fails.
    case failed
    /// It takes this many real seconds, such as a spoken line.
    case lasts(seconds: Float)
    /// What a find found, nearest first.
    case found([ReferenceKey])
    /// Not yet, such as an actor still turning to its target: ask again after this long.
    case retry(afterSeconds: Float)

    /// How long a spoken line lasts when its voice file gives no length.
    public static let unvoicedLineSeconds: Float = 3
}
