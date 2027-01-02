// Whether the game files are on the phone, how far a copy is, and what is missing.

import OpenSkyGameData
import OpenSkyLaunch
import SwiftUI

struct GameFilesStatus: View {
    let model: GameFilesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.state {
            case .waiting:
                Label("No game files yet", systemImage: "folder.badge.questionmark")
                    .font(.headline)
            case let .copying(bytes):
                Label("Reading the game files", systemImage: "arrow.down.circle")
                    .font(.headline)
                ProgressView(
                    value: min(Double(bytes), Double(CopiedGameFiles.expectedBytes)),
                    total: Double(CopiedGameFiles.expectedBytes)
                )
                Text("\(size(bytes)) of about \(size(CopiedGameFiles.expectedBytes))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Check now", action: model.checkNow)
                    .buttonStyle(.bordered)
            case let .checked(summary):
                checked(summary)
            case let .failed(message):
                Label("The app folder is not ready", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(message).foregroundStyle(.secondary)
            }
            if let shortfall = model.shortfall, !isComplete {
                Label(
                    "Free \(size(shortfall)) more on this iPhone first.",
                    systemImage: "externaldrive.badge.exclamationmark"
                )
                .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
    }

    private var isComplete: Bool {
        if case let .checked(summary) = model.state { summary.isComplete } else { false }
    }

    @ViewBuilder
    private func checked(_ summary: GameInstallSummary) -> some View {
        if summary.isComplete {
            Label("The game files are ready", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)
            Text(summary.countLine).foregroundStyle(.secondary)
        } else {
            Label("Some game files need another copy", systemImage: "exclamationmark.triangle")
                .font(.headline)
                .foregroundStyle(.orange)
            ForEach(summary.problems.map(\.message), id: \.self) { message in
                Text(message)
            }
            Text("Copy these files from your computer again.").foregroundStyle(.secondary)
            Button("Check again", action: model.checkNow)
                .buttonStyle(.bordered)
        }
    }

    private func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
