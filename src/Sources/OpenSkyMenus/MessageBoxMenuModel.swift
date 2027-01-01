// The message box menu: one modal box at a time, the rest wait in order. A box
// from `Message.Show` carries the token its script waits on; closing it answers
// with the chosen button's MESG index. See docs/skyrim/ui/messages.md#message-boxes.

import Foundation
public import OpenSkyMenusInterface

/// The answer a closed box gives its caller.
nonisolated public struct MessageBoxAnswer: Equatable, Sendable {
    public let token: UInt64?
    public let buttonIndex: Int
}

nonisolated public struct MessageBoxMenuModel: Equatable, Sendable {
    public private(set) var queue: [MessageBoxRequest] = []
    /// The row with the focus. Nil without a gamepad, so a key cannot pick a button.
    public private(set) var selection: Int?

    public init() {}

    public var current: MessageBoxRequest? {
        queue.first
    }

    public var isOpen: Bool {
        !queue.isEmpty
    }

    /// Queues a box. Returns true when it opened now, so the caller pauses the world.
    @discardableResult
    mutating func enqueue(_ request: MessageBoxRequest, focuses: Bool) -> Bool {
        queue.append(request)
        if queue.count == 1 {
            selection = focuses ? 0 : nil
        }
        return queue.count == 1
    }

    /// Gives the first button the focus, for the overlay, which takes no click on a row.
    mutating func focusFirst() {
        selection = selection ?? 0
    }

    /// Moves the focus to the next button that way, and no further than the last one.
    public mutating func moveSelection(by step: Int) {
        guard let count = current?.buttons.count, let selection else { return }
        self.selection = min(max(0, selection + step), count - 1)
    }

    /// Picks the button with the focus, closes the box, and opens the next one.
    public mutating func accept(focusesNext: Bool) -> MessageBoxAnswer? {
        selection.flatMap { choose(row: $0, focusesNext: focusesNext) }
    }

    /// Picks the button at `row`, as a click does.
    public mutating func choose(row: Int, focusesNext: Bool) -> MessageBoxAnswer? {
        guard let box = current, box.buttons.indices.contains(row) else { return nil }
        queue.removeFirst()
        selection = focusesNext && isOpen ? 0 : nil
        return MessageBoxAnswer(token: box.token, buttonIndex: box.buttons[row].index)
    }

    /// Drops every box unanswered.
    mutating func removeAll() {
        queue.removeAll()
        selection = nil
    }
}
