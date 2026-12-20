// The words a lock shows: its level names, the prompt verb, and the two refusals.
// See docs/skyrim/world/locks.md.

public import OpenSkyGameData
public import OpenSkyWorldState

nonisolated public struct LockTexts: Equatable, Sendable {
    /// `sLockLevelName<suffix>`, by band.
    public var levelNames: [LockDifficulty: String]
    /// `sUnlock`: the prompt verb on a locked target.
    public var unlock = "Unlock"
    /// `sImpossibleLock`: a press on a lock that needs a key the player lacks.
    public var requiresKey = "sImpossibleLock"
    /// `sOutOfLockpicks`: a press with no lockpicks, or the last pick broken.
    public var outOfLockpicks = "sOutOfLockpicks"
    /// `sNoLockPickIfCrimeAlert`: a press on a pickable lock while guards chase the player.
    public var pursued = "You can't pick a lock while being pursued by guards."
    /// `sOpenWithKey`: a door a carried key opened; `%s` is the key.
    public var openedWithKey = "Unlocked with %s."
    /// `sOpenedContainer`: a container a carried key opened.
    public var openedContainer = "Opened the container with a key."

    public static let vanilla = Self()

    public init() {
        levelNames = Dictionary(uniqueKeysWithValues: LockDifficulty.allCases.map { ($0, $0.name) })
    }

    public func keyNotice(key: String, isContainer: Bool) -> String {
        isContainer ? openedContainer : SettingTextFormat.fill(openedWithKey, [key])
    }

    public func name(of band: LockDifficulty) -> String {
        levelNames[band] ?? band.name
    }

    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> Self {
        var settings = vanilla
        func word(_ editorID: String) -> String? {
            store.text(editorID).flatMap { text($0) }
        }
        for band in LockDifficulty.allCases {
            if let name = word("sLockLevelName\(band.settingSuffix)") {
                settings.levelNames[band] = name
            }
        }
        settings.unlock = word("sUnlock") ?? settings.unlock
        settings.requiresKey = word("sImpossibleLock") ?? settings.requiresKey
        settings.outOfLockpicks = word("sOutOfLockpicks") ?? settings.outOfLockpicks
        store.read("sNoLockPickIfCrimeAlert", into: &settings, \.pursued, text: text)
        store.read("sOpenWithKey", into: &settings, \.openedWithKey, text: text)
        store.read("sOpenedContainer", into: &settings, \.openedContainer, text: text)
        return settings
    }
}
