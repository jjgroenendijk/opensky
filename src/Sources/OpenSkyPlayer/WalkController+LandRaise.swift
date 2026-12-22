// An actor that fell under the land is put back on it. See
// docs/skyrim/ai/navigation.md#the-height-of-the-ground.

import simd

nonisolated extension WalkController {
    /// Feet deeper than this below the land no longer touch it as ground.
    static let landRaiseDepth: Float = 30

    /// Puts the feet on `land`, the land height here, when they are far below it and nothing
    /// holds the body. An actor on a cave floor stays there. Returns whether it moved them.
    @discardableResult
    public mutating func raiseToLand(_ land: Float?) -> Bool {
        guard let land, !isGrounded, land - feetPosition.z > Self.landRaiseDepth
        else { return false }
        feetPosition.z = land
        previousFeetPosition = feetPosition
        verticalVelocity = 0
        return true
    }
}
