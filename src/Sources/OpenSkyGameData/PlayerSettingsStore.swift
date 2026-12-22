// The one owner of the player's settings at runtime. A write is clamped, saved,
// and announced to every observer, so a subsystem applies the new value at once
// and every reader sees the same value.

public import Foundation
import OpenSkyFormatsCore

/// Where the settings file lives. A test passes an in-memory fake.
public protocol PlayerSettingsPersistence: AnyObject {
    func loadSettings() throws -> Data?
    func saveSettings(_ data: Data) throws
}

/// `~/Library/Application Support/OpenSky/Settings.json`, OpenSky's own storage.
/// Skyrim's INI files are never written.
public final class PlayerSettingsFile: PlayerSettingsPersistence {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func defaultFile(fileManager: FileManager = .default) throws
        -> PlayerSettingsFile
    {
        let support = try fileManager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
            create: true
        )
        let directory = support.appending(path: "OpenSky", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return PlayerSettingsFile(url: directory.appending(path: "Settings.json"))
    }

    /// The saved settings' bytes, or nil when there are none yet.
    public static func savedData() -> Data? {
        attempt { try defaultFile().loadSettings() }
    }

    public func loadSettings() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return nil
        }
        return try Data(contentsOf: url)
    }

    public func saveSettings(_ data: Data) throws {
        try data.write(to: url, options: .atomic)
    }
}

public final class PlayerSettingsStore {
    public typealias Observer = (PlayerSettingID) -> Void

    public private(set) var catalog: PlayerSettingsCatalog
    public private(set) var model = PlayerSettingsModel()
    private let persistence: (any PlayerSettingsPersistence)?
    /// What could not be read from the file at start, until the player was told.
    private var loadFailure: PlayerSettingsLoadFailure?
    private var observers: [(token: UUID, observer: Observer)] = []

    /// A file that cannot be read or decoded starts from defaults and is reported.
    public init(
        catalog: PlayerSettingsCatalog = .vanilla,
        persistence: (any PlayerSettingsPersistence)?
    ) {
        self.catalog = catalog
        self.persistence = persistence
        do {
            if let data = try persistence?.loadSettings() {
                model = try PlayerSettingsModel(decoding: data, catalog: catalog)
                loadFailure = model.bindingsDamaged ? .controls : nil
            }
        } catch {
            loadFailure = .settings
            Self.logger
                .error("[ERROR] settings load: \(String(describing: error), privacy: .public)")
        }
        for (id, value) in PlayerSettingsOverrides.current {
            _ = model.set(id, to: value, in: catalog)
        }
    }

    /// Takes the loaded plugins' audio menu categories as the category rows. The saved file
    /// is read again, so a value for a row the first catalog lacked comes back, and a row
    /// with no saved value starts from its `[AudioMenu]` slot.
    public func adoptAudioCategories(_ categories: [AudioMenuCategory]) {
        let next = catalog.withAudioCategories(categories)
        guard
            next.definitions != catalog.definitions || categories != catalog.audioCategories
        else { return }
        catalog = next
        if
            let data = attempt({ try persistence?.loadSettings() }).flatMap(\.self),
            let saved = attempt({ try PlayerSettingsModel(decoding: data, catalog: next) })
        {
            model = saved
        }
        for (id, value) in PlayerSettingsOverrides.current {
            _ = model.set(id, to: value, in: catalog)
        }
        var slots = catalog.audioMenuSlots
        for (key, value) in slots.assign(categories) {
            let id = PlayerSettingID.categoryVolume(key)
            guard model.values[id] == nil else { continue }
            _ = model.set(id, to: value, in: catalog)
        }
    }

    /// What could not be read at start, once: the game tells the player a single time.
    public func takeLoadFailure() -> PlayerSettingsLoadFailure? {
        defer { loadFailure = nil }
        return loadFailure
    }

    /// An unsaved copy of `other` with `overrides` on top, for one benchmark run.
    public init(copying other: PlayerSettingsStore, overrides: [PlayerSettingID: Double]) {
        catalog = other.catalog
        persistence = nil
        model = other.model
        for (id, value) in overrides {
            _ = model.set(id, to: value, in: catalog)
        }
    }

    public func value(_ id: PlayerSettingID) -> Double {
        model.value(id, in: catalog)
    }

    public func bool(_ id: PlayerSettingID) -> Bool {
        value(id) >= 0.5
    }

    public func set(_ id: PlayerSettingID, to value: Double) {
        guard model.set(id, to: value, in: catalog) else { return }
        commit([id])
    }

    public func text(_ id: PlayerSettingID) -> String? {
        model.text(id)
    }

    public func setText(_ id: PlayerSettingID, to text: String?) {
        guard model.setText(id, to: text) else { return }
        commit([id])
    }

    public func step(_ id: PlayerSettingID, by direction: Int) {
        guard let definition = catalog.definition(id) else { return }
        set(id, to: definition.stepped(value(id), by: direction))
    }

    /// Replaces every binding at once, so a swap of two keys is one change.
    public func replaceKeyBindings(_ bindings: [String: Int]) {
        guard model.keyBindings != bindings else { return }
        model.replaceKeyBindings(bindings)
        commit([], bindingsChanged: true)
    }

    /// Called with each changed id, and with `keyBindingsChanged` for a binding.
    @discardableResult
    public func observe(_ observer: @escaping Observer) -> UUID {
        let token = UUID()
        observers.append((token, observer))
        return token
    }

    private func commit(_ changed: [PlayerSettingID], bindingsChanged: Bool = false) {
        guard !changed.isEmpty || bindingsChanged else { return }
        // A forced value must not reach the player's file.
        if !PlayerSettingsOverrides.isActive {
            do {
                try persistence?.saveSettings(model.encoded())
            } catch {
                Self.logger
                    .error("[ERROR] settings save: \(String(describing: error), privacy: .public)")
            }
        }
        let notify = changed + (bindingsChanged ? [.keyBindingsChanged] : [])
        for id in notify {
            for entry in observers {
                entry.observer(id)
            }
        }
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Settings"
    )
}

nonisolated extension PlayerSettingID {
    /// Not a stored setting: the notification sent when a key binding changes.
    public static let keyBindingsChanged = Self("controls.keyBindings")
}

/// The part of the settings file that could not be read; its defaults are used instead.
nonisolated public enum PlayerSettingsLoadFailure: Sendable {
    case settings
    case controls
}
