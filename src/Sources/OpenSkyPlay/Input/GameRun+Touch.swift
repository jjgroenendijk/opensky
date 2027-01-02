// What touch adds to the input of a running game: the stick, the map under a finger, and
// the text field that opens the phone's keyboard.

import OpenSkyMenus
public import OpenSkyMenusInterface

extension GameRun {
    /// The touch stick, x to the right and y forward. It adds to a gamepad's stick.
    public var touchMove: SIMD2<Float> {
        get { session?.menuRouter.monitor.touchMove ?? .zero }
        set { session?.menuRouter.monitor.touchMove = newValue }
    }

    /// The share of the view a finger moved, x to the right and y down.
    func panMap(by share: SIMD2<Float>) {
        session?.mapMenu.drag(by: share)
    }

    func turnMap(degrees: Float) {
        session?.mapMenu.turn(yaw: degrees, pitch: 0)
    }

    /// The open item menu shows its item close up.
    var isItemZoomed: Bool {
        guard let session else { return false }
        let previews = [
            session.inventoryMenu.isOpen ? session.inventoryMenu.itemPreview.presenter
                .readout : nil,
            session.containerMenu.isOpen ? session.containerMenu.itemPreview.presenter
                .readout : nil,
            session.menuScreens.itemPreview
        ]
        return previews.contains { ($0?.zoom ?? 0) > 0.5 }
    }

    /// The text in the open name field; nil while no menu asks for text.
    public var editedText: String? {
        guard let session else { return nil }
        if session.raceMenu.isNamingToFinish || session.raceMenu.isEditingName {
            return session.raceMenu.typedName
        }
        return session.menuScreens.textEntry.isOpen ? session.menuScreens.textEntry.text : nil
    }

    /// Runs a button the screen shows beside an open menu.
    public func apply(_ command: TouchMenuButton.Command, _ phase: GameInputPhase) {
        switch command {
        case let .action(action):
            if phase == .press {
                dispatcher.apply(action, .press)
            }
        case let .input(event):
            if phase == .press {
                menuMode.routeMenuInput(event)
            }
        case let .hold(action): dispatcher.apply(action, phase)
        }
    }
}
