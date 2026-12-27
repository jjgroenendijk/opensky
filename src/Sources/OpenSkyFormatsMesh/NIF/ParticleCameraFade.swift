// The alpha a particle keeps by its distance to the camera. Rules:
// docs/skyrim/rendering/particles.md#size-and-camera-fade.

nonisolated extension ParticleSystemDefinition {
    /// The least alpha that a system with rotation angles draws.
    public static let leastTurnedAlpha: Float = 0.05

    /// 1 between the far start and the near start of `cameraFade`, and 0 past either end.
    public func cameraAlpha(at distance: Float) -> Float {
        let (farEnd, farStart) = (cameraFade.x, cameraFade.y)
        let (nearStart, nearEnd) = (cameraFade.z, cameraFade.w)
        var alpha: Float = 1
        if farStart > 0, distance > farStart {
            alpha = farEnd > farStart ? max(1 - (distance - farStart) / (farEnd - farStart), 0) : 0
        }
        if nearStart > nearEnd, distance < nearStart {
            alpha *= max((distance - nearEnd) / (nearStart - nearEnd), 0)
        } else if distance < nearEnd {
            alpha = 0
        }
        return alpha
    }
}
