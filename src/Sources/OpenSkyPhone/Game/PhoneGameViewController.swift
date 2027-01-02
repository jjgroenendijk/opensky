// The screen of a running game: the picture, the touch controls over it, and the
// keyboard of a name field.

import MetalKit
import OpenSkyAgentAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlay
import OpenSkyScriptingInterface
import SwiftUI
import UIKit

final class PhoneGameViewController: UIViewController {
    private let run: GameRun
    private let game: PhoneGame
    private let orientation: PhoneOrientation
    private let gameView = MTKView()
    private lazy var menuInput = TouchMenuInput(run: run)
    private lazy var controls = TouchControlsView(run: run, menuInput: menuInput)
    private lazy var keyboard = MenuKeyboardView(run: run)
    private let loadingNotice = LoadingNoticeView()
    private var ticker: ScreenTicker?
    private var audioSession: PhoneAudioSession?
    private var loadWatch: PhoneLoadWatch?
    private var script = PhoneScript("")
    private var startedAt: CFTimeInterval?
    private var isAppActive = true
    private var showsGraphics = false

    init(run: GameRun, game: PhoneGame, orientation: PhoneOrientation) {
        self.run = run
        self.game = game
        self.orientation = orientation
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        for layer in [gameView, controls, keyboard] as [UIView] {
            layer.frame = view.bounds
            layer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(layer)
        }
        loadingNotice.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loadingNotice)
        NSLayoutConstraint.activate([
            loadingNotice.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingNotice.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16
            )
        ])
        // The start blocks the main thread, so the notice must be on screen before it.
        loadingNotice.notice = run.loadingNotice
        controls.isHidden = true
        keyboard.frame = .zero
        keyboard.autoresizingMask = []
        script = game.request.script
        controls.onGraphics = { [weak self] in self?.showGraphics() }
    }

    /// The game starts here, not at load: the view then has its landscape size.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        orientation.allow(.landscape, for: view.window)
        guard ticker == nil else { return }
        PhoneAudioSession.activate()
        do {
            try run.start(in: gameView, screen: self)
        } catch {
            game.end(message: error.message)
            return
        }
        ticker = ScreenTicker { [weak self] now in self?.tick(now: now) }
        audioSession = PhoneAudioSession(run: run)
        if game.request.followsHeat {
            loadWatch = PhoneLoadWatch(run: run)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appEnteredBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
    }

    func finish() {
        ticker?.stop()
        ticker = nil
        audioSession?.stop()
        audioSession = nil
        loadWatch?.stop()
        loadWatch = nil
        keyboard.resignFirstResponder()
        run.finish(in: gameView)
        UIApplication.shared.isIdleTimerDisabled = false
        orientation.allow(.allButUpsideDown, for: view.window)
    }

    /// The menus and the name field change while the game runs, so the screen follows them.
    private func tick(now: CFTimeInterval) {
        let notice = run.loadingNotice
        loadingNotice.notice = notice
        controls.isHidden = notice != nil
        controls.refresh()
        keyboard.refresh()
        let start = startedAt ?? now
        startedAt = start
        let size = SIMD2(Float(gameView.bounds.width), Float(gameView.bounds.height))
        for step in script.take(until: now - start) {
            step.run(in: run, menu: menuInput, viewSize: size)
        }
    }

    /// iOS stops a game in the background, so the player comes back to the pause menu.
    func setActive(_ isActive: Bool) {
        isAppActive = isActive
        followActivity()
    }

    /// The game stands still while the app is away, and under the graphics page.
    private func followActivity() {
        let isActive = isAppActive && !showsGraphics
        guard ticker != nil, isActive == gameView.isPaused else { return }
        gameView.isPaused = !isActive
        if isActive {
            PhoneAudioSession.activate()
            run.returnToScreen()
        } else {
            controls.releaseAll()
            run.leaveScreen(opensMenu: !showsGraphics)
        }
    }

    /// The page writes to the running game's own settings. Closing it applies them.
    private func showGraphics() {
        guard presentedViewController == nil, !showsGraphics else { return }
        let model = SettingsModel(
            store: run.playerSettingsStore, installURL: game.installURL
        )
        let page = UIHostingController(rootView: InGameGraphics(model: model) { [weak self] in
            self?.closeGraphics()
        })
        page.modalPresentationStyle = .fullScreen
        showsGraphics = true
        followActivity()
        present(page, animated: true)
    }

    private func closeGraphics() {
        dismiss(animated: true)
        showsGraphics = false
        run.applyGraphicsSettings()
        followActivity()
    }

    /// The task starts at once, because the save draws its picture before this returns. iOS
    /// gives the app some seconds more to write the save.
    @objc private func appEnteredBackground() {
        guard ticker != nil else { return }
        setActive(false)
        let app = UIApplication.shared
        var extraTime = UIBackgroundTaskIdentifier.invalid
        func end() {
            app.endBackgroundTask(extraTime)
            extraTime = .invalid
        }
        extraTime = app.beginBackgroundTask(withName: "Save the game", expirationHandler: end)
        Task.immediate {
            await run.saveBeforeSuspension()
            end()
        }
        run.stopAudio()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        run.freeMemory()
    }
}

extension PhoneGameViewController: GameScreen {
    var viewBounds: CGRect {
        gameView.bounds
    }

    var drawableSize: CGSize {
        gameView.drawableSize
    }

    var benchmarkView: (any BenchmarkViewPort)? {
        PhoneBenchmarkView(view: gameView)
    }

    func focusGame() {}
    func setMenuCursorFree(_: Bool) {}
    func placeCursor(_: SIMD2<Float>) {}
    func applyBindings(_: InputBindings) {}

    /// The call comes from inside the session, so the session goes away one turn later.
    func quitGame() {
        Task { [game] in game.end() }
    }
}

/// Calls back on the display's clock until it is stopped. It holds no owner.
private final class ScreenTicker {
    private static let rate: Float = 30
    private let onTick: (CFTimeInterval) -> Void
    private var link: CADisplayLink?

    init(onTick: @escaping (CFTimeInterval) -> Void) {
        self.onTick = onTick
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: Self.rate / 2, maximum: Self.rate, preferred: Self.rate
        )
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        onTick(link.timestamp)
    }
}
