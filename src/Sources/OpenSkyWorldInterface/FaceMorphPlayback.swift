// Actor-local FaceGen expression composition and frame-safe GPU upload.
// TRI deltas are composed on the CPU because the named target set is sparse
// and controlled by the developer readout; the vertex shader consumes one
// position/normal delta pair per face vertex before skinning.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import simd
import Synchronization

nonisolated public struct FaceMorphAssociationMiss: Equatable, Sendable {
    public let headPart: FormID
    public let reason: String

    public init(headPart: FormID, reason: String) {
        self.headPart = headPart
        self.reason = reason
    }
}

nonisolated public protocol LipMorphWeightApplying: AnyObject, Sendable {
    var actor: FormID { get }
    var targetNames: [String] { get }

    @discardableResult
    func setLipWeights(_ weights: [String: Float]) -> Int

    @discardableResult
    func clearLipWeights() -> Int
}

/// What moves the four `Look` shapes of a face.
nonisolated public enum FaceEyeShapes: Equatable, Sendable {
    /// The other layers.
    case free
    /// The eye drift, over every other layer.
    case driven([String: Float])
    /// The last drift, until a lip track moves the shapes.
    case held
}

nonisolated public final class FaceMorphPlayback: RenderAnimation, LipMorphWeightApplying {
    nonisolated private struct State {
        var manualWeights: [String: Float] = [:]
        var lipWeights: [String: Float] = [:]
        /// Emotion and blinking, set each frame by the face morph coordinator.
        var expressionWeights: [String: Float] = [:]
        var eyes = FaceEyeShapes.free
        /// The `Look` weights the eye drift put over the other layers.
        var eyeWeights: [String: Float]?
        var unknownTargetCount = 0

        var weights: [String: Float] {
            var combined = manualWeights
            for layer in [lipWeights, expressionWeights] {
                for (target, value) in layer {
                    combined[target] = min(max((combined[target] ?? 0) + value, 0), 1)
                }
            }
            return combined.merging(eyeWeights ?? [:]) { $1 }
        }

        /// Whether the weights changed.
        mutating func setEyes(_ eyes: FaceEyeShapes, known targets: Set<String>) -> Bool {
            let old = eyeWeights
            self.eyes = eyes
            switch eyes {
            case .free: eyeWeights = nil
            case let .driven(weights): eyeWeights = weights.filter { targets.contains($0.key) }
            case .held: releaseHeldEyes()
            }
            return eyeWeights != old
        }

        /// A lip track that moves the eyes takes them from a drift that stands still.
        mutating func releaseHeldEyes() {
            guard eyes == .held, let held = eyeWeights else { return }
            if held.keys.contains(where: { (lipWeights[$0] ?? 0) > 0 }) {
                eyeWeights = nil
            }
        }
    }

    public let actor: FormID
    public let bindings: [ObjectIdentifier: any FaceMorphWeightTarget]
    public let pairedPaths: [String]
    public let misses: [FaceMorphAssociationMiss]
    /// Changed on the main actor after the build queue hands the scene over.
    private let state = Mutex(State())

    public var unknownTargetCount: Int {
        state.withLock { $0.unknownTargetCount }
    }

    var weights: [String: Float] {
        state.withLock { $0.weights }
    }

    /// Built once: the buffers' targets never change.
    public let targetNames: [String]
    private let targetSet: Set<String>

    public init(
        actor: FormID,
        bindings: [ObjectIdentifier: any FaceMorphWeightTarget],
        pairedPaths: [String],
        misses: [FaceMorphAssociationMiss]
    ) {
        self.actor = actor
        self.bindings = bindings
        targetSet = Set(bindings.values.flatMap(\.targetNames))
        targetNames = targetSet.sorted()
        self.pairedPaths = pairedPaths
        self.misses = misses
    }

    @discardableResult
    public func setWeight(_ weight: Float, for target: String) -> Bool {
        guard targetSet.contains(target) else {
            state.withLock { $0.unknownTargetCount += 1 }
            return false
        }
        state.withLock { $0.manualWeights[target] = min(max(weight.isFinite ? weight : 0, 0), 1) }
        applyWeights()
        return true
    }

    @discardableResult
    public func setLipWeights(_ weights: [String: Float]) -> Int {
        state.withLock { [targetSet] in
            $0.lipWeights = weights.filter { targetSet.contains($0.key) }
            $0.releaseHeldEyes()
        }
        return applyWeights()
    }

    public var expressionWeights: [String: Float] {
        state.withLock { $0.expressionWeights }
    }

    /// Uploads only when the weights changed, so a face between blinks costs nothing.
    @discardableResult
    public func setExpressionWeights(
        _ weights: [String: Float], eyes: FaceEyeShapes = .free
    ) -> Bool {
        let known = weights.filter { targetSet.contains($0.key) }
        let changed = state.withLock { [targetSet] state in
            let movedEyes = state.setEyes(eyes, known: targetSet)
            guard state.expressionWeights != known else { return movedEyes }
            state.expressionWeights = known
            return true
        }
        if changed {
            applyWeights()
        }
        return changed
    }

    @discardableResult
    public func clearLipWeights() -> Int {
        let hadWeights = state.withLock { state in
            defer { state.lipWeights.removeAll(keepingCapacity: true) }
            return !state.lipWeights.isEmpty
        }
        return hadWeights ? applyWeights() : 0
    }

    @discardableResult
    public func update(at _: Float) -> Int {
        0
    }

    @discardableResult
    public func resetToBindPose() -> Int {
        state.withLock {
            $0.manualWeights.removeAll(keepingCapacity: true)
            $0.lipWeights.removeAll(keepingCapacity: true)
            $0.expressionWeights.removeAll(keepingCapacity: true)
            $0.eyeWeights = nil
        }
        return applyWeights()
    }

    @discardableResult
    private func applyWeights() -> Int {
        let weights = weights
        for buffer in bindings.values {
            buffer.update(weights: weights)
        }
        return bindings.count
    }
}
