// The list of saves, newest first. A save that cannot be read says why.

import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkySave
import OpenSkySaveInterface
import SwiftUI

struct SavesScreen: View {
    let game: PhoneGame
    let files: CopiedGameFiles

    @State private var saves: [OpenSkySaveSlotListing]?

    var body: some View {
        List(saves ?? [], id: \.slot) { save in
            Button {
                game.start(.save(slot: save.slot), files: files)
            } label: {
                SaveRow(save: save)
            }
            .disabled(save.error != nil)
        }
        .overlay {
            if saves == nil {
                ProgressView()
            } else if saves?.isEmpty == true {
                ContentUnavailableView("No saves yet", systemImage: "tray")
            }
        }
        .navigationTitle("Load a save")
        .task { saves = await Self.read() }
    }

    @concurrent
    private static func read() async -> [OpenSkySaveSlotListing] {
        let listings = attempt { try OpenSkySaveStore.defaultStore().listings() } ?? []
        return listings.sorted { $0.modified > $1.modified }
    }
}

private struct SaveRow: View {
    let save: OpenSkySaveSlotListing

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(save.modified, format: .dateTime).foregroundStyle(.secondary)
            if let error = save.error {
                Text(error).foregroundStyle(.orange)
            }
        }
    }

    private var title: String {
        guard let summary = save.summary?.summary else { return save.slot }
        return "\(summary.characterName), level \(summary.level), \(summary.locationName)"
    }
}
