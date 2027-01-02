// Unit tests for GameDataLocator resolution order and fail-loud behavior.
// Fixtures are synthetic temp directories with empty marker files — never game data.

import Foundation
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct GameDataLocatorTests {
    /// Builds a synthetic install: `<root>/Data/Skyrim.esm` (empty file).
    private func makeInstall(named name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "opensky-tests-\(name)-\(UUID().uuidString)")
        let data = root.appending(path: "Data")
        try FileManager.default.createDirectory(
            at: data,
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(
            atPath: data.appending(path: "Skyrim.esm").path,
            contents: nil
        )
        return root
    }

    private func emptyDefaults() -> UserDefaults {
        ScratchDefaults() ?? .standard
    }

    private let missing = URL(filePath: "/nonexistent/opensky-tests", directoryHint: .isDirectory)

    @Test func environmentOverrideWins() throws {
        let install = try makeInstall(named: "env")
        defer { try? FileManager.default.removeItem(at: install) }

        let root = try GameDataLocator.locate(
            environment: [GameDataLocator.environmentKey: install.path(percentEncoded: false)],
            userDefaults: emptyDefaults(),
            defaultInstall: missing
        )
        #expect(root.source == .environment)
        #expect(root.installURL.standardizedFileURL == install.standardizedFileURL)
        #expect(root.dataURL.lastPathComponent == "Data")
    }

    @Test func filesCopiedToAPhoneAreFoundWithTheirFolder() throws {
        let install = try makeInstall(named: "copied")
        defer { try? FileManager.default.removeItem(at: install) }
        let root = try GameDataLocator.locate(
            environment: [:],
            copiedFiles: install,
            userDefaults: emptyDefaults(),
            defaultInstall: missing
        )
        #expect(root.source == .copied)
        #expect(root.installURL.standardizedFileURL == install.standardizedFileURL)
        #expect(root.dataURL.lastPathComponent == "Data")
        #expect(GameDataLocator.copiedFilesFolder == nil, "a Mac has no such folder")
    }

    @Test func overridePointingAtDataFolderIsAccepted() throws {
        let install = try makeInstall(named: "datadir")
        defer { try? FileManager.default.removeItem(at: install) }
        let data = install.appending(path: "Data")

        let root = try GameDataLocator.locate(
            environment: [GameDataLocator.environmentKey: data.path(percentEncoded: false)],
            userDefaults: emptyDefaults(),
            defaultInstall: missing
        )
        #expect(root.dataURL.standardizedFileURL == data.standardizedFileURL)
        #expect(root.installURL.standardizedFileURL == install.standardizedFileURL)
    }

    @Test func invalidEnvironmentOverrideFailsWithoutFallback() throws {
        // Valid installs exist behind both fallback sources; the bad override must
        // still fail loud instead of silently using them.
        let install = try makeInstall(named: "fallback")
        defer { try? FileManager.default.removeItem(at: install) }
        let defaults = emptyDefaults()
        defaults.set(install.path(percentEncoded: false), forKey: GameDataLocator.defaultsKey)

        #expect(throws: GameDataError.overrideInvalid(source: .environment, path: "/nope")) {
            try GameDataLocator.locate(
                environment: [GameDataLocator.environmentKey: "/nope"],
                userDefaults: defaults,
                defaultInstall: install
            )
        }
    }

    @Test func userDefaultsOverrideUsedWhenNoEnvironment() throws {
        let install = try makeInstall(named: "defaults")
        defer { try? FileManager.default.removeItem(at: install) }
        let defaults = emptyDefaults()
        defaults.set(install.path(percentEncoded: false), forKey: GameDataLocator.defaultsKey)

        let root = try GameDataLocator.locate(
            environment: [:],
            userDefaults: defaults,
            defaultInstall: missing
        )
        #expect(root.source == .userDefaults)
    }

    @Test func aCommandLinePathNamesItsOptionWhenInvalid() throws {
        let error = GameDataError.overrideInvalid(source: .commandLine, path: "/nope")
        #expect(throws: error) { try GameDataLocator.locate(commandLinePath: "/nope") }
        let text = error.localizedDescription
        #expect(text.contains("--data-root") && !text.contains("environment variable"))
        #expect(!text.contains("Settings"))
        let install = try makeInstall(named: "option")
        defer { try? FileManager.default.removeItem(at: install) }
        let root = try GameDataLocator.locate(commandLinePath: install.path(percentEncoded: false))
        #expect(root.source == .commandLine)
    }

    @Test func invalidDefaultsOverrideFailsWithoutFallback() throws {
        let install = try makeInstall(named: "steam")
        defer { try? FileManager.default.removeItem(at: install) }
        let defaults = emptyDefaults()
        defaults.set("/nope", forKey: GameDataLocator.defaultsKey)

        #expect(throws: GameDataError.overrideInvalid(source: .userDefaults, path: "/nope")) {
            try GameDataLocator.locate(
                environment: [:],
                userDefaults: defaults,
                defaultInstall: install
            )
        }
    }

    @Test func fallsBackToSteamDefaultWhenNothingConfigured() throws {
        let install = try makeInstall(named: "steamdefault")
        defer { try? FileManager.default.removeItem(at: install) }

        let root = try GameDataLocator.locate(
            environment: [:],
            userDefaults: emptyDefaults(),
            defaultInstall: install
        )
        #expect(root.source == .steamDefault)
        #expect(root.installURL == install)
    }

    @Test func nothingFoundThrowsWithSearchedPaths() {
        #expect(throws: GameDataError.notFound(searched: [missing.path(percentEncoded: false)])) {
            try GameDataLocator.locate(
                environment: [:],
                userDefaults: emptyDefaults(),
                defaultInstall: missing
            )
        }
    }

    @Test func hostWithholdsPersistentSources() {
        // The test host is the app bundle, so the app's defaults or the Steam
        // path would point unit tests at the real install, where a blocking
        // read can hang `make test`.
        #expect(GameDataLocator.isRunningInTestHost)
        #expect(GameDataLocator.persistedRootDefaults == nil)
        #expect(GameDataLocator.defaultInstallCandidate == nil)
        #expect(GameDataLocator.steamLibraryCandidates.isEmpty)
    }

    @Test func withheldSourcesResolveToNotFound() {
        // Same call the app makes, minus the environment variable: with both
        // persistent sources withheld there is nothing left to search.
        #expect(throws: GameDataError.notFound(searched: [])) {
            try GameDataLocator.locate(
                environment: [:],
                userDefaults: GameDataLocator.persistedRootDefaults,
                defaultInstall: GameDataLocator.defaultInstallCandidate,
                steamLibraries: GameDataLocator.steamLibraryCandidates
            )
        }
    }

    @Test func environmentStillWinsWithSourcesWithheld() throws {
        // Real-data suites gate on the env var and then call `locate()`, so the
        // withholding must not disturb them.
        let install = try makeInstall(named: "withheld-env")
        defer { try? FileManager.default.removeItem(at: install) }

        let root = try GameDataLocator.locate(
            environment: [GameDataLocator.environmentKey: install.path(percentEncoded: false)],
            userDefaults: nil,
            defaultInstall: nil
        )
        #expect(root.source == .environment)
    }

    @Test func notFoundWithoutSearchedPathsStillExplainsRemedy() {
        let message = GameDataError.notFound(searched: []).errorDescription
        #expect(message?.contains("No folder was searched.") == true)
        #expect(message?.contains("Choose the game folder in Settings") == true)
    }

    @Test func findsTheInstallInASteamLibrary() throws {
        let install = try makeInstall(named: "library")
        defer { try? FileManager.default.removeItem(at: install) }

        let root = try GameDataLocator.locate(
            environment: [:],
            userDefaults: emptyDefaults(),
            defaultInstall: missing,
            steamLibraries: [missing, install]
        )
        #expect(root.source == .steamLibrary)
        #expect(root.installURL == install)
    }

    @Test func notFoundListsEverySearchedFolderOnce() {
        let other = URL(filePath: "/nonexistent/other", directoryHint: .isDirectory)
        let expected = [missing, other].map { $0.path(percentEncoded: false) }
        #expect(throws: GameDataError.notFound(searched: expected)) {
            try GameDataLocator.locate(
                environment: [:],
                userDefaults: emptyDefaults(),
                defaultInstall: missing,
                steamLibraries: [missing, other]
            )
        }
    }

    @Test func saveUserChoicePersistsValidInstall() throws {
        let install = try makeInstall(named: "choice")
        defer { try? FileManager.default.removeItem(at: install) }
        let defaults = emptyDefaults()
        let path = install.path(percentEncoded: false)

        let saved = try GameDataLocator.saveUserChoice(path: path, userDefaults: defaults)
        #expect(saved.installURL.standardizedFileURL == install.standardizedFileURL)
        #expect(defaults.string(forKey: GameDataLocator.defaultsKey) == path)

        let located = try GameDataLocator.locate(
            environment: [:],
            userDefaults: defaults,
            defaultInstall: missing
        )
        #expect(located.source == .userDefaults)
    }

    @Test func saveUserChoiceRejectsInvalidPathAndKeepsSetting() throws {
        let install = try makeInstall(named: "keep")
        defer { try? FileManager.default.removeItem(at: install) }
        let defaults = emptyDefaults()
        let kept = install.path(percentEncoded: false)
        defaults.set(kept, forKey: GameDataLocator.defaultsKey)

        #expect(throws: GameDataError.overrideInvalid(source: .userDefaults, path: "/nope")) {
            try GameDataLocator.saveUserChoice(path: "/nope", userDefaults: defaults)
        }
        #expect(defaults.string(forKey: GameDataLocator.defaultsKey) == kept)
    }

    @Test func clearUserChoiceRemovesSetting() {
        let defaults = emptyDefaults()
        defaults.set("/somewhere", forKey: GameDataLocator.defaultsKey)

        GameDataLocator.clearUserChoice(userDefaults: defaults)
        #expect(defaults.string(forKey: GameDataLocator.defaultsKey) == nil)
    }

    @Test func directoryWithoutSkyrimEsmIsRejected() throws {
        // A folder that exists but holds no Data/Skyrim.esm is not an install.
        let empty = FileManager.default.temporaryDirectory
            .appending(path: "opensky-tests-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        let path = empty.path(percentEncoded: false)

        #expect(throws: GameDataError.overrideInvalid(source: .environment, path: path)) {
            try GameDataLocator.locate(
                environment: [GameDataLocator.environmentKey: path],
                userDefaults: emptyDefaults(),
                defaultInstall: missing
            )
        }
    }
}
