public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPerceptionInterface
public import OpenSkyRenderCore

/// What the world adapters use of `PerceptionCoordinator`.
public protocol PerceptionPort: AnyObject {
    associatedtype PerceptionRuntime: PerceptionRuntimePort
    func advance(by delta: Float) -> [PerceptionCommand]
    /// Runs the next detection pass of `observer` at once, or of every actor with nil.
    func detectAgain(_ observer: ReferenceKey?)
    func appendWorldOverlay(context: WorldOverlayFrameContext, to list: inout WorldOverlayDrawList)
    func perceptionResolution() -> DetectionResolution
    var runtime: PerceptionRuntime? { get }
    /// The band `observer` is built again in, or nil when it is not on the roster.
    func perceptionBand(of observer: ReferenceKey) -> UpdateBand?
}
