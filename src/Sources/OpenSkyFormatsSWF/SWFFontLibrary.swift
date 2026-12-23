// Resolves a fontconfig alias to a decoded font from the fontlib movies. A
// `map` font name matches an export name, then an internal font name, then
// both without case. Observed GFx behavior: docs/skyrim/formats/swf-text.md.

import Foundation
import OpenSkyFormatsCore

nonisolated public struct SWFFontLibrary: Sendable {
    /// A font found by name, with the movie it came from.
    public struct Resolved: Equatable, Sendable {
        public let movie: String
        public let font: SWFFontDefinition
    }

    /// Registered fonts in registration order (movie, font).
    private var fonts: [Resolved] = []
    /// Exact-name index (export name or internal name) -> its registered fonts, in order.
    private var byName: [String: [Int]] = [:]
    /// Lowercased-name fallback index.
    private var byLowerName: [String: [Int]] = [:]

    /// Movie file names successfully registered.
    public private(set) var registeredMovies: [String] = []

    public init() {}

    /// Decodes every DefineFont2/3 in `file` and indexes it by its ExportAssets
    /// export names (if any) and its internal font name. A font that fails to
    /// decode is skipped, not fatal. `movie` is the source file name for
    /// reporting. Returns the number of fonts registered from this movie.
    @discardableResult
    public mutating func register(movie: String, file: SWFFile) -> Int {
        registeredMovies.append(movie)
        let exportNames = exportNamesByCharacterId(file)
        var added = 0
        for tag in file.tags where SWFFontDefinition.tagCodes.contains(tag.code) {
            guard let font = attempt({ try SWFFontParser.parse(tag: tag) }) else { continue }
            let index = fonts.count
            fonts.append(Resolved(movie: movie, font: font))
            added += 1
            if let exported = exportNames[font.fontID] {
                indexName(exported, at: index)
            }
            indexName(font.name, at: index)
        }
        return added
    }

    /// The font registered first under `name` (exact, then case-insensitive), or nil.
    public func font(named name: String) -> Resolved? {
        forms(named: name).first
    }

    /// Every form of the font `name`, such as its plain and its bold one.
    func forms(named name: String) -> [Resolved] {
        (byName[name] ?? byLowerName[name.lowercased()] ?? []).map { fonts[$0] }
    }

    /// Resolves a logical alias (e.g. "$EverywhereFont") to a font: looks up the
    /// alias in the config's `map` directives, then finds the registered form with
    /// that name in the style the line forces.
    public func resolve(alias: String, config: SWFFontConfig) -> Resolved? {
        guard let map = config.maps.first(where: { $0.alias == alias }) else { return nil }
        let forms = forms(named: map.fontName)
        let picked = SWFStyledFont.pick(map.forcedStyle ?? .plain, from: forms.map(\.font))
        return forms.first { $0.font == picked?.font }
    }

    private mutating func indexName(_ name: String, at index: Int) {
        guard !name.isEmpty else { return }
        if byName[name]?.contains(index) != true {
            byName[name, default: []].append(index)
            byLowerName[name.lowercased(), default: []].append(index)
        }
    }

    /// Maps a font character id to its ExportAssets export name. ExportAssets
    /// (tag 56): Count UI16, then Count pairs of (Tag UI16, Name STRING).
    private func exportNamesByCharacterId(_ file: SWFFile) -> [UInt16: String] {
        var names: [UInt16: String] = [:]
        for tag in file.tags where tag.code == 56 {
            guard let pairs = attempt({ try decodeExportAssets(tag) }) else { continue }
            for pair in pairs where names[pair.characterId] == nil {
                names[pair.characterId] = pair.name
            }
        }
        return names
    }

    private struct ExportedAsset {
        let characterId: UInt16
        let name: String
    }

    private func decodeExportAssets(_ tag: SWFTag) throws -> [ExportedAsset] {
        var reader = BinaryReader(tag.body)
        let count = try Int(reader.readUInt16())
        var assets: [ExportedAsset] = []
        assets.reserveCapacity(min(count, 4096))
        for _ in 0 ..< count {
            let characterId = try reader.readUInt16()
            let name = try reader.readZString()
            assets.append(ExportedAsset(characterId: characterId, name: name))
        }
        return assets
    }
}
