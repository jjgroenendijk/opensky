public import OpenSkyScriptingInterface

/// What the world adapters use of `ScriptCoordinator`.
public protocol ScriptPort: AnyObject {
    associatedtype PapyrusWorldRuntime: PapyrusWorldRuntimePort
    associatedtype PapyrusWorldStateBridge: PapyrusWorldStateBridgePort
    func advance(delta: Float, realTime: Float?)
    func advanceRestStep()
    var bridge: PapyrusWorldStateBridge? { get }
    func reportSleepStart(start: Double, end: Double)
    func reportSleepStop(interrupted: Bool)
    func loadScripts(of instances: [PapyrusInstanceState], calls: PapyrusCallSnapshot) async
    func restore(
        instances: [PapyrusInstanceState], timers: [PapyrusTimerState], calls: PapyrusCallSnapshot
    )
    var runtime: PapyrusWorldRuntime? { get }
    var scriptsSnapshot: ScriptsSnapshot { get }
    func advanceMenuTime(delta: Float)
}

extension ScriptPort {
    /// Ends the wait of the script call behind `token`; false without a running script world.
    @discardableResult public func answer(_ token: UInt64, returning value: PapyrusValue) -> Bool {
        runtime?.scheduler.answer(token, returning: value) ?? false
    }
}
