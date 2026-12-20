// The developer console window: the output above, one command line below. With the
// "Developer console" setting on, the game window's console key shows and hides it;
// `openskycli game console open` shows it too. See docs/opensky/tools/game-console.md.

import AppKit
import OpenSkyAgentControl
import OpenSkyGameData

final class ConsoleWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    /// The game window posts this when the console key is pressed.
    static let toggleRequested = Notification.Name("OpenSkyConsoleToggleRequested")

    private let coordinator: AgentControlCoordinator
    private var console: GameConsole {
        coordinator.console
    }

    private let output = NSTextView()
    private let input = NSTextField(string: "")
    private var shownEntryID = 0
    private var shownEntryCount = 0
    /// The history line Up and Down show; nil is the line being typed.
    private var recall: Int?
    private var typedLine = ""
    private var timer: Timer?

    init(coordinator: AgentControlCoordinator) {
        self.coordinator = coordinator
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 440),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: true
        )
        window.title = "OpenSky Console"
        window.setFrameAutosaveName("OpenSkyConsoleWindow")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        console.onShownChange = { [weak self] shown in self?.apply(shown: shown) }
        console.onChange = { [weak self] in self?.refreshOutput() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(toggleFromKey), name: Self.toggleRequested, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The console key does something only while the setting is on.
    static var isEnabled: Bool {
        PlayerSettingsStore(persistence: try? PlayerSettingsFile.defaultFile())
            .bool(.developerConsole)
    }

    @objc private func toggleFromKey() {
        console.toggle()
    }

    private func buildContent(in window: NSWindow) {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        output.isEditable = false
        output.isSelectable = true
        output.font = font
        output.drawsBackground = false
        output.textContainerInset = NSSize(width: 6, height: 6)
        output.isVerticallyResizable = true
        output.autoresizingMask = [.width]
        unsafe output.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.documentView = output
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        input.font = font
        input.placeholderString = "Type a command; help lists them"
        input.delegate = self
        input.focusRingType = .none
        input.translatesAutoresizingMaskIntoConstraints = false
        input.setAccessibilityIdentifier("ConsoleInputField")

        let background = NSVisualEffectView()
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.addSubview(scroll)
        background.addSubview(input)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: background.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            input.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            input.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 8),
            input.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -8),
            input.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -8)
        ])
        window.contentView = background
        window.initialFirstResponder = input
    }

    private func apply(shown: Bool) {
        guard let window else { return }
        if shown {
            refreshOutput()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(input)
            startPolling()
        } else {
            window.orderOut(nil)
            if !console.isBusy {
                stopPolling()
            }
        }
    }

    /// The close button only hides the window, so closing it never counts as the app's
    /// last window closing.
    func windowShouldClose(_: NSWindow) -> Bool {
        console.hide()
        return false
    }

    // MARK: - Polling

    private func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        coordinator.pollConsole()
        if !console.isShown, !console.isBusy {
            stopPolling()
        }
    }

    // MARK: - Output

    private func refreshOutput() {
        let entries = console.entries
        guard let storage = unsafe output.textStorage else { return }
        // Fewer entries than shown means `clear` ran; the cap trims one per new line.
        let restart = entries.count < shownEntryCount
        if restart {
            storage.setAttributedString(NSAttributedString())
            shownEntryID = 0
        }
        let fresh = entries.filter { $0.id > shownEntryID }
        guard !fresh.isEmpty || restart else { return }
        storage.beginEditing()
        for entry in fresh {
            storage.append(NSAttributedString(
                string: entry.text + "\n",
                attributes: [.font: output.font as Any, .foregroundColor: Self.colour(entry.kind)]
            ))
        }
        storage.endEditing()
        shownEntryID = entries.last?.id ?? 0
        shownEntryCount = entries.count
        output.scrollToEndOfDocument(nil)
    }

    private static func colour(_ kind: ConsoleEntry.Kind) -> NSColor {
        switch kind {
        case .input: .controlAccentColor
        case .output: .labelColor
        case .error: .systemRed
        case .info: .secondaryLabelColor
        }
    }

    // MARK: - Command line

    func control(
        _: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let line = input.stringValue
            input.stringValue = ""
            recall = nil
            coordinator.submitConsoleLine(line)
            startPolling()
        case #selector(NSResponder.moveUp(_:)):
            recallHistory(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            recallHistory(by: 1)
        case #selector(NSResponder.insertTab(_:)):
            complete()
        case #selector(NSResponder.cancelOperation(_:)):
            if console.isBusy {
                console.cancelRunning()
            } else if !input.stringValue.isEmpty {
                input.stringValue = ""
            } else {
                console.hide()
            }
        default:
            return false
        }
        textView.moveToEndOfDocument(nil)
        return true
    }

    private func recallHistory(by step: Int) {
        let history = console.history
        guard !history.isEmpty else { return }
        if recall == nil {
            typedLine = input.stringValue
        }
        let next = (recall ?? history.count) + step
        if next >= history.count {
            recall = nil
            input.stringValue = typedLine
            return
        }
        recall = max(0, next)
        input.stringValue = history[recall ?? 0]
    }

    private func complete() {
        let matches = console.completions(for: input.stringValue)
        guard let first = matches.first else { return }
        if matches.count == 1 {
            input.stringValue = first + " "
            return
        }
        let common = matches.dropFirst().reduce(first) { $0.commonPrefix(with: $1) }
        if common.count > input.stringValue.count {
            input.stringValue = common
        } else {
            console.note(matches.joined(separator: "   "))
        }
    }
}
