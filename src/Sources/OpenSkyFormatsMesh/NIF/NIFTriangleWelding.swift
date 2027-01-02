// How a contact on the edges of a compressed mesh's triangle may lean.
// See docs/skyrim/formats/nif-collision.md#welding.

/// The three edge numbers of one triangle, in the order of its stored corners: first to second,
/// second to third, third to first.
nonisolated public struct NIFTriangleWelding: Equatable, Sendable {
    /// No edge has a neighbour, so nothing is corrected.
    public static let none = Self(rawValue: 0x7FFF)
    private static let edgeMask: UInt16 = 31

    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// The value of an odd strip triangle, whose corners are stored as first, third, second and
    /// whose file order is second-third, first-second, third-first.
    init(oddStrip value: UInt16) {
        rawValue = (value >> 10 & Self.edgeMask) | (value & Self.edgeMask) << 5
            | (value >> 5 & Self.edgeMask) << 10
    }

    /// The angle to the neighbour behind `edge`, 0 to 2, in radians: 0 is flat and above 0 is an
    /// outward edge. Nil without a neighbour.
    public func angle(ofEdge edge: Int) -> Float? {
        let number = rawValue >> UInt16(edge * 5) & Self.edgeMask
        return number == Self.edgeMask ? nil : (Float(number) * 12 - 180) * .pi / 180
    }
}
