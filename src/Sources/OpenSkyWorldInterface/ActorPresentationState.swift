import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// A model riding one skeleton bone, such as a lute during an idle.
nonisolated public struct ActorPropAttachment: Equatable, Sendable {
    /// Relative to `Data/meshes`.
    public let modelPath: String
    public let bone: String
    /// False while the object is loaded and attached but hidden.
    public var isShown: Bool

    public init(modelPath: String, bone: String, isShown: Bool = true) {
        self.modelPath = modelPath
        self.bone = bone
        self.isShown = isShown
    }
}

nonisolated public enum ActorHeadSource: Equatable, Sendable {
    /// The baked FaceGen mesh and tint, the game's own path.
    case baked
    /// The race and NPC head parts, loaded and tinted one by one.
    case assembled
}
