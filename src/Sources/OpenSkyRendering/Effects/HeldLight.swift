// A carried light in an actor's hand, such as a torch
// (docs/skyrim/formats/lighting.md#a-light-in-a-hand).

public import OpenSkyFormatsESM
public import OpenSkyRenderCore

nonisolated public struct HeldLight: Equatable, Sendable {
    public let holder: ReferenceKey
    /// The `LIGH` record's own model, flame included.
    public let model: VisualEffectModel
    public let light: RenderPointLight

    public init(holder: ReferenceKey, model: VisualEffectModel, light: RenderPointLight) {
        self.holder = holder
        self.model = model
        self.light = light
    }
}
