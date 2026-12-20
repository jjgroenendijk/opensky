// One package event of an actor: which package begins, ends, or changes, and what the
// record does then (docs/skyrim/ai/package-events.md).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The begin, end, or change of one actor's package, which runs the package's fragment.
/// A change is the actor leaving the package, whether it completed or not.
nonisolated public struct PackageScriptEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case begin
        case end
        case change
    }

    let kind: Kind
    public let actor: ReferenceKey
    public let package: Package

    /// The package's flags ask the actor to unlock its doors now: at the start, or as the
    /// package changes (docs/skyrim/crime/bounty.md#opened-by-the-owner).
    public var unlocksDoors: Bool {
        switch kind {
        case .begin: package.general.flags.contains(.unlockDoorsAtStart)
        case .change: package.general.flags.contains(.unlockDoorsOnChange)
        case .end: false
        }
    }

    /// The idle and the line the package's record gives this event.
    public var action: Package.EventAction? {
        switch kind {
        case .begin: package.action(on: .begin)
        case .end: package.action(on: .end)
        case .change: package.action(on: .change)
        }
    }

    /// The PACK fragment flag: 0x01 begin, 0x02 end, 0x04 change (docs/skyrim/formats/vmad.md).
    public var fragmentSlot: UInt32 {
        switch kind {
        case .begin: 0x01
        case .end: 0x02
        case .change: 0x04
        }
    }
}
