public import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyLoading
import OpenSkyMenusInterface
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `AudioWorldAdapter`.
extension AudioWorldAdapter {
    public var audioListenerPose: (position: SIMD3<Float>, yaw: Float) {
        listener.audioListenerPose
    }

    public var playerFootstepArmatures: [FormID]? {
        listener.playerFootstepArmatures
    }

    public var playerGait: LocomotionGait? {
        listener.playerGait
    }

    public var playerFeetPosition: SIMD3<Float>? {
        listener.playerFeetPosition
    }

    public var audioAnimationTime: Float {
        listener.audioAnimationTime
    }

    public func lipSyncTarget() -> LipSyncPlayback? {
        listener.lipSyncTarget()
    }

    public func lipSyncTarget(for speaker: ReferenceKey) -> LipSyncPlayback? {
        listener.lipSyncTarget(for: speaker)
    }

    public func lipVariableNames(of speaker: ReferenceKey) -> [String] {
        listener.lipVariableNames(of: speaker)
    }

    public func setLipVariables(_ values: [String: Float], of speaker: ReferenceKey) {
        listener.setLipVariables(values, of: speaker)
    }

    public func speakerHeadPosition(of speaker: ReferenceKey) -> SIMD3<Float>? {
        listener.speakerHeadPosition(of: speaker)
    }

    public func speakerFeetPosition(of speaker: ReferenceKey) -> SIMD3<Float>? {
        listener.speakerFeetPosition(of: speaker)
    }

    public func isActorSpeaker(_ speaker: ReferenceKey) -> Bool {
        listener.isActorSpeaker(speaker)
    }

    public func isConversationSpeaker(_ speaker: ReferenceKey) -> Bool {
        mix.isConversationSpeaker(speaker)
    }

    public func playerConditionsPass(_ conditions: [Condition]) -> Bool {
        mix.playerConditionsPass(conditions)
    }
}
