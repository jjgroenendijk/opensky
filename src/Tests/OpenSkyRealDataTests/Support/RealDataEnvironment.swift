import Foundation
import Metal
@testable import OpenSkyGameData

/// The install and GPU a gated suite runs against, resolved once per test run.
nonisolated enum RealDataEnvironment {
    /// Only `OPENSKY_DATA_ROOT` opens the install, so a machine without it skips.
    static let dataRoot: GameDataRoot? = {
        let path = ProcessInfo.processInfo.environment[GameDataLocator.environmentKey]
        guard let path, !path.isEmpty else { return nil }
        return try? GameDataLocator.locate()
    }()

    static let device: (any MTLDevice)? = {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4)
        else { return nil }
        return device
    }()

    static var hasDataRoot: Bool {
        dataRoot != nil
    }

    static var canRender: Bool {
        dataRoot != nil && device != nil
    }

    /// A frame-time gate measures the engine, not `-Onone`, so it needs the
    /// optimised build that `make test PLAN=Perf` makes.
    static var canTimeFrames: Bool {
        #if OPENSKY_OPTIMIZED
            canRender
        #else
            false
        #endif
    }

    /// A cost gate on code that reads no game data, in the same optimised build.
    static var canTimeCode: Bool {
        #if OPENSKY_OPTIMIZED
            true
        #else
            false
        #endif
    }
}
