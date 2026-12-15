public import QuartzCore

/// What the world adapters use of `SteppedWallClock`.
public protocol SteppedWallClockPort: AnyObject {
    var frame: Int { get }
    func freeze()
    var isFrozen: Bool { get }
    var now: CFTimeInterval { get }
    var pendingSteps: Int { get }
    func requestSteps(_ count: Int, seconds: CFTimeInterval, drawn: Bool)
    /// False while the queued steps run without drawing.
    var drawsSteps: Bool { get }
    func resume()
    var scale: Double { get }
    func setScale(_ scale: Double)
}
