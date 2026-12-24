import Foundation

nonisolated public struct InventoryMenuControlSnapshot: Equatable, Sendable {
    /// The 3D item beside the list, while its model is on screen.
    public struct Preview: Equatable, Sendable {
        public let modelPath: String
        /// 0 at rest, 1 fully zoomed in.
        public let zoom: Float

        public init(modelPath: String, zoom: Float) {
            self.modelPath = modelPath
            self.zoom = zoom
        }
    }

    /// One line per row of the selected category, already formatted.
    public let entryLines: [String]
    public let selectedIndex: Int
    public var preview: Preview?

    public init(
        entryLines: [String],
        selectedIndex: Int
    ) {
        self.entryLines = entryLines
        self.selectedIndex = selectedIndex
    }
}
