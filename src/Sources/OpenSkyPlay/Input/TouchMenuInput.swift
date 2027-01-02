// The fingers on an open menu. One finger taps and drags; two fingers zoom and turn. The
// view reports each finger by its own number, and the events go to the top menu.

public import OpenSkyMenus
import OpenSkyMenusInterface
import simd

public final class TouchMenuInput {
    private struct Finger {
        var gesture: TouchMenuGesture
        var place: SIMD2<Float>
        /// A second finger joined, so lifting this one is no tap.
        var isPaired = false
    }

    /// The fingers moved apart or together by this many wheel steps switch an item's zoom.
    private static let itemZoomSteps: Float = 1.5

    private unowned let run: GameRun
    private var menu: MenuIdentifier?
    private var fingers: [Int: Finger] = [:]
    private var pinch: TouchPinch?
    private var pinchSteps: Float = 0
    private var lastTap: SIMD2<Float>?

    public init(run: GameRun) {
        self.run = run
    }

    public func began(_ finger: Int, at point: SIMD2<Float>, in viewSize: SIMD2<Float>) {
        guard let top = run.menuMode.topMenu else { return }
        if top != menu {
            cancelAll()
            lastTap = nil
            menu = top
        }
        var gesture = TouchMenuGesture(
            style: TouchMenuPlan(menu: top).style, start: point, viewSize: viewSize
        )
        send(gesture.begin(), viewSize: viewSize)
        fingers[finger] = Finger(gesture: gesture, place: point)
        startPinch(viewSize: viewSize)
    }

    public func moved(_ finger: Int, to point: SIMD2<Float>, in viewSize: SIMD2<Float>) {
        guard run.menuMode.topMenu == menu, fingers[finger] != nil else { return }
        fingers[finger]?.place = point
        if pinch != nil {
            movePinch()
        } else if
            let actions = fingers[finger]?.gesture.move(to: point),
            fingers[finger]?.isPaired == false
        {
            send(actions, viewSize: viewSize)
        }
    }

    public func ended(_ finger: Int, in viewSize: SIMD2<Float>) {
        guard var ending = fingers.removeValue(forKey: finger) else { return }
        pinch = nil
        // The menu changed under the finger: its button still has to come up.
        guard run.menuMode.topMenu == menu, !ending.isPaired else { return }
        let isTap = !ending.gesture.isDragging
        send(ending.gesture.end(previousTap: lastTap), viewSize: viewSize)
        lastTap = isTap ? ending.gesture.start : nil
        if menu == MapMenuCoordinator.identifier, run.menuMode.topMenu == menu {
            // A cursor at the edge would go on moving the map.
            run.menuMode.routeMenuPointer(
                MenuPointerEvent(.moved, location: viewSize / 2, viewSize: viewSize)
            )
        }
    }

    public func cancelAll() {
        fingers = [:]
        pinch = nil
    }

    private func startPinch(viewSize: SIMD2<Float>) {
        guard fingers.count == 2 else { return }
        for key in fingers.keys.sorted() {
            // A drag that held the button lets it go before the pinch.
            if var finger = fingers[key], finger.gesture.isDragging {
                send(finger.gesture.end(previousTap: nil), viewSize: viewSize)
            }
            fingers[key]?.isPaired = true
        }
        let places = fingerPlaces
        pinch = TouchPinch(places.0, places.1)
        pinchSteps = 0
    }

    private var fingerPlaces: (SIMD2<Float>, SIMD2<Float>) {
        let places = fingers.sorted { $0.key < $1.key }.map(\.value.place)
        return (places.first ?? .zero, places.last ?? .zero)
    }

    private func movePinch() {
        let places = fingerPlaces
        guard let change = pinch?.move(places.0, places.1), let menu else { return }
        switch TouchMenuPlan(menu: menu).style {
        case .map:
            run.scroll(steps: change.zoom)
            run.turnMap(degrees: change.turn)
        case .items:
            pinchSteps += change.zoom
            let wantsZoom = pinchSteps > 0
            guard abs(pinchSteps) > Self.itemZoomSteps else { return }
            pinchSteps = 0
            if run.isItemZoomed != wantsZoom {
                run.dispatcher.apply(.itemZoom, .press)
            }
        case .list, .sliders, .lock, .hold, .film: break
        }
    }

    private func send(_ actions: [TouchMenuAction], viewSize: SIMD2<Float>) {
        for action in actions {
            switch action {
            case let .pointer(phase, place):
                run.menuMode.routeMenuPointer(
                    MenuPointerEvent(phase, location: place, viewSize: viewSize)
                )
            case let .input(event): run.menuMode.routeMenuInput(event)
            case let .scroll(steps): run.scroll(steps: steps)
            case let .panMap(share): run.panMap(by: share)
            }
        }
    }
}
