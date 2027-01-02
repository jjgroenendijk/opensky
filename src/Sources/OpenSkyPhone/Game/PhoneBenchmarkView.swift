// The phone's side of a benchmark tour. The tour draws the whole screen, at the display's
// own rate, and shows no readout.

import MetalKit
import OpenSkyAgentAdapters
import OpenSkyWorld
import OpenSkyWorldInterface

final class PhoneBenchmarkView: BenchmarkViewPort {
    private let view: MTKView
    var isOverlayEnabled = false

    init(view: MTKView) {
        self.view = view
    }

    var drawableSize: CGSize {
        view.drawableSize
    }

    func attachOverlay(enabled _: Bool) {}
    func showOverlay(_: BenchmarkTourSnapshot?) {}
    func detachOverlay() {}
    func applyWindowMode(_: BenchmarkRequest) {}
    func restoreWindowMode() {}

    func startUncappedFrames() -> Bool {
        false
    }

    func stopUncappedFrames() {}
}
