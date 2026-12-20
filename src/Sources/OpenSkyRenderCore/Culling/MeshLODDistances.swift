// The game's `[Display] fMeshLODLevel1FadeDist` and `fMeshLODLevel2FadeDist`: past the
// first a `BSLODTriShape` draws its coarsest level, and inside the second its finest.
// Trees have their own pair (docs/skyrim/rendering/game-world-effects.md#mesh-detail-levels).

import simd

nonisolated public struct MeshLODDistances: Equatable, Sendable {
    public static let off = Self(far: 0, near: 0, treeFar: 0, treeNear: 0)
    /// The game's fixed distances for trees.
    public static let treeFarDistance: Float = 2844
    public static let treeNearDistance: Float = 2048

    /// Past this distance a shape draws its coarsest level; 0 never does.
    public let level1: Float
    /// Past this distance a shape leaves its finest level; 0 never does.
    public let level2: Float
    public let treeFar: Float
    public let treeNear: Float

    private init(far: Float, near: Float, treeFar: Float, treeNear: Float) {
        level1 = far
        level2 = near
        self.treeFar = treeFar
        self.treeNear = treeNear
    }

    /// No distance is below the sun-shadow distance, so a shape never changes inside it.
    public init(level1: Double, level2: Double, shadowDistance: Float = 0) {
        func distance(_ value: Double) -> Float {
            value.isFinite && value > 0 ? max(Float(min(value, 1e7)), shadowDistance) : 0
        }
        self.init(
            far: distance(level1), near: distance(level2),
            treeFar: max(Self.treeFarDistance, shadowDistance),
            treeNear: max(Self.treeNearDistance, shadowDistance)
        )
    }

    /// Whether a shape with detail levels can leave its finest level.
    public func isOn(forTree isTree: Bool) -> Bool {
        isTree ? treeFar > 0 || treeNear > 0 : level1 > 0 || level2 > 0
    }

    /// 0 full detail, 1, or 2.
    public func level(distance: Float, isTree: Bool = false) -> Int {
        let (far, near) = isTree ? (treeFar, treeNear) : (level1, level2)
        if far > 0, distance > far {
            return 2
        }
        return near > 0 && distance > near ? 1 : 0
    }
}
