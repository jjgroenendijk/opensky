// The first screen: whether the game files are ready, and the ways to start the game.

import OpenSkyGameData
import OpenSkyLaunch
import OpenSkySave
import SwiftUI
import UIKit

struct StartScreen: View {
    let files: GameFilesModel
    let game: PhoneGame

    @State private var offer = ContinueOffer.noSaves

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let message = game.message {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    if let copied = files.readyFiles {
                        StartButtons(game: game, files: copied, offer: offer)
                    }
                    GameFilesStatus(model: files)
                    if files.readyFiles == nil {
                        CopyInstructions()
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(24)
            }
            .navigationTitle("OpenSky")
            .toolbar {
                NavigationLink {
                    SettingsScreen(installURL: files.readyFiles?.installURL)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .task { await files.follow() }
        .task { offer = await OpenSkySaveStore.continueOffer() }
        .onChange(of: files.readyFiles, initial: true) { _, copied in
            guard let copied else { return }
            SettingsModel.prepareFirstStart(installURL: copied.installURL)
            game.startFromArguments(files: copied)
        }
        .onChange(of: files.isCopying, initial: true) { _, isCopying in
            UIApplication.shared.isIdleTimerDisabled = isCopying
        }
    }
}

private struct StartButtons: View {
    let game: PhoneGame
    let files: CopiedGameFiles
    let offer: ContinueOffer

    var body: some View {
        VStack(spacing: 12) {
            if let slot = offer.slot {
                Button {
                    game.start(.save(slot: slot), files: files)
                } label: {
                    VStack(spacing: 2) {
                        Text("Continue").font(.headline)
                        Text(offer.title).font(.subheadline)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            Button {
                game.start(.newGame, files: files)
            } label: {
                Text("New game").frame(maxWidth: .infinity)
            }
            NavigationLink {
                SavesScreen(game: game, files: files)
            } label: {
                Text("Load a save").frame(maxWidth: .infinity)
            }
            Button {
                game.start(.titleScreen, files: files)
            } label: {
                Text("Open the title screen").frame(maxWidth: .infinity)
            }
            NavigationLink {
                GraphicsScreen(model: SettingsModel(installURL: files.installURL))
            } label: {
                Text("Graphics").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}
