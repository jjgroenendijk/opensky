// Parser for the GFx Interface/fontconfig.txt file: `fontlib` movies and `map`
// aliases such as "$EverywhereFont". The grammar is observed, not specified.
// Other lines are kept in `unrecognizedLines` and reported.
// Grammar and uncertainty: docs/skyrim/formats/swf-text.md.

import Foundation

nonisolated public struct SWFFontConfig: Equatable, Sendable {
    /// One `map` directive: an alias, the font name it resolves to, and any
    /// trailing style words.
    public struct FontMap: Equatable, Sendable {
        public let alias: String
        public let fontName: String
        let styles: [String]

        /// The style the line forces on the text. Nil without a known style word: the text
        /// then keeps its own style.
        var forcedStyle: SWFFontStyle? {
            let words = Set(styles.map { $0.lowercased() })
            let style = SWFFontStyle(
                isBold: words.contains("bold"), isItalic: words.contains("italic")
            )
            return style != .plain || words.contains("normal") ? style : nil
        }
    }

    /// Movie file names from `fontlib` directives, in file order.
    public let fontlibs: [String]
    public let maps: [FontMap]
    /// Non-empty lines that matched no recognized directive.
    public let unrecognizedLines: [String]
    /// The characters a typed name may use: everything after `validNameChars` on its
    /// line, read as written. nil when the file has no such line.
    public var validNameCharacters: String?

    /// The code points a typed name may also use when the game runs in `language`
    /// (docs/skyrim/items/enchanting.md).
    static func extraNameRanges(language: String) -> [ClosedRange<UInt32>] {
        switch language.lowercased() {
        case "japanese":
            [0x3040 ... 0x309F, 0x30A0 ... 0x30FF, 0x4E00 ... 0x9FFF, 0x3400 ... 0x4DBF]
        case "chinese":
            [
                0x4E00 ... 0x9FFF, 0x3400 ... 0x4DBF, 0x20000 ... 0x2A6DF, 0x2A700 ... 0x2B73F,
                0x2B740 ... 0x2B81F, 0x2B820 ... 0x2CEAF, 0x2CEB0 ... 0x2EBEF,
                0xF900 ... 0xFAFF, 0x2F800 ... 0x2FA1F
            ]
        default: []
        }
    }

    /// Whether the game takes `name`: not empty, and every character in `allowed`,
    /// matched exactly, or in a range of `language`. With no list every name passes.
    public static func accepts(name: String, allowed: String?, language: String = "") -> Bool {
        guard !name.isEmpty else { return false }
        guard let allowed else { return true }
        let characters = Set(allowed.unicodeScalars)
        let ranges = extraNameRanges(language: language)
        return name.unicodeScalars.allSatisfy { scalar in
            characters.contains(scalar) || ranges.contains { $0.contains(scalar.value) }
        }
    }

    /// Parses fontconfig.txt text. Never throws: unrecognized content is
    /// collected rather than failing, so a mod's extra directives cannot break
    /// font resolution.
    public static func parse(_ text: String) -> SWFFontConfig {
        var fontlibs: [String] = []
        var maps: [FontMap] = []
        var unrecognized: [String] = []
        var nameCharacters: String?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            if let characters = nameCharactersDirective(rawLine) {
                nameCharacters = characters
                continue
            }
            let line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                continue
            }
            let tokens = tokenize(line)
            if let movie = fontlibDirective(tokens) {
                fontlibs.append(movie)
            } else if let map = mapDirective(tokens) {
                maps.append(map)
            } else {
                unrecognized.append(line)
            }
        }
        var config = SWFFontConfig(fontlibs: fontlibs, maps: maps, unrecognizedLines: unrecognized)
        config.validNameCharacters = nameCharacters
        return config
    }

    /// `validNameChars <characters>`: the rest of the line after the keyword, which
    /// matches without regard to case.
    private static func nameCharactersDirective(_ line: Substring) -> String? {
        let keyword = "validnamechars"
        let start = line.drop { $0 == " " || $0 == "\t" }
        guard start.prefix(keyword.count).lowercased() == keyword else { return nil }
        let rest = start.dropFirst(keyword.count)
        guard rest.first.map({ $0 == " " || $0 == "\t" }) ?? true else { return nil }
        return String(rest)
    }

    /// Drops a `#` comment (outside quotes) to the end of the line.
    private static func stripComment(_ line: String) -> String {
        var result = ""
        var insideQuote = false
        for character in line {
            if character == "\"" {
                insideQuote.toggle()
            } else if character == "#", !insideQuote {
                break
            }
            result.append(character)
        }
        return result
    }

    /// Splits into tokens: quoted strings (unquoted), bare `=`, and bare words.
    private static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var insideQuote = false
        func flush() {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        for character in line {
            if character == "\"" {
                if insideQuote {
                    tokens.append(current)
                    current = ""
                }
                insideQuote.toggle()
            } else if insideQuote {
                current.append(character)
            } else if character == "=" {
                flush()
                tokens.append("=")
            } else if character.isWhitespace {
                flush()
            } else {
                current.append(character)
            }
        }
        flush()
        return tokens
    }

    /// `fontlib "movie.swf"` -> the movie name.
    private static func fontlibDirective(_ tokens: [String]) -> String? {
        guard tokens.count >= 2, tokens[0] == "fontlib" else { return nil }
        return tokens[1]
    }

    /// `map "$Alias" = "FontName" [Style ...]` -> the mapping. Trailing style
    /// keywords are optional.
    private static func mapDirective(_ tokens: [String]) -> FontMap? {
        guard tokens.count >= 4, tokens[0] == "map", tokens[2] == "=" else { return nil }
        return FontMap(
            alias: tokens[1],
            fontName: tokens[3],
            styles: Array(tokens[4...])
        )
    }
}
