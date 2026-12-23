// The plugin load order everything that merges records reads. Lowest priority first:
// the official masters in canonical order, then Skyrim.ccc, then `*`-starred
// plugins.txt lines. No plugins.txt means the masters alone. Names match `Data/`
// case-insensitively; an absent plugin goes to `Resolution.missing`.
// See docs/skyrim/formats/plugins-txt.md.

public import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM

nonisolated public enum PluginLoadOrder: Sendable {
    /// Why a plugin is in the order. Drives the Settings window.s second
    /// column and nothing else — priority comes from position, not origin.
    public enum Origin: Equatable, Sendable {
        case implicitMaster
        case creationClub
        case pluginsText
        /// Not listed active, but an active plugin names it as a master.
        case requiredMaster

        public var label: String {
            switch self {
            case .implicitMaster: "Master"
            case .creationClub: "Creation Club"
            case .pluginsText: "plugins.txt"
            case .requiredMaster: "Needed master"
            }
        }
    }

    public struct Entry: Equatable, Sendable {
        /// The on-disk spelling, not the spelling plugins.txt used.
        public let name: String
        public let url: URL
        public let origin: Origin
        /// Loads into a `0xFE` slot rather than a top byte of its own.
        public let isLight: Bool

        public init(name: String, url: URL, origin: Origin = .pluginsText, isLight: Bool = false) {
            self.name = name
            self.url = url
            self.origin = origin
            self.isLight = isLight
        }
    }

    /// One plugin an active-list source named that `Data/` does not hold.
    public struct MissingPlugin: Equatable, Sendable {
        public let name: String
        public let origin: Origin
    }

    public struct Resolution: Equatable, Sendable {
        /// Active plugins, lowest priority first.
        public let entries: [Entry]
        /// Where the active list came from, or why there was none.
        public let location: PluginsTextLocation
        /// Named active but absent from `Data/`, in the order named.
        public let missing: [MissingPlugin]
        /// Masters that stop the load, as the game stops before reading any record.
        public var masterFailures: [PluginMasterFailure] = []

        public init(
            entries: [Entry], location: PluginsTextLocation, missing: [MissingPlugin],
            masterFailures: [PluginMasterFailure] = []
        ) {
            self.entries = entries
            self.location = location
            self.missing = missing
            self.masterFailures = masterFailures
        }

        /// True when no plugins.txt was read and the order is the pinned
        /// masters alone.
        public var isVanillaFallback: Bool {
            location.url == nil
        }
    }

    /// Resolves the load order for one install.
    ///
    /// - Parameter location: overrides the plugins.txt search. Tests pass a
    ///   fixture; production callers let `PluginsTextLocator` find it.
    public static func resolve(
        root: GameDataRoot,
        location: PluginsTextLocation? = nil,
        fileManager: FileManager = .default
    ) -> Resolution {
        let location = location ?? PluginsTextLocator.locate(root: root, fileManager: fileManager)
        let onDisk = pluginsOnDisk(root: root, fileManager: fileManager)

        var listed = ArchiveLoadOrder.officialPlugins.map {
            (name: $0, origin: Origin.implicitMaster)
        }
        let lists = archiveLists(root: root, location: location, fileManager: fileManager)
        listed += lists.creationClub.map { (name: $0, origin: Origin.creationClub) }
        listed += (lists.starred ?? []).map { (name: $0, origin: Origin.pluginsText) }

        var entries: [Entry] = []
        var missing: [MissingPlugin] = []
        var seen: Set<String> = []
        for candidate in listed {
            let key = candidate.name.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            guard let actual = onDisk[key] else {
                // Only a plugins.txt entry is worth reporting. A master the
                // install lacks is an install without that DLC, and Skyrim.ccc
                // is a catalogue of everything Creation Club sells rather than
                // a list of what is installed — observed 2026-08-10, 70 of its
                // 80 entries absent from a stock install.
                if candidate.origin == .pluginsText {
                    missing.append(MissingPlugin(name: candidate.name, origin: candidate.origin))
                }
                continue
            }
            let url = root.dataURL.appending(path: actual, directoryHint: .notDirectory)
            entries.append(Entry(
                name: actual, url: url, origin: candidate.origin,
                isLight: isLightPlugin(url, name: actual)
            ))
        }
        return withMasters(
            Resolution(entries: entries, location: location, missing: missing),
            root: root, onDisk: onDisk
        )
    }

    /// The lines of `Skyrim.ccc` and the starred lines of `plugins.txt`, in file order. The
    /// archives follow these lines, not the final plugin order.
    public static func archiveLists(
        root: GameDataRoot,
        location: PluginsTextLocation? = nil,
        fileManager: FileManager = .default
    ) -> ArchiveLoadOrder.PluginLists {
        let location = location ?? PluginsTextLocator.locate(root: root, fileManager: fileManager)
        let catalogue = root.installURL.appending(
            path: "Skyrim.ccc", directoryHint: .notDirectory
        )
        return ArchiveLoadOrder.PluginLists(
            creationClub: readLines(catalogue, fileManager: fileManager).compactMap(pluginName),
            starred: location.url.map {
                readLines($0, fileManager: fileManager).compactMap(activePluginName)
            }
        )
    }

    /// Applies each plugin's own `MAST` list (`PluginMasterOrder`).
    private static func withMasters(
        _ listed: Resolution, root: GameDataRoot, onDisk: [String: String]
    ) -> Resolution {
        let names = onDisk.values.sorted()
        let urls = names.map { root.dataURL.appending(path: $0, directoryHint: .notDirectory) }
        let candidates = zip(names, urls).map { name, url in
            (name: name, facts: headerFacts(url, name: name))
        }
        let positions = Dictionary(
            names.enumerated().map { ($0.element.lowercased(), $0.offset) }
        ) { first, _ in first }
        let active = listed.entries.compactMap { positions[$0.name.lowercased()] }
        let result = PluginMasterOrder.arrange(
            active: active, candidates: candidates, index: { positions[$0.lowercased()] }
        )
        let byPosition = Dictionary(
            zip(active, listed.entries).map { ($0, $1) }
        ) { first, _ in first }
        let entries = result.order.map { position in
            byPosition[position] ?? Entry(
                name: names[position], url: urls[position], origin: .requiredMaster,
                isLight: isLightPlugin(urls[position], name: names[position])
            )
        }
        return Resolution(
            entries: entries, location: listed.location, missing: listed.missing,
            masterFailures: result.failures
        )
    }

    /// The `TES4` facts the order needs, read from the start of the file only. A file
    /// with no readable header counts as version 0 with no masters.
    static func headerFacts(_ url: URL, name: String) -> PluginMasterOrder.HeaderFacts {
        let byName = ["esm", "esl"].contains(URL(filePath: name).pathExtension.lowercased())
        guard let header = readHeader(url) else {
            return PluginMasterOrder.HeaderFacts(isMaster: byName, version: 0, masters: [])
        }
        return PluginMasterOrder.HeaderFacts(
            isMaster: byName || header.flags.contains(.esm),
            version: header.stats.version, masters: header.masters
        )
    }

    private static func readHeader(_ url: URL) -> PluginHeader? {
        guard let handle = attempt({ try FileHandle(forReadingFrom: url) }) else { return nil }
        defer { try? handle.close() }
        let headerSize = ESMRecord.Header.size
        guard
            let start = attempt({ try handle.read(upToCount: headerSize) }),
            start.count == headerSize, start.prefix(4).elementsEqual("TES4".utf8)
        else { return nil }
        let size = start.dropFirst(4).prefix(4).enumerated().reduce(0) { value, byte in
            value | Int(byte.element) << (8 * byte.offset)
        }
        guard
            size <= maximumHeaderSize,
            let body = attempt({ try handle.read(upToCount: size) }), body.count == size
        else { return nil }
        let data = start + body
        return attempt {
            var reader = BinaryReader(data)
            let record = try ESMRecord(
                header: ESMRecord.Header(reader: &reader), dataRange: headerSize ..< data.count,
                file: data
            )
            return try PluginHeader(tes4: record)
        }
    }

    /// A `TES4` record larger than this is not read: real ones hold a few kilobytes.
    private static let maximumHeaderSize = 1 << 20

    /// Lowercased name -> on-disk spelling for every plugin in `Data/`.
    private static func pluginsOnDisk(
        root: GameDataRoot,
        fileManager: FileManager
    ) -> [String: String] {
        let contents = attemptIfPresent {
            try fileManager.contentsOfDirectory(
                atPath: root.dataURL.path(percentEncoded: false)
            )
        } ?? []
        return Dictionary(
            contents.filter(Self.isPlugin).map { ($0.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// The `.esl` extension, or the `0x200` flag of the TES4 record header, read
    /// from its first 12 bytes so the order does not open whole plugins.
    static func isLightPlugin(_ url: URL, name: String) -> Bool {
        if URL(filePath: name).pathExtension.lowercased() == "esl" {
            return true
        }
        guard let handle = attempt({ try FileHandle(forReadingFrom: url) }) else { return false }
        defer { try? handle.close() }
        guard
            let header = attempt({ try handle.read(upToCount: 12) }),
            header.count == 12,
            header.prefix(4).elementsEqual("TES4".utf8)
        else { return false }
        let flags = header.suffix(4).enumerated().reduce(UInt32(0)) { value, byte in
            value | UInt32(byte.element) << (8 * byte.offset)
        }
        return flags & lightFlag != 0
    }

    /// The TES4 light-plugin flag (ESL).
    static let lightFlag: UInt32 = 0x200

    private static func readLines(_ url: URL, fileManager: FileManager) -> [String] {
        guard
            fileManager.fileExists(atPath: url.path(percentEncoded: false)),
            let data = attempt({ try Data(contentsOf: url) }),
            let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
        else { return [] }
        return text.components(separatedBy: .newlines)
    }

    /// A plugins.txt line naming an enabled plugin. The leading `*` is the
    /// enable flag; an unstarred line is disabled and a `#` line is a comment.
    private static func activePluginName(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("*") else { return nil }
        return pluginName(String(trimmed.dropFirst()))
    }

    /// A plain list line (Skyrim.ccc, or the body of a starred plugins.txt
    /// line), or nil when it is a comment, blank, or not a plugin.
    private static func pluginName(_ line: String) -> String? {
        var trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // A UTF-8 BOM survives decoding as a zero-width space on line one.
        trimmed = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), isPlugin(trimmed) else { return nil }
        return trimmed
    }

    static func isPlugin(_ name: String) -> Bool {
        ["esm", "esp", "esl"].contains(URL(filePath: name).pathExtension.lowercased())
    }
}
