// The setting that names the cloth object of the cape armour. See docs/skyrim/actors/cape-cloth.md.

import Foundation

nonisolated public struct ClothSettings: Equatable, Sendable {
    /// `sVerletCape`: the object in the cape armour's model that moves as cloth.
    public var capeNode = "VampLordCapeMesh"

    public static let vanilla = Self()

    public init() {}

    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> Self {
        var settings = vanilla
        if let name = store.text("sVerletCape").flatMap({ text($0) }), !name.isEmpty {
            settings.capeNode = name
        }
        return settings
    }
}
