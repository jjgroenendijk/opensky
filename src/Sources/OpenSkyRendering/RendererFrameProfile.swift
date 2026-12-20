// Starts and stops a frame profile recording on the live frame loop
// (docs/opensky/tools/frame-profiler.md).

public import OpenSkyFormatsCore

extension Renderer {
    /// Turns on pass timing, so each render pass's GPU time is a stage too.
    public func startFrameProfile(_ sink: any FrameProfileSink) {
        stopFrameProfile()
        if passTimer == nil {
            setPassTimingEnabled(true)
            profileOwnsPassTimer = passTimer != nil
        }
        let profiler = profiler
        passTimer?.onResolve = { frame in
            for pass in GPUPass.allCases {
                if let milliseconds = frame[pass] {
                    profiler.addGPU(pass.rawValue, milliseconds: milliseconds)
                }
            }
        }
        profiler.start(sink)
    }

    public func stopFrameProfile() {
        profiler.stop()
        passTimer?.onResolve = nil
        if profileOwnsPassTimer {
            setPassTimingEnabled(false)
            profileOwnsPassTimer = false
        }
    }
}
