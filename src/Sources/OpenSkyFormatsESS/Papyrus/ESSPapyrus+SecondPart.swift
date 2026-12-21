// The end of the Papyrus table: queued unbinds, then 21 counted lists of timers, event
// registrations, and other script engine state. Nothing is kept; reading to the last byte
// proves the table was understood. See docs/skyrim/formats/ess-papyrus.md.

import Foundation

nonisolated extension ESSPapyrus {
    /// How one element of a second part list is stored.
    nonisolated private enum ElementLayout {
        /// Always this many bytes.
        case fixed(Int)
        /// A `uint32` length and that many bytes.
        case text
        /// A kind byte that decides which optional fields follow.
        case kinded
        /// A form and two lists of forms.
        case twoReferenceLists
        /// A form and its named animation events, each with two inner lists.
        case animationEvents
        /// `header` bytes, a count of `element` sized items, and `tail` bytes.
        case counted(header: Int, element: Int, tail: Int)
        /// A form and items that each hold two inner lists.
        case nestedLists
        /// No layout is known, so only an empty list can be read.
        case unknown

        var minimumSize: Int {
            switch self {
            case let .fixed(size): size
            case .text: 4
            case .kinded: 8
            case .twoReferenceLists: 15
            case .animationEvents, .nestedLists: 7
            case let .counted(header, _, tail): header + 4 + tail
            case .unknown: 0
            }
        }
    }

    /// The lists in file order, named as UESP numbers them.
    private static let secondPart: [(name: String, layout: ElementLayout)] = [
        ("1", .fixed(8)), ("1a", .fixed(8)), ("2", .fixed(8)), ("3", .fixed(16)),
        ("4", .fixed(16)), ("scripts", .text), ("4a", .unknown), ("4b", .fixed(17)),
        ("4c", .kinded), ("4d", .fixed(9)), ("5", .fixed(15)), ("6", .fixed(7)),
        ("7", .fixed(7)), ("8", .twoReferenceLists), ("9", .fixed(4)),
        ("10", .animationEvents), ("11", .fixed(8)),
        ("12", .counted(header: 3, element: 9, tail: 0)), ("13", .nestedLists),
        ("14", .counted(header: 3, element: 5, tail: 4)),
        ("15", .counted(header: 4, element: 4, tail: 0))
    ]

    static func readQueuedUnbinds(
        _ reader: inout ESSReader, _ context: ESSPapyrusContext, vmVersion: UInt16
    ) throws(ESSError) {
        let word = try reader.uint32("word after the suspended stacks")
        if vmVersion >= 2, word != 0 {
            _ = try reader.uint32("second word after the suspended stacks")
        }
        try skipList(&reader, elementSize: 4, "words after the suspended stacks")
        if vmVersion >= 4 {
            try skipList(&reader, elementSize: context.idWidth + 4, "queued unbinds")
        }
    }

    static func readSecondPart(_ reader: inout ESSReader) throws(ESSError) {
        _ = try reader.int16("second part version")
        for list in secondPart {
            let label = "second part list \(list.name)"
            let count = try reader.count32(label, minimumElementSize: list.layout.minimumSize)
            if case .unknown = list.layout, count > 0 {
                throw .invalidValue(context: "\(label) has \(count) elements of unknown layout")
            }
            for _ in 0 ..< count {
                try skipElement(&reader, list.layout, label)
            }
        }
        guard reader.isAtEnd else {
            throw .invalidValue(context: "\(reader.bytesRemaining) bytes after the last list")
        }
    }

    private static func skipElement(
        _ reader: inout ESSReader, _ layout: ElementLayout, _ label: String
    ) throws(ESSError) {
        switch layout {
        case let .fixed(size):
            try reader.skip(size, label)
        case .text:
            try skipList(&reader, elementSize: 1, label)
        case .kinded:
            try skipKinded(&reader, label)
        case .twoReferenceLists:
            try reader.skip(7, label)
            let first = try reader.count32(label, minimumElementSize: 3)
            let second = try reader.count32(label, minimumElementSize: 3)
            try reader.skip((first + second) * 3, label)
        case .animationEvents:
            try skipAnimationEvents(&reader, label)
        case let .counted(header, element, tail):
            try reader.skip(header, label)
            try skipList(&reader, elementSize: element, label)
            try reader.skip(tail, label)
        case .nestedLists:
            try reader.skip(3, label)
            for _ in try 0 ..< reader.count32(label, minimumElementSize: 16) {
                try reader.skip(4, label)
                try skipList(&reader, elementSize: 4, label)
                try skipList(&reader, elementSize: 5, label)
                try reader.skip(4, label)
            }
        case .unknown:
            break
        }
    }

    private static func skipKinded(
        _ reader: inout ESSReader, _ label: String
    ) throws(ESSError) {
        let kind = try reader.uint8(label)
        try reader.skip(4 + 3, label)
        if kind == 0 || kind == 6 {
            try reader.skip(12, label)
        }
        if kind == 0 {
            try reader.skip(16, label)
        }
        if kind == 0 || kind == 3 {
            try reader.skip(1, label)
        }
    }

    private static func skipAnimationEvents(
        _ reader: inout ESSReader, _ label: String
    ) throws(ESSError) {
        try reader.skip(3, label)
        for _ in try 0 ..< reader.count32(label, minimumElementSize: 12) {
            try skipList(&reader, elementSize: 1, label)
            for _ in try 0 ..< reader.count32(label, minimumElementSize: 4) {
                try skipList(&reader, elementSize: 4, label)
            }
            try skipList(&reader, elementSize: 7, label)
        }
    }

    /// A `uint32` count and that many elements of one size.
    private static func skipList(
        _ reader: inout ESSReader, elementSize: Int, _ label: String
    ) throws(ESSError) {
        let count = try reader.count32(label, minimumElementSize: elementSize)
        try reader.skip(count * elementSize, label)
    }
}
