// When the snow steps of a frame run (docs/skyrim/world/terrain.md#snow-subsurface).

nonisolated public enum SnowFrameRules {
    /// The subsurface pass runs right after the opaque draw. It needs improved snow, and a
    /// frame whose depth it can read; a scene with no snow has nothing for it to change.
    public static func runsSubsurface(
        settings: PostEffectSettings, improvedSnow: Bool, sceneHasSnow: Bool, readsDepth: Bool
    ) -> Bool {
        settings.snowSubsurface && improvedSnow && sceneHasSnow && readsDepth
    }

    /// The composite adds the snow rim and the sparkles. With neither fog nor ambient
    /// occlusion it copies the scene plainly.
    public static func compositeAddsSnow(fogged: Bool, ambientOcclusion: Bool) -> Bool {
        fogged || ambientOcclusion
    }
}
