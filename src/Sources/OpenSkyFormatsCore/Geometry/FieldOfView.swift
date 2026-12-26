// The game's field of view number: the horizontal angle, in degrees, of a 16:9 window. Its
// vertical angle is the same at every window shape. See docs/skyrim/camera/field-of-view.md.

import Foundation

nonisolated public enum FieldOfView {
    /// The game's default for the world and for the first-person arms.
    public static let defaultNumber: Float = 80
    /// Height over width of the window the number is measured in.
    static let referenceShape: Float = 9 / 16
    static let range: ClosedRange<Float> = 1 ... 160

    /// The vertical angle in radians. Example: 80 gives 50.5 degrees.
    public static func vertical(number: Float) -> Float {
        2 * atanf(tanf(number * .pi / 360) * referenceShape)
    }

    /// The number of a vertical angle in radians.
    public static func number(vertical: Float) -> Float {
        2 * atanf(tanf(vertical / 2) / referenceShape) * 180 / .pi
    }

    /// The vertical angle after `degrees` are added to its number.
    public static func adding(degrees: Float, toVertical vertical: Float) -> Float {
        guard degrees.isFinite, degrees != 0 else { return vertical }
        let sum = number(vertical: vertical) + degrees
        return Self.vertical(number: min(max(sum, range.lowerBound), range.upperBound))
    }

    /// The number over the default, which scales fade distances and the look pitch.
    public static func factor(vertical: Float) -> Float {
        number(vertical: vertical) / defaultNumber
    }
}
