public import OpenSkyFormatsCore

/// What the world adapters use of `CellSceneComposition`.
public protocol CellSceneCompositionPort {
    associatedtype CellScene: CellScenePort
    var cells: [CellCoordinate: CellScene] { get }
    /// The stored maximum height under `position`; nil outside the resident cells.
    func maxHeight(at position: SIMD2<Float>) -> Float?
    /// The box around the resident cells' drawn objects; nil when none drew anything.
    func composedBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)?
}
