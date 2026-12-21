// The data scenes and the story manager read at runtime: the SCEN and SM node
// indexes. See docs/skyrim/dialogue/scenes.md and docs/skyrim/quests/story-manager.md.

import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated public struct StoryData: Sendable {
    /// Load-order SCEN index. Nil on a synthetic scene.
    public var scenes: SceneStore?
    /// Load-order SMBN, SMQN, and SMEN index.
    public var storyManager: StoryManagerStore?
    /// When NPCs start random conversations.
    public var social: SocialSettings

    public init(
        scenes: SceneStore? = nil,
        storyManager: StoryManagerStore? = nil,
        social: SocialSettings = .documentedDefaults
    ) {
        self.scenes = scenes
        self.storyManager = storyManager
        self.social = social
    }

    /// - Parameter plugins: the active plugins, lowest priority first.
    static func load(
        plugins: [(name: String, file: ESMFile)],
        settings: GameSettingStore? = nil
    ) -> StoryData {
        StoryData(
            scenes: SceneStore(plugins: plugins),
            storyManager: StoryManagerStore(plugins: plugins),
            social: settings.map(SocialSettings.resolve(store:)) ?? .documentedDefaults
        )
    }
}
