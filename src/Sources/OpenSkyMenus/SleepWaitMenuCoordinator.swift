// The wait menu and the rest menu a bed opens. The movie owns the hours slider; the
// world passes the game time. See docs/skyrim/world/sleep-wait.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyFormatsSWF
public import OpenSkyMenusInterface

/// What the sleep and wait menu needs from the app.
public protocol SleepWaitWorld: MenuScreenWorld {
    /// The date line, such as "Sundas, 1:00 PM, 17th of Last Seed, 4E 201"; nil without a game.
    var gameDateText: String? { get }
    /// The game's reason the player cannot rest or wait now; nil allows it. `bed` is
    /// the bed the player used, nil for the wait key.
    func restRefusal(sleeping: Bool, bed: FormID?) -> String?
    /// The player accepted `hours`: the save, and a sleep's fade and script event.
    func beginRest(hours: Int, sleeping: Bool)
    /// Moves the game on by one step of `RestTimeSteps`.
    func passRestStep()
    /// The menu closed after `hoursPassed` counted hours.
    func endRest(hoursPassed: Int, sleeping: Bool, interrupted: Bool)
}

public final class SleepWaitMenuCoordinator: MenuScreen<SleepWaitMovieEvent> {
    public static let identifier: MenuIdentifier = "Sleep/Wait Menu"
    /// The slider's range in the vanilla movie.
    public static let hours = 1 ... 24
    static let hint = "A/D: hours   E or Enter: wait   Esc: cancel"

    public private(set) var isSleeping = false
    /// The hours the text panel shows; the movie keeps its own slider.
    public private(set) var chosenHours = 1
    /// Set from the accept until the menu closes.
    private(set) var countdown: RestCountdown?
    private var lastTick: Double?
    private weak var world: (any SleepWaitWorld)?

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any SleepWaitWorld)? = nil
    ) {
        self.world = world
        super.init(
            identifier: Self.identifier, movieReadsKeys: true, menuMode: menuMode,
            layer: (movies, hud), world: world
        )
    }

    /// Opens the menu, or shows the game's refusal and stays shut.
    @discardableResult
    public func open(sleeping: Bool, bed: FormID? = nil) -> Bool {
        guard !isOpen else { return false }
        guard let world, let date = world.gameDateText else {
            lastResult = "Not opened: no game"
            return false
        }
        if let refusal = world.restRefusal(sleeping: sleeping, bed: bed) {
            lastResult = "Refused: \(refusal)"
            notify(refusal)
            return false
        }
        isSleeping = sleeping
        chosenHours = Self.hours.lowerBound
        lastResult = sleeping ? "Rest menu open" : "Wait menu open"
        present(
            path: SleepWaitMenuMovieBridge.moviePath,
            prepare: { [weak self] runtime in
                SleepWaitMenuMovieBridge.prepare(runtime: runtime) { self?.movie.post($0) }
            },
            activate: { runtime in
                SleepWaitMenuMovieBridge.activate(runtime: runtime, sleeping: sleeping, date: date)
            }
        )
        return true
    }

    /// An actor turned on the player, which ends a running rest.
    public func stopRest() {
        countdown?.stop()
    }

    override public func tick(now: Double) {
        let elapsed = lastTick.map { max(0, now - $0) } ?? 0
        lastTick = now
        passTime(elapsed)
        super.tick(now: now)
    }

    private func passTime(_ seconds: Double) {
        guard case let .step(endsHour)? = countdown?.advance(seconds) else { return }
        world?.passRestStep()
        guard endsHour, let left = countdown?.hoursLeft else { return }
        guard left > 0 else {
            close()
            return
        }
        chosenHours = left
        publish()
        movie.publish { SleepWaitMenuMovieBridge.moveSlider(by: -1, runtime: $0) }
    }

    /// A close before the last hour interrupts the rest.
    override func didClose() {
        guard let countdown else { return }
        self.countdown = nil
        let passed = countdown.hoursPassed
        let interrupted = countdown.isStopped || countdown.hoursLeft > 0
        world?.endRest(hoursPassed: passed, sleeping: isSleeping, interrupted: interrupted)
        lastResult = "\(isSleeping ? "Rested" : "Waited") \(passed) h"
            + (interrupted ? ", interrupted" : "")
    }

    override func handleKey(_ event: MenuInputEvent) {
        guard countdown == nil || event == .button(.cancel) else { return }
        switch event {
        case .move(.left), .move(.down): chosenHours = max(Self.hours.lowerBound, chosenHours - 1)
        case .move(.right), .move(.up): chosenHours = min(Self.hours.upperBound, chosenHours + 1)
        case .button(.accept): handle(.wait(hours: chosenHours))
        case .button(.cancel): handle(.cancel)
        case .button(.xButton), .button(.yButton), .button(.leftEquip), .button(.equip), .pointer,
             .release,
             .activate: return
        }
    }

    override func handle(_ event: SleepWaitMovieEvent) {
        switch event {
        case let .wait(hours):
            guard countdown == nil else { return }
            let clamped = min(max(hours, Self.hours.lowerBound), Self.hours.upperBound)
            chosenHours = clamped
            countdown = RestCountdown(hours: clamped)
            world?.beginRest(hours: clamped, sleeping: isSleeping)
        case .cancel:
            lastResult = "Cancelled"
            close()
        }
    }

    override func publishMovie(_ runtime: SWFMovieRuntime) {
        SleepWaitMenuMovieBridge.publish(
            sleeping: isSleeping, date: world?.gameDateText ?? "", runtime: runtime
        )
    }

    override var panel: MenuTextPanel {
        MenuTextPanel(
            title: isSleeping ? "Rest how long?" : "Wait how long?",
            lines: [world?.gameDateText ?? "", "\(chosenHours) h"],
            selection: 1,
            hint: Self.hint
        )
    }
}
