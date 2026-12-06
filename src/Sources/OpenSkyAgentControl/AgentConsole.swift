/// The developer console as the `console` commands see it. The router holds it through this
/// protocol, because the console itself holds the router.
public protocol AgentConsole: AnyObject {
    func show()
    func hide()
    func snapshot(limit: Int) -> AgentJSON
    func submit(_ line: String, now: Double) -> Int
    func poll(now: Double)
    func result(of lineID: Int) -> ConsoleLineResult?
}
