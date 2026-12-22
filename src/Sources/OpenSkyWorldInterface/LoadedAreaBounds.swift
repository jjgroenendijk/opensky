// The boxes the local map measures: the land of the loaded grid, and the fixed collision
// bodies. See docs/skyrim/ui/local-map.md.

public import OpenSkyFormatsCore
public import OpenSkyGameData

/// Each box is measured once for each new interior and each new centre cell. A place with
/// nothing to measure keeps the old box, and is measured again.
nonisolated public struct LoadedAreaBounds: Equatable, Sendable {
    public struct Place: Equatable, Sendable {
        /// Nil in an interior.
        let worldspace: String?
        let cell: CellSceneLocation?

        public init(worldspace: String?, cell: CellSceneLocation?) {
            self.worldspace = worldspace
            self.cell = cell
        }
    }

    /// What one loaded cell adds to the boxes.
    public struct Cell: Sendable {
        let land: ModelBounds?
        let fixedBodies: ModelBounds?

        public init(land: ModelBounds?, fixedBodies: ModelBounds?) {
            self.land = land
            self.fixedBodies = fixedBodies
        }
    }

    public private(set) var land: ModelBounds?
    public private(set) var fixedBodies: ModelBounds?
    private var place: Place?

    public init() {}

    public func isMeasured(_ place: Place) -> Bool {
        self.place == place
    }

    public mutating func measure(_ place: Place, cells: [Cell]) {
        guard !isMeasured(place) else { return }
        let newLand = Self.union(cells.compactMap(\.land))
        let newBodies = Self.union(cells.compactMap(\.fixedBodies))
        guard newLand != nil || newBodies != nil else { return }
        land = newLand ?? land
        fixedBodies = newBodies ?? fixedBodies
        self.place = place
    }

    private static func union(_ boxes: [ModelBounds]) -> ModelBounds? {
        boxes.first.map { boxes.dropFirst().reduce($0) { $0.union($1) } }
    }
}
