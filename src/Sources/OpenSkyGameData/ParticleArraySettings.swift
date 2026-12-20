// The nodes a particle array never takes as sources. See
// docs/skyrim/formats/art-objects.md#particle-arrays.

import Foundation

nonisolated public struct ParticleArraySettings: Equatable, Sendable {
    /// `sParticleArrayAttachExcludeList`, split on commas only: a space stays in the name.
    public var excludedNodes: [String] = []

    public static let vanilla = Self()

    public init() {}

    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> Self {
        var settings = vanilla
        if let list = store.text("sParticleArrayAttachExcludeList").flatMap({ text($0) }) {
            settings.excludedNodes = excludedNodes(in: list)
        }
        return settings
    }

    public static func excludedNodes(in list: String) -> [String] {
        list.split(separator: ",", omittingEmptySubsequences: true).map(String.init)
    }
}
