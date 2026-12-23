// A loading screen's MOD2 camera path, read the way the game reads it: the
// `CameraPath` sequence moves the `CameraPathNode`, and the node's place and
// turn set the scene camera (docs/skyrim/ui/loading-screens.md#camera).

import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import simd

nonisolated public struct LoadingCameraPath: Sendable {
    static let sequenceName = "CameraPath"
    static let nodeName = "CameraPathNode"

    let sequence: NIFSequence?
    let channel: NIFTransformChannel?
    /// The node's place when the sequence does not move it.
    let rest: SIMD3<Float>
    let restRotation: simd_quatf

    init(
        sequence: NIFSequence?, channel: NIFTransformChannel?, rest: SIMD3<Float>,
        restRotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    ) {
        self.sequence = sequence
        self.channel = channel
        self.rest = rest
        self.restRotation = restRotation
    }

    public init(file: NIFFile) throws {
        let sequence = try file.sequences().first { $0.name == Self.sequenceName }
        let channel = sequence?.tracks.lazy.compactMap { track -> NIFTransformChannel? in
            guard
                track.target == .node(Self.nodeName),
                case let .transform(channel) = track.channel else { return nil }
            return channel
        }.first
        let camera = attempt { try NIFCameraTrack(file: file) }
        self.init(
            sequence: sequence, channel: channel, rest: camera?.translation(at: 0) ?? .zero,
            restRotation: camera?.rotation(at: 0) ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        )
    }

    /// The first pose is taken this long after the path starts.
    static let firstPoseSeconds: Float = 0.001

    /// The node's place `seconds` after the screen showed. The sequence's own cycle
    /// decides whether the path loops or holds its end.
    public func nodePosition(after seconds: Double) -> SIMD3<Float> {
        guard let channel, let time = keyTime(after: seconds) else { return rest }
        return channel.translation(at: time) ?? rest
    }

    /// The node's rotation at the same moment.
    public func nodeRotation(after seconds: Double) -> simd_quatf {
        guard let channel, let time = keyTime(after: seconds) else { return restRotation }
        return channel.rotation(at: time) ?? restRotation
    }

    private func keyTime(after seconds: Double) -> Float? {
        sequence?.keyTime(after: Float(seconds) + Self.firstPoseSeconds)
    }
}
