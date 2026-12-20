// The game's switches for the head part morphs of a head built at run time
// (docs/skyrim/actors/head-part-assembly.md).

public import OpenSkyFormatsESM

/// Whether each kind of head part morph applies. Both INI switches are on by default, and
/// no shipped INI changes them; an expression morph always loads with its mesh.
nonisolated public struct HeadMorphSwitches: Equatable, Sendable {
    public var raceMorphs = true
    public var chargenMorphs = true

    public static let vanilla = HeadMorphSwitches()

    public init(raceMorphs: Bool = true, chargenMorphs: Bool = true) {
        self.raceMorphs = raceMorphs
        self.chargenMorphs = chargenMorphs
    }

    public func applies(_ kind: HeadPart.MorphKind) -> Bool {
        switch kind {
        case .race: raceMorphs
        case .expression: true
        case .chargen: chargenMorphs
        }
    }
}
