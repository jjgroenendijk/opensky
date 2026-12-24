import Foundation

nonisolated public struct ContainerMenuControlSnapshot: Equatable, Sendable {
    /// One line per row of the active side, already formatted.
    public let entryLines: [String]
    public let selectedIndex: Int
    /// The 3D item beside the list, while its model is on screen.
    public var preview: InventoryMenuControlSnapshot.Preview?

    public init(
        entryLines: [String],
        selectedIndex: Int
    ) {
        self.entryLines = entryLines
        self.selectedIndex = selectedIndex
    }
}
