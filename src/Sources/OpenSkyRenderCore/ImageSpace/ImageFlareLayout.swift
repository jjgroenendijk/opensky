// The target sizes and the pass order of the image-based lens flare
// (docs/skyrim/rendering/game-screen-effects.md#image-based-lens-flare).

/// One compute pass of the flare.
nonisolated public enum ImageFlareStep: String, CaseIterable, Sendable {
    case quarter = "imageFlareQuarter"
    case threshold = "imageFlareThreshold"
    case nearWidth = "imageFlareNearWidth"
    case lateral = "imageFlareLateral"
    case farWidth = "imageFlareFarWidth"
    case nearBlurAcross = "imageFlareNearBlurAcross"
    case nearBlurDown = "imageFlareNearBlurDown"
    case farBlurDown = "imageFlareFarBlurDown"
    case farBlurAcross = "imageFlareFarBlurAcross"
    case combine = "imageFlareCombine"

    /// The kernel's name in the shader library.
    public var kernel: String {
        rawValue
    }
}

nonisolated public struct ImageFlareLayout: Equatable, Sendable {
    public struct Size: Equatable, Sendable {
        public let width: Int
        public let height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    /// Each blur chain runs its two blurs this many times.
    public static let blurRounds = 3

    /// The frame's brightest pixels and their threshold: a quarter of the frame.
    public let quarter: Size
    /// The near streak chain: a sixteenth of the width.
    public let near: Size
    /// The far streak chain: half the near width.
    public let far: Size

    public init(width: Int, height: Int) {
        let rows = max(height / 4, 1)
        quarter = Size(width: max(width / 4, 1), height: rows)
        near = Size(width: max(width / 16, 1), height: rows)
        far = Size(width: max(width / 32, 1), height: rows)
    }

    /// The blur passes of one chain in order. The near chain blurs across first, the far
    /// chain down first.
    public static func blurOrder(far: Bool) -> [ImageFlareStep] {
        let round: [ImageFlareStep] = far
            ? [.farBlurDown, .farBlurAcross] : [.nearBlurAcross, .nearBlurDown]
        return Array(repeating: round, count: blurRounds).flatMap(\.self)
    }
}
