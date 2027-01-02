// "Memory for close-up detail": the texture streaming budget. Automatic follows
// the memory the GPU can use without trouble on this Mac, as Metal reports it,
// minus what is already allocated. docs/opensky/rendering/texture-streaming.md has the rule.

import Foundation

nonisolated public enum TextureBudget {
    /// The fixed choices after Automatic, in MiB.
    static let options = [128, 256, 512, 1024, 2048]

    /// The menu: Automatic, then the fixed choices kept for testing.
    public static var choiceTitles: [String] {
        ["Automatic"] + options.map { "\($0) MiB" }
    }

    public static let smallestBytes = 256 << 20
    public static let largestBytes = 4096 << 20

    /// A quarter of what is left of the working set, so meshes, render targets, and
    /// the next cells keep room. Rounded down to 64 MiB.
    /// `availableBytes` is what the system still lets the app take, where it has a limit.
    public static func automaticBytes(
        workingSetBytes: UInt64, allocatedBytes: UInt64, availableBytes: UInt64 = .max
    ) -> Int {
        let unused = workingSetBytes > allocatedBytes ? workingSetBytes - allocatedBytes : 0
        let free = min(unused, availableBytes)
        let quarter = Int(clamping: free / 4)
        let rounded = quarter / (64 << 20) * (64 << 20)
        return min(max(rounded, smallestBytes), largestBytes)
    }

    /// The bytes for the stored choice; index 0 is Automatic.
    public static func bytes(
        choice: Int, workingSetBytes: UInt64, allocatedBytes: UInt64,
        availableBytes: UInt64 = .max
    ) -> Int {
        let options = options
        guard choice > 0 else {
            return automaticBytes(
                workingSetBytes: workingSetBytes, allocatedBytes: allocatedBytes,
                availableBytes: availableBytes
            )
        }
        return options[min(choice - 1, options.count - 1)] << 20
    }

    /// The budget after a memory warning: half, and never below the smallest.
    public static func reduced(_ bytes: Int) -> Int {
        max(bytes / 2, min(bytes, smallestBytes))
    }
}
