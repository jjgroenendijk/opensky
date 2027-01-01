public import OpenSkyMenusInterface
public import OpenSkyScriptingInterface

/// What the world adapters use of `MessageCoordinator`.
public protocol MessageCoordinatorPort: AnyObject, PapyrusPresenting {
    @discardableResult func postNotification(_ text: String) -> Bool
    @discardableResult func postWorldNotice(_ notice: WorldNotice) -> Bool
    func presentChoices(
        text: String,
        buttons: [String],
        answer: @escaping (Int) -> Void
    )
    /// Closes every box without an answer.
    func closeAll()
    func noteInputEvent(_ event: String)
    var presentation: MessageBoxPresentation? { get }
    func reloadHelpRecords()
    func route(_ event: MenuInputEvent)
    func route(_ event: MenuPointerEvent)
    /// Picks the open box's button at `row`, as a click does.
    func choose(row: Int)
    /// A letter key no menu control is bound to. False when no box took it.
    func press(letter: Character) -> Bool
    func tick(time: Double)
}
