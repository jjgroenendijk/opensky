// Brings the sound back after the device took the output away: a call, or headphones that
// were connected or removed. The engine has then stopped, and its player nodes with it.

import AVFAudio

extension WorldAudioEngine {
    /// Stops the output and keeps every source, until `restart()`.
    public func suspend() {
        guard isEnabled, isRunning else { return }
        holdSources()
        engine.stop()
    }

    public func restartIfStopped() {
        guard isEnabled, !isRunning else { return }
        restart()
    }

    /// Starts the engine on the output the device has now, and plays every source on. Each
    /// node drops its old buffers first, so no sound plays twice. A stream goes on from the
    /// buffer that was playing, and a short sound that was cut off ends.
    public func restart() {
        guard isEnabled else { return }
        holdSources()
        engine.stop()
        if engine.manualRenderingMode != .offline {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        }
        startEngine()
        guard isRunning else { return }
        for source in sources {
            continuePlaying(source)
        }
    }

    private func holdSources() {
        releasePooledNodes()
        for source in sources {
            source.streamer?.hold()
            source.node.stop()
        }
    }

    private func continuePlaying(_ source: ActiveAudioSource) {
        if let streamer = source.streamer {
            streamer.resume()
        } else if let loop = source.loopBuffer, !source.released {
            source.node.scheduleBuffer(loop, at: nil, options: .loops, completionHandler: nil)
        } else {
            source.bufferFinished = true
        }
        if !source.mixPaused {
            source.node.play()
        }
    }
}
