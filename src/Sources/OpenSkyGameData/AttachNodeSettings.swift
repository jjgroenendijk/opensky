// The node a reference hangs from when it names an attach parent (`REFR XATR`). See
// docs/skyrim/formats/placed-references.md#attached-references.

import Foundation

nonisolated public struct AttachNodeSettings: Equatable, Sendable {
    /// `sRefAttachNodeName`.
    public var nodeName = "REF_ATTACH_NODE"

    public static let vanilla = Self()

    public init() {}

    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> Self {
        var settings = vanilla
        if let name = store.text("sRefAttachNodeName").flatMap({ text($0) }), !name.isEmpty {
            settings.nodeName = name
        }
        return settings
    }
}
