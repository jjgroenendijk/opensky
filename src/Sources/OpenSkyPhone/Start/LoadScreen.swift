// The world load: how far it is, and what it reads now.

import OpenSkyWorldInterface
import SwiftUI

struct LoadScreen: View {
    let game: PhoneGame

    private var fraction: Double {
        game.timeline.dataFraction(weighing: game.stageSeconds)
    }

    var body: some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text("Loading the game").font(.title2.bold())
            ProgressView(value: fraction) {
                Text(stages).foregroundStyle(.secondary).lineLimit(1)
            } currentValueLabel: {
                Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            .animation(.easeOut(duration: 0.4), value: fraction)
            if game.stageSeconds.isEmpty {
                Text("The first start takes longer, because the phone prepares the game files.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Cancel", action: game.cancelLoad)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: 480)
        .padding(32)
    }

    private var stages: String {
        let running = game.timeline.runningStages.map(\.title)
        return running.isEmpty ? "Opening the game files" : running.joined(separator: ", ")
    }
}
