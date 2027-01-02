// Opens the keyboard while a menu asks for a name. The bar over the keys repeats the text,
// because the keyboard covers the lower half of the menu.

import OpenSkyMenusInterface
import OpenSkyPlay
import UIKit

final class MenuKeyboardView: UIView, UIKeyInput {
    private static let barHeight: CGFloat = 48
    /// What the menus take as the Backspace key.
    private static let erase = "\u{8}"

    private let run: GameRun
    private let label = UILabel()
    private lazy var bar = makeBar()

    init(run: GameRun) {
        self.run = run
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    /// Follows the menu: the keyboard opens with its name field and closes after it.
    func refresh() {
        guard let text = run.editedText else {
            if isFirstResponder {
                resignFirstResponder()
            }
            return
        }
        label.text = text + "|"
        if !isFirstResponder {
            becomeFirstResponder()
        }
    }

    // MARK: - Keys

    var hasText: Bool {
        run.editedText?.isEmpty == false
    }

    func insertText(_ text: String) {
        if text.contains(where: \.isNewline) {
            run.dispatcher.apply(.menuAccept, .press)
        } else {
            run.type(text)
        }
        refresh()
    }

    func deleteBackward() {
        run.type(Self.erase)
        refresh()
    }

    /// A connected keyboard's Escape key cancels, as on the Mac.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.key?.keyCode == .keyboardEscape }) else {
            super.pressesBegan(presses, with: event)
            return
        }
        cancel()
    }

    override var canBecomeFirstResponder: Bool {
        true
    }

    override var inputAccessoryView: UIView? {
        bar
    }

    /// A name is not a word of the phone's language.
    var autocorrectionType: UITextAutocorrectionType {
        get { .no }
        set { _ = newValue }
    }

    var spellCheckingType: UITextSpellCheckingType {
        get { .no }
        set { _ = newValue }
    }

    var autocapitalizationType: UITextAutocapitalizationType {
        get { .words }
        set { _ = newValue }
    }

    var returnKeyType: UIReturnKeyType {
        get { .done }
        set { _ = newValue }
    }

    // MARK: - The bar

    private func cancel() {
        run.dispatcher.apply(.menuCancel, .press)
        refresh()
    }

    private func makeBar() -> UIView {
        let bar = UIInputView(
            frame: CGRect(x: 0, y: 0, width: 0, height: Self.barHeight), inputViewStyle: .keyboard
        )
        bar.autoresizingMask = .flexibleWidth
        let cancel = UIButton(configuration: .plain(), primaryAction: UIAction(
            title: "Cancel"
        ) { [weak self] _ in self?.cancel() })
        let done = UIButton(configuration: .plain(), primaryAction: UIAction(
            title: "Done"
        ) { [weak self] _ in self?.insertText("\n") })
        label.font = .preferredFont(forTextStyle: .title3)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        let stack = UIStackView(arrangedSubviews: [cancel, label, done])
        stack.distribution = .fill
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(stack)
        let area = bar.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: bar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bar.bottomAnchor)
        ])
        return bar
    }
}
