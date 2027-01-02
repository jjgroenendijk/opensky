// Writes what this phone's GPU can do, and the memory, frame time, and heat over time, to
// `Library/Application Support/OpenSky/device-report.json`.

import AVFAudio
import Darwin
import Foundation
import Metal
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLoading
import OpenSkyPlay
import OpenSkyRendering
import OpenSkyWorldInterface
import UIKit

final class DeviceReport {
    struct Sample: Codable {
        let seconds: Double
        /// What iOS still lets the app take before it ends the app.
        let availableMemoryMB: Int
        let footprintMB: Int
        let metalMemoryMB: Int
        /// The average since the sample before.
        let frameMS: Double?
        /// A `ProcessInfo.ThermalState` raw value, 0 to 3.
        let heat: Int
        let savesPower: Bool
        /// A `LoadRelief` raw value, 0 to 3.
        let relief: Int
        let sound: String
        /// The phone's own volume, 0 to 1, and where the sound goes.
        let volume: Float
        let outputs: [String]
    }

    struct Content: Codable {
        var system: String
        var gpu: String
        var families: [String]
        var placementSparse: Bool
        var rayTracing: Bool
        var recommendedWorkingSetMB: Int
        var memoryBeforeLoadMB: Int
        var loadSeconds: Double?
        var loadStages: [String] = []
        var samples: [Sample] = []
    }

    private static let samplePause = Duration.seconds(5)
    private static let families: [(String, MTLGPUFamily)] = [
        ("apple7", .apple7), ("apple8", .apple8), ("apple9", .apple9), ("apple10", .apple10),
        ("metal3", .metal3), ("metal4", .metal4)
    ]

    private weak var run: GameRun?
    private let device: (any MTLDevice)?
    private var content: Content
    private let started = Date()
    private var lastFrame: (index: Int, time: Date)?

    init(run: GameRun) {
        self.run = run
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        content = Content(
            system: "iOS \(UIDevice.current.systemVersion)",
            gpu: device?.name ?? "none",
            families: Self.families.filter { device?.supportsFamily($0.1) == true }.map(\.0),
            placementSparse: Self.hasPlacementSparse(device),
            rayTracing: device?.supportsRaytracing ?? false,
            recommendedWorkingSetMB: Self.megabytes(device?.recommendedMaxWorkingSetSize ?? 0),
            memoryBeforeLoadMB: Self.megabytes(UInt64(os_proc_available_memory()))
        )
        if let load = run.worldLoadReport {
            content.loadSeconds = load.total / .seconds(1)
            content.loadStages = load.timeline.slowestFirst.map {
                "\($0.stage.title): \($0.duration.secondsText)"
            }
        }
        write()
        Task { [weak self] in
            while let self, self.run != nil {
                sample()
                guard await attempt({ try await Task.sleep(for: Self.samplePause) }) != nil else {
                    return
                }
            }
        }
    }

    /// Milliseconds a frame since the last call; nil at first and while the game stands still.
    private func frameTime() -> Double? {
        guard let index = run?.renderer?.frameIndex else { return nil }
        let now = Date()
        defer { lastFrame = (index, now) }
        guard let lastFrame, index > lastFrame.index else { return nil }
        return now.timeIntervalSince(lastFrame.time) * 1000 / Double(index - lastFrame.index)
    }

    private func sample() {
        let phone = ProcessInfo.processInfo
        let audio = AVAudioSession.sharedInstance()
        content.samples.append(Sample(
            seconds: Date().timeIntervalSince(started),
            availableMemoryMB: Self.megabytes(UInt64(os_proc_available_memory())),
            footprintMB: Self.megabytes(Self.footprint()),
            metalMemoryMB: Self.megabytes(UInt64(device?.currentAllocatedSize ?? 0)),
            frameMS: frameTime(),
            heat: phone.thermalState.rawValue,
            savesPower: phone.isLowPowerModeEnabled,
            relief: run?.loadRelief.rawValue ?? 0,
            sound: run?.soundSummary ?? "off",
            volume: audio.outputVolume,
            outputs: audio.currentRoute.outputs.map(\.portType.rawValue)
        ))
        write()
    }

    private func write() {
        attempt {
            let folder = URL.applicationSupportDirectory.appending(path: "OpenSky")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(content).write(to: folder.appending(path: "device-report.json"))
        }
    }

    private static func hasPlacementSparse(_ device: (any MTLDevice)?) -> Bool {
        guard #available(iOS 26.4, *) else { return false }
        return device?.supportsPlacementSparse ?? false
    }

    private static func megabytes(_ bytes: UInt64) -> Int {
        Int(bytes / 1_048_576)
    }

    /// The memory iOS counts against the app's limit.
    private static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            unsafe pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                unsafe task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
