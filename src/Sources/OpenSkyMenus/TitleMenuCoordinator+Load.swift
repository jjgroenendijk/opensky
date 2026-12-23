// The main menu movie's Load list: characters, their saves, the picture of the
// highlighted save, and the confirmed load. See docs/skyrim/ui/main-menu.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyRendering

extension TitleMenuCoordinator {
    /// One answer can make the movie call again, such as the first highlight after
    /// the save list fills, so this repeats a few rounds.
    static let loadCallRounds = 4

    /// Steps the movie, then answers what it asked for in those frames.
    public func tick(now: Double) {
        if creditsClosing {
            closeCredits()
        }
        guard movieLoaded, let renderer = world?.renderer else {
            framePacer = MenuMovieFramePacer()
            return
        }
        let rate = Double(renderer.swfRuntime?.movie.frameRate ?? 0)
        do {
            for _ in 0 ..< framePacer.ticks(at: now, frameRate: rate) {
                try renderer.advanceSWFRuntime()
            }
            if !creditsShown {
                renderer.swfRuntime.map(TitleMenuMovieBridge.followStateFocus(runtime:))
            }
        } catch {
            movie.record(error)
        }
        answerLoadCalls(renderer: renderer)
        if let request = pendingRequest {
            pendingRequest = nil
            apply(request)
        }
    }

    func answerLoadCalls(renderer: any RendererPort) {
        for _ in 0 ..< Self.loadCallRounds where !pendingLoadCalls.isEmpty {
            let calls = pendingLoadCalls
            pendingLoadCalls = []
            for call in calls {
                answer(call, renderer: renderer)
            }
        }
    }

    private func answer(_ call: TitleMenuLoadBridge.Call, renderer: any RendererPort) {
        let rows = saves?.saveRows ?? []
        let index = call.index
        switch call.request {
        case .characters:
            let names = TitleMenuLoadBridge.characters(rows)
            attempt {
                try renderer.updateSWFRuntime {
                    TitleMenuLoadBridge.fillCharacters(names, runtime: $0)
                }
            }
        case .characterSelected:
            let names = TitleMenuLoadBridge.characters(rows)
            let name = index.flatMap { names.indices.contains($0) ? names[$0] : nil }
            loadListRows = name.map { TitleMenuLoadBridge.saves(of: $0, in: rows) } ?? []
            let saves = loadListRows
            attempt {
                try renderer.updateSWFRuntime {
                    TitleMenuLoadBridge.fillSaves(saves, runtime: $0)
                }
            }
        case .screenshot:
            renderer.replaceSWFImage(
                TitleMenuLoadBridge.screenshotSlot,
                rgba: TitleMenuLoadBridge.screenshotPixels(loadListRow(index)?.picture),
                width: TitleMenuLoadBridge.screenshotWidth,
                height: TitleMenuLoadBridge.screenshotHeight
            )
            attempt { try renderer.updateSWFRuntime { $0.callMovie("ScreenshotReady") } }
        case .confirmLoad:
            attempt { try renderer.updateSWFRuntime { $0.callMovie("ConfirmOKToLoad") } }
        case .load:
            guard let row = loadListRow(index) else { return }
            load(row.slot)
        case .delete:
            deleteFromMovie(index: index)
        case .back, .stopLoading:
            break
        }
    }

    private func loadListRow(_ index: Int?) -> SaveSlotRow? {
        index.flatMap { loadListRows.indices.contains($0) ? loadListRows[$0] : nil }
    }

    /// The movie asked its own question and took the row out of its list, so the rows
    /// kept here lose it too. An import is a Skyrim save, which is never deleted.
    private func deleteFromMovie(index: Int?) {
        guard let row = loadListRow(index) else { return }
        loadListRows.removeAll { $0.slot == row.slot }
        guard !row.isImport else { return }
        deleteSave(slot: row.slot)
    }

    /// Deletes the save, then tells the movie which of Continue and Load are left.
    func deleteSave(slot: String) {
        guard let saves, deleteWork == nil else { return }
        deleteWork = Task {
            do {
                try await saves.deleteSave(slot: slot)
                let rows = await saves.refreshSaveRows()
                self.loadPage?.replaceRows(rows)
                self.publishSavesLeft(rows)
                self.lastResult = saves.saveTexts.deleted
            } catch {
                self.lastResult = "Delete failed: \(error)"
            }
            self.deleteWork = nil
        }
    }

    private func publishSavesLeft(_ rows: [SaveSlotRow]) {
        guard movieLoaded, let renderer = world?.renderer else { return }
        attempt {
            try renderer.updateSWFRuntime {
                TitleMenuLoadBridge.publishSavesLeft(rows, runtime: $0)
            }
        }
    }
}
