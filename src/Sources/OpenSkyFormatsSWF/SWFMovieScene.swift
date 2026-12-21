// A decoded movie plus the fonts resolved from outside it. Vanilla movies hold
// empty placeholder fonts named after fontconfig aliases; the real outlines are
// in the fontlib movies. See docs/skyrim/formats/swf-text.md "fontconfig.txt".

import Foundation

/// What the renderer draws: the movie plus its external font substitutions.
nonisolated public struct SWFMovieScene: Sendable {
    public let movie: SWFMovie
    /// Fonts substituted by name: keys are the placeholder font name or the
    /// edit text's FontClass (exact match first, then lowercased).
    public var externalFonts: [String: SWFFontDefinition] = [:]
    /// Font names/classes that could not be resolved anywhere (tally).
    public var unresolvedFontNames: [String] = []
    /// The characters a typed name may use, from the font configuration.
    public var validNameCharacters: String?
    /// The game's language, which allows more characters in a typed name.
    public var nameLanguage = ""

    public init(
        movie: SWFMovie,
        externalFonts: [String: SWFFontDefinition] = [:],
        unresolvedFontNames: [String] = []
    ) {
        self.movie = movie
        self.externalFonts = externalFonts
        self.unresolvedFontNames = unresolvedFontNames
    }

    /// The font an edit text renders with: its own movie font when that font
    /// has glyphs, otherwise the external substitution registered for the
    /// placeholder's name or the field's FontClass. nil -> the text is
    /// skipped (counted by the renderer).
    public func resolvedFont(for text: SWFEditText) -> SWFFontDefinition? {
        if let fontID = text.fontID, let internalFont = movie.font(fontID) {
            if !internalFont.glyphs.isEmpty {
                return internalFont
            }
            if let substituted = externalFont(named: internalFont.name) {
                return substituted
            }
        }
        // Most vanilla fields point at a FontID the movie only imports
        // (ImportAssets2), so the export name is the thing to resolve.
        if
            let fontID = text.fontID, let imported = movie.importedNames[fontID],
            let substituted = externalFont(named: imported)
        {
            return substituted
        }
        if let fontClass = text.fontClass, let substituted = font(named: fontClass) {
            return substituted
        }
        return nil
    }

    /// A font an HTML `<font face>` names: a substituted font, else one in the movie.
    public func font(named name: String) -> SWFFontDefinition? {
        externalFont(named: name) ?? movie.characters.values.lazy.compactMap { character in
            if case let .font(font) = character, font.name == name, !font.glyphs.isEmpty {
                return font
            }
            return nil
        }.first
    }

    private func externalFont(named name: String) -> SWFFontDefinition? {
        externalFonts[name] ?? externalFonts[name.lowercased()]
    }

    /// Every font name an edit text may need substituted: placeholder
    /// (zero-glyph) internal fonts referenced by FontID, imported FontIDs
    /// (ImportAssets2 export names), plus FontClass names.
    public var referencedExternalFontNames: [String] {
        var names: [String] = []
        var seen = Set<String>()
        for id in movie.characters.keys.sorted() {
            guard case let .editText(text) = movie.characters[id] else { continue }
            if
                let fontID = text.fontID, let font = movie.font(fontID),
                font.glyphs.isEmpty, seen.insert(font.name).inserted
            {
                names.append(font.name)
            }
            if
                let fontID = text.fontID, movie.font(fontID) == nil,
                let imported = movie.importedNames[fontID], seen.insert(imported).inserted
            {
                names.append(imported)
            }
            if let fontClass = text.fontClass, seen.insert(fontClass).inserted {
                names.append(fontClass)
            }
        }
        return names
    }

    /// Resolves every referenced external font name through fontconfig: the
    /// name is looked up as a `map` alias first (the vanilla pattern), then
    /// directly as a registered font name. Unresolved names are recorded, not
    /// fatal — the affected texts fall out with a renderer tally.
    public mutating func resolveExternalFonts(config: SWFFontConfig, library: SWFFontLibrary) {
        validNameCharacters = config.validNameCharacters
        for name in referencedExternalFontNames {
            let resolved = library.resolve(alias: name, config: config)
                ?? library.font(named: name)
            if let resolved {
                externalFonts[name] = resolved.font
            } else {
                unresolvedFontNames.append(name)
            }
        }
        // A script's `<font face>` may name any alias, so each one resolves up front.
        for map in config.maps where externalFonts[map.alias] == nil {
            if let resolved = library.resolve(alias: map.alias, config: config) {
                externalFonts[map.alias] = resolved.font
            }
        }
    }
}
