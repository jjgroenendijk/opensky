// A list of timed input steps from the launch arguments. Each step takes the same path as
// a finger on the screen.

import Foundation
import OpenSkyMenusInterface
import OpenSkyPlay

struct PhoneScript: Equatable {
    enum Step: Equatable {
        case press(GameInputAction)
        case release(GameInputAction)
        /// Places are shares of the view, from the top left.
        case tap(SIMD2<Float>)
        case drag(from: SIMD2<Float>, to: SIMD2<Float>)
        case type(String)
    }

    struct Entry: Equatable {
        let seconds: Double
        let step: Step
    }

    private(set) var entries: [Entry]

    /// `20 inventory; 24 tap 0.3 0.5; 26 release attack`. A step it cannot read is left out.
    init(_ text: String) {
        entries = text.split(separator: ";").compactMap { line in
            let words = line.split(separator: " ").map(String.init)
            guard words.count >= 2, let seconds = Double(words[0]) else { return nil }
            return Self.step(words[1], Array(words.dropFirst(2))).map {
                Entry(seconds: seconds, step: $0)
            }
        }
        .sorted { $0.seconds < $1.seconds }
    }

    private static func step(_ name: String, _ words: [String]) -> Step? {
        let numbers = words.compactMap { Float($0) }
        switch (name, numbers.count) {
        case ("tap", 2): return .tap(SIMD2(numbers[0], numbers[1]))
        case ("drag", 4):
            return .drag(
                from: SIMD2(numbers[0], numbers[1]), to: SIMD2(numbers[2], numbers[3])
            )
        case ("type", _): return .type(words.joined(separator: " "))
        case ("release", _):
            return words.first.flatMap(GameInputAction.init(rawValue:)).map { .release($0) }
        default: return GameInputAction(rawValue: name).map { .press($0) }
        }
    }

    /// The steps that are due, which then leave the list.
    mutating func take(until seconds: Double) -> [Step] {
        let due = entries.prefix { $0.seconds <= seconds }.map(\.step)
        entries.removeFirst(due.count)
        return due
    }
}

extension PhoneScript.Step {
    private static let finger = -1
    private static let dragParts: Float = 10

    func run(in run: GameRun, menu: TouchMenuInput, viewSize: SIMD2<Float>) {
        switch self {
        case let .press(action): run.dispatcher.apply(action, .press)
        case let .release(action): run.dispatcher.apply(action, .release)
        case let .type(text): run.type(text)
        case let .tap(place):
            menu.began(Self.finger, at: place * viewSize, in: viewSize)
            menu.ended(Self.finger, in: viewSize)
        case let .drag(start, end):
            menu.began(Self.finger, at: start * viewSize, in: viewSize)
            for part in 1 ... Int(Self.dragParts) {
                let place = start + (end - start) * Float(part) / Self.dragParts
                menu.moved(Self.finger, to: place * viewSize, in: viewSize)
            }
            menu.ended(Self.finger, in: viewSize)
        }
    }
}
