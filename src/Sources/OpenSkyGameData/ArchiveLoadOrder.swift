// Orders the .bsa archives like the game. Later archives win on a path conflict; loose
// files beat all archives. Vanilla lists from Skyrim_Default.ini (SSE 1.6). The steps are
// in docs/skyrim/formats/plugins-txt.md, "Archive order".

public import Foundation
import OpenSkyFormatsCore

nonisolated public enum ArchiveLoadOrder: Sendable {
    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "VFS"
    )

    /// Vanilla `[Archive]` resource lists (Skyrim_Default.ini, SSE 1.6):
    /// sResourceArchiveList followed by sResourceArchiveList2. Fallback when
    /// no ini in the install root is readable.
    static let vanillaResourceArchives = [
        "Skyrim - Misc.bsa",
        "Skyrim - Shaders.bsa",
        "Skyrim - Interface.bsa",
        "Skyrim - Animations.bsa",
        "Skyrim - Meshes0.bsa",
        "Skyrim - Meshes1.bsa",
        "Skyrim - Sounds.bsa",
        "Skyrim - Voices_en0.bsa",
        "Skyrim - Textures0.bsa",
        "Skyrim - Textures1.bsa",
        "Skyrim - Textures2.bsa",
        "Skyrim - Textures3.bsa",
        "Skyrim - Textures4.bsa",
        "Skyrim - Textures5.bsa",
        "Skyrim - Textures6.bsa",
        "Skyrim - Textures7.bsa",
        "Skyrim - Textures8.bsa",
        "Skyrim - Patch.bsa"
    ]

    /// The listed archives every install holds. The voices depend on the language, and
    /// newer installs have no patch archive.
    public static var requiredResourceArchives: [String] {
        vanillaResourceArchives.filter { !$0.contains("Voices") && !$0.contains("Patch") }
    }

    /// Official plugins (game + DLC .esm files) in canonical load order.
    public static let officialPlugins = [
        "Skyrim.esm",
        "Update.esm",
        "Dawnguard.esm",
        "HearthFires.esm",
        "Dragonborn.esm"
    ]

    /// The one archive the game opens by its own name.
    static let updateArchive = "Update.bsa"

    /// The plugin lists that name archives, as their files spell them.
    public struct PluginLists: Equatable, Sendable {
        /// The lines of `Skyrim.ccc`.
        public let creationClub: [String]
        /// The starred lines of `plugins.txt`; nil when there is no such file.
        public let starred: [String]?

        public init(creationClub: [String] = [], starred: [String]? = nil) {
            self.creationClub = creationClub
            self.starred = starred
        }
    }

    /// The ordered archive list, lowest priority first. Names match `Data/`
    /// case-insensitively; a listed but absent archive is logged and skipped.
    public static func resolve(installURL: URL, dataURL: URL, lists: PluginLists) -> [URL] {
        let contents = attemptIfPresent {
            try FileManager.default.contentsOfDirectory(
                atPath: dataURL.path(percentEncoded: false)
            )
        } ?? []
        var archivesOnDisk: [String: String] = [:] // lowercased -> on-disk name
        for name in contents where name.lowercased().hasSuffix(".bsa") {
            archivesOnDisk[name.lowercased()] = name
        }

        let resourceNames = resourceListNames(installURL: installURL)
        for name in resourceNames where archivesOnDisk[name.lowercased()] == nil {
            logger.info("Archive listed but absent, skipping: \(name, privacy: .public)")
        }
        let pluginArchives = archivePlugins(dataContents: contents, lists: lists)
            .flatMap(archiveNames(ofPlugin:))
        var ordered: [String] = []
        var seen: Set<String> = []
        for name in resourceNames + [updateArchive] + pluginArchives {
            let key = name.lowercased()
            guard let onDisk = archivesOnDisk[key], seen.insert(key).inserted else { continue }
            ordered.append(onDisk)
        }
        return ordered.map { dataURL.appending(path: $0, directoryHint: .notDirectory) }
    }

    /// Reads the resource archive lists from the install root. Skyrim.ini (user
    /// override, rarely present next to the executable) wins over the shipped
    /// Skyrim_Default.ini; neither readable -> built-in vanilla list.
    private static func resourceListNames(installURL: URL) -> [String] {
        let ini = INISettings.load(candidates: [
            (
                "Skyrim_Default.ini",
                installURL.appending(path: "Skyrim_Default.ini", directoryHint: .notDirectory)
            ),
            (
                "Skyrim.ini",
                installURL.appending(path: "Skyrim.ini", directoryHint: .notDirectory)
            )
        ])
        let first = ini.string(section: "Archive", key: "sResourceArchiveList")?.value
        let second = ini.string(section: "Archive", key: "sResourceArchiveList2")?.value
        guard first != nil || second != nil else { return vanillaResourceArchives }
        return archiveNames(first) + archiveNames(second)
    }

    private static func archiveNames(_ value: String?) -> [String] {
        value?.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty } ?? []
    }

    /// The plugins whose archives open, in order: `Skyrim.ccc` plugins that are in `Data/`,
    /// then every starred line, whether its plugin exists or not.
    private static func archivePlugins(
        dataContents: [String], lists: PluginLists
    ) -> [String] {
        let plugins = dataContents.filter(PluginLoadOrder.isPlugin)
        let onDisk = Set(plugins.map { $0.lowercased() })
        let creationClub = lists.creationClub.filter { onDisk.contains($0.lowercased()) }
        return creationClub + (lists.starred ?? unlistedMods(plugins))
    }

    /// Stands in for the starred lines when there is no `plugins.txt`: every mod in `Data/`,
    /// alphabetically (docs/opensky/core/plugins-txt.md, "Archives without a plugins.txt").
    private static func unlistedMods(_ plugins: [String]) -> [String] {
        let official = Set(officialPlugins.map { $0.lowercased() })
        return plugins
            .filter { !official.contains($0.lowercased()) }
            .sorted { $0.lowercased() < $1.lowercased() }
    }

    private static func archiveNames(ofPlugin plugin: String) -> [String] {
        let base = URL(filePath: plugin).deletingPathExtension().lastPathComponent
        return ["\(base).bsa", "\(base) - Textures.bsa"]
    }
}
