// The space the app's caches take, and the button that deletes them.

import OpenSkyAssetCache
import OpenSkyFormatsCore
import SwiftUI

struct CacheSection: View {
    @State private var bytes: Int64?
    @State private var problem: String?
    @State private var asks = false

    var body: some View {
        Section {
            LabeledContent("Caches") {
                if let bytes {
                    Text(bytes, format: .byteCount(style: .file))
                } else {
                    ProgressView()
                }
            }
            Button("Delete caches", role: .destructive) { asks = true }
                .disabled((bytes ?? 0) == 0)
                .confirmationDialog(
                    "Delete caches?", isPresented: $asks, titleVisibility: .visible
                ) {
                    Button("Delete caches", role: .destructive) { clear() }
                } message: {
                    Text("Your game files and saves stay. The next start takes longer.")
                }
        } header: {
            Text("Storage")
        } footer: {
            if let problem {
                Text(problem)
            }
        }
        .task { bytes = await Self.measure() }
    }

    private func clear() {
        do {
            try AppCaches.standard().clear()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        Task { bytes = await Self.measure() }
    }

    @concurrent
    private static func measure() async -> Int64 {
        attempt { try AppCaches.standard() }?.bytes() ?? 0
    }
}
