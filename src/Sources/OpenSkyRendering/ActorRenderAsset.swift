// What the mesh library hands actor assembly: a validated skeleton, or a
// renderable model with its bounds.

public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh

nonisolated public enum ActorAssetFailure: Error, Equatable {
    case missing
    case invalid
}

nonisolated public struct ActorSkeletonAsset: Sendable {
    public let pathKey: String
    public let skeleton: NIFSkeleton
    /// The half size of the file's `BBX` bound; nil when it has none.
    public var halfExtents: SIMD3<Float>?
}

nonisolated public struct ActorRenderAsset: Sendable {
    public let model: RenderModel
    public let bounds: ModelBounds?
}

/// A head part's texture set paths, relative to `Data/textures`; nil keeps the mesh's own.
/// The colours a head part's shapes take: hair-tint shapes the hair colour, skin-tint
/// shapes the skin tone, and with `solid` its FaceGen shapes the skin tone too.
nonisolated public struct HeadPartTints: Equatable, Sendable {
    public let hair: SIMD3<Float>?
    public let skin: SIMD3<Float>?
    public let solid: Bool

    public init(hair: SIMD3<Float>?, skin: SIMD3<Float>?, solid: Bool) {
        self.hair = hair
        self.skin = skin
        self.solid = solid
    }
}

nonisolated public struct HeadPartTextures: Equatable, Sendable {
    public let diffuse: String?
    public let normal: String?
    public let detail: String?
    public let faceTint: String?

    public init(diffuse: String?, normal: String?, detail: String?, faceTint: String? = nil) {
        self.faceTint = faceTint
        self.diffuse = diffuse
        self.normal = normal
        self.detail = detail
    }
}
