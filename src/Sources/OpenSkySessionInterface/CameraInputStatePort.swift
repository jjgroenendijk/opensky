public import OpenSkyMenusInterface

/// What the world adapters use of `CameraInputState`.
public protocol CameraInputStatePort: AnyObject, CameraInputReceiving {
    func addLook(right: Float, up: Float)
    /// Mouse wheel steps; positive zooms the third-person camera in.
    func addZoom(steps: Float)
    func setAnalogMove(_ move: SIMD2<Float>)
    var invertLook: Bool { get set }
    var lookScale: Float { get set }
}
