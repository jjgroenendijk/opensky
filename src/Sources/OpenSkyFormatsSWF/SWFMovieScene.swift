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
    /// Every form of a substituted font by the same names, such as plain and bold.
    var fontForms: [String: [SWFFontDefinition]] = [:]
    /// The style a fontconfig `map` line forces on its alias.
    var forcedStyles: [String: SWFFontStyle] = [:]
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

    /// The font an edit text renders with, without its made style.
    public func resolvedFont(for text: SWFEditText) -> SWFFontDefinition? {
        styledFont(for: text)?.font
    }

    /// The font an edit text renders with: its own movie font when that font
    /// has glyphs, otherwise the external substitution registered for the
    /// placeholder's name or the field's FontClass. `added` is the style of an HTML tag
    /// inside the field. nil -> the text is skipped (counted by the renderer).
    public func styledFont(
        for text: SWFEditText, adding added: SWFFontStyle = .plain
    ) -> SWFStyledFont? {
        if let fontID = text.fontID, let internalFont = movie.font(fontID) {
            let style = internalFont.style.union(added)
            if !internalFont.glyphs.isEmpty {
                return style == internalFont.style ? SWFStyledFont(font: internalFont)
                    : .pick(style, from: [internalFont] + movieFonts(named: internalFont.name))
            }
            if let substituted = externalFont(named: internalFont.name, style: style) {
                return substituted
            }
        }
        // Most vanilla fields point at a FontID the movie only imports
        // (ImportAssets2), so the export name is the thing to resolve.
        if
            let fontID = text.fontID, let imported = movie.importedNames[fontID],
            let substituted = externalFont(named: imported, style: added)
        {
            return substituted
        }
        if let fontClass = text.fontClass {
            return font(named: fontClass, style: added)
        }
        return nil
    }

    /// A font an HTML `<font face>` names: a substituted font, else one in the movie.
    public func font(
        named name: String, style: SWFFontStyle = .plain
    ) -> SWFStyledFont? {
        externalFont(named: name, style: style) ?? .pick(style, from: movieFonts(named: name))
    }

    /// The font of each HTML style in `text`; nil draws in the field's own font.
    public func spanFont(for text: SWFEditText) -> (SWFTextStyleSpan) -> SWFStyledFont? {
        { span in
            if let face = span.face, let font = font(named: face, style: span.style) {
                return font
            }
            return span.style == .plain ? nil : styledFont(for: text, adding: span.style)
        }
    }

    private func movieFonts(named name: String) -> [SWFFontDefinition] {
        movie.characters.keys.sorted().compactMap { id in
            guard let font = movie.font(id), font.name == name, !font.glyphs.isEmpty else {
                return nil
            }
            return font
        }
    }

    private func externalFont(named name: String, style: SWFFontStyle) -> SWFStyledFont? {
        let key = externalFonts[name] == nil ? name.lowercased() : name
        guard let first = externalFonts[key] else { return nil }
        return .pick(forcedStyles[key] ?? style, from: fontForms[key] ?? [first])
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
        // A script's `<font face>` may name any alias, so each one resolves up front.
        let names = referencedExternalFontNames
        for name in names + config.maps.map(\.alias) where externalFonts[name] == nil {
            if !substitute(name, config: config, library: library), names.contains(name) {
                unresolvedFontNames.append(name)
            }
        }
    }

    private mutating func substitute(
        _ name: String, config: SWFFontConfig, library: SWFFontLibrary
    ) -> Bool {
        let map = config.maps.first { $0.alias == name }
        var forms = map.map { library.forms(named: $0.fontName) } ?? []
        if forms.isEmpty {
            forms = library.forms(named: name)
        } else {
            forcedStyles[name] = map?.forcedStyle
        }
        guard let font = SWFStyledFont.pick(
            forcedStyles[name] ?? .plain, from: forms.map(\.font)
        )?.font else { return false }
        externalFonts[name] = font
        fontForms[name] = forms.map(\.font)
        return true
    }
}
