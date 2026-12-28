// The save world names slots, maps file errors to save failures, and guards Skyrim imports.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
@testable import OpenSkySessionAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct SaveGameWorldTests {
    private let host = SessionHost()

    /// With no region map name, the save takes the cell's name; with no cell, "Unknown".
    @Test func theSaveLocationIsTheCellsName() {
        let snapshot = SaveSnapshot(game: host)
        #expect(snapshot.locationName() == "Unknown")
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x1234))
        host.fakeStreamer.playerCellNames = (cell: .inline("Bleak Falls Barrow"), world: nil)
        host.fakeMapWorld.textValueKindResult = "Bleak Falls Barrow"
        #expect(snapshot.locationName() == "Bleak Falls Barrow")
        host.fakeStreamer.playerCellNames = (cell: nil, world: nil)
        #expect(snapshot.locationName() == "Wilderness")
    }

    @Test func aNewSlotSkipsTakenNames() {
        #expect(SaveGameWorldAdapter.newSlotName(existing: []) == "Save 1")
        #expect(SaveGameWorldAdapter.newSlotName(existing: ["Save 2"]) == "Save 3")
    }

    @Test func fileErrorsBecomeSaveFailures() {
        let full = SaveGameWorldAdapter.failure(CocoaError(.fileWriteOutOfSpace))
        let posix = SaveGameWorldAdapter.failure(POSIXError(.ENOSPC))
        let missing = SaveGameWorldAdapter.failure(CocoaError(.fileReadNoSuchFile))
        let device = SaveGameWorldAdapter.failure(CocoaError(.fileReadNoPermission))
        #expect(full as? SaveFailure == .outOfDiskSpace)
        #expect(posix as? SaveFailure == .outOfDiskSpace)
        #expect(missing as? SaveFailure == .fileNotFound)
        #expect(device as? SaveFailure == .deviceError)
        #expect(SaveGameWorldAdapter.failure(SaveFailure.corrupt) as? SaveFailure == .corrupt)
    }

    @Test func aSkyrimSaveHasAnImportSlot() {
        let slot = SkyrimSaveImport.slot(for: URL(filePath: "/saves/a.ess"))
        #expect(SkyrimSaveImport.isImport(slot))
        #expect(!SkyrimSaveImport.isImport("Save 1"))
    }

    @Test func withoutScriptsOrDataSavingIsOpenWithVanillaTexts() {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(!saves.isSavingDisabled)
        #expect(saves.saveTexts == .vanilla)
        saves.resetPlayTime()
        #expect(saves.lastSaveDate == nil)
        #expect(saves.saveRows.isEmpty)
    }

    @Test func aDyingPlayerCannotSave() {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeRagdoll.playerDeath.phase = .bleedingOut(seconds: 1)
        #expect(!saves.isSavingDisabled)
        for phase in [PlayerDeathPhase.dead(seconds: 0), .reloading] {
            host.fakeRagdoll.playerDeath.phase = phase
            #expect(saves.isSavingDisabled)
        }
    }

    @Test(arguments: [
        (MountPhase.none, false), (.mounting(elapsed: 0), true), (.riding, false),
        (.dismounting(elapsed: 0), true)
    ])
    func aPlayerGettingOnOrOffAMountCannotSave(phase: MountPhase, isDisabled: Bool) {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        host.fakeMounts.phase = phase
        #expect(saves.isSavingDisabled == isDisabled)
    }

    /// The fake has no texts, so a quickload that went on would stop the test.
    @Test func theQuickloadKeyDoesNothingWhileAMenuForbidsLoading() {
        host.fakeMenuMode.stack = MenuStack(identifiers: [.inventoryMenu])
        SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        ).quickload()
        #expect(host.fakeMapWorld.settingTextsCallCount == 0)
    }

    @Test func aPlayerInAPairedAnimationCannotSave() {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let idles = FakeIdlePort()
        idles.pairedAnimationResult = PairedAnimationPlay(
            lead: .player, partner: .generated(1), idle: "Kill", event: "Kill", start: 0
        )
        host.fakeIdleWorld.idles = idles
        #expect(saves.isSavingDisabled)
        #expect(idles.pairedAnimationCalls == [.player])
    }

    /// An unread list says nothing about the saves, so Load stays open until it is read.
    @Test func anEmptySaveListDisablesLoad() async {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        #expect(!saves.isLoadingDisabled)
        await saves.refreshSaveRows()
        #expect(saves.isLoadingDisabled == saves.saveRows.isEmpty)
    }

    @Test func deletingAnImportedSaveDoesNothing() async throws {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let slot = SkyrimSaveImport.slot(for: URL(filePath: "/saves/a.ess"))
        try await saves.deleteSave(slot: slot)
        #expect(host.fakeRuntimeStateWorld.deleteSaveCalls.isEmpty)
    }

    @Test func aDeletedSaveTellsTheOpenMenu() async throws {
        let saves = SaveGameWorldAdapter(
            game: host,
            now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        saves.onSaveFilesChanged()
        var changes = 0
        saves.onSaveFilesChanged = { changes += 1 }
        try await saves.deleteSave(slot: "Save 1")
        #expect(changes == 1)
    }
}
