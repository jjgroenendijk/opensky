// The steps to copy the game over a cable. iOS shows an app's folder in Finder and in
// Apple's Windows app, but not in Windows Explorer, so the steps name the right program.

import SwiftUI

struct CopyInstructions: View {
    private enum Computer: String, CaseIterable {
        case mac = "Mac"
        case windows = "Windows PC"

        var steps: [String] {
            switch self {
            case .mac:
                [
                    "Connect this iPhone to the Mac with a cable.",
                    "Open Finder and select the iPhone in the sidebar.",
                    "Open the Files tab.",
                    "Drag the Skyrim Special Edition folder onto OpenSky."
                ]
            case .windows:
                [
                    "Install the Apple Devices app from the Microsoft Store.",
                    "Connect this iPhone to the PC with a cable and select it in the app.",
                    "Open Files and select OpenSky.",
                    "Drag the Skyrim Special Edition folder onto OpenSky. "
                        + "If that does not work, drag all files from its Data folder."
                ]
            }
        }

        var note: String? {
            self == .windows ? "The folder does not show in Windows Explorer." : nil
        }
    }

    @State private var computer = Computer.mac

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Copy your game").font(.title2.bold())
            Picker("Computer", selection: $computer) {
                ForEach(Computer.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            ForEach(Array(computer.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)").bold().monospacedDigit()
                    Text(step)
                }
                .accessibilityElement(children: .combine)
            }
            if let note = computer.note {
                Text(note).foregroundStyle(.secondary)
            }
            Text(
                "To find the folder, right-click the game in Steam and choose "
                    + "Manage > Browse local files."
            )
            .foregroundStyle(.secondary)
            Text("The files are about 16 GB. OpenSky only reads them.")
                .foregroundStyle(.secondary)
        }
    }
}
