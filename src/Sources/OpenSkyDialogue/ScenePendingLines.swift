// What scene playback remembers between frames and a save does not keep.

import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyWorldState

/// A fragment a scene waits for.
struct SceneSentFragment {
    let scriptName: String
    let functionName: String
}

/// Lines whose voice file still loads, and the marks of each playing scene. Kept outside
/// the saved scene state: a save loaded during the wait ends the line at once.
@MainActor
final class ScenePendingLines {
    /// The game's longest frame, for a scene clock that jumped.
    static let longestFrame = 1.0 / 6

    var lines: [ScenePackageOwner: SceneLine] = [:]
    /// The part of each looping line's length that is the pause after it.
    var loopPauses: [ScenePackageOwner: Float] = [:]
    /// Seconds left before a waiting conversation scene may begin. Not saved.
    var conversationGap: Double = 0
    /// The package each partner ran when its conversation scene began to wait for the walk.
    var partnerPackages: [FormID: [FormID?]] = [:]
    /// The pair each conversation scene took, which its end frees even when the quest has
    /// already emptied its aliases.
    var pairs: [FormID: [ReferenceKey]] = [:]
    /// The lines whose speaker turns to the player, noted once in the trace.
    var turningLines: Set<ScenePackageOwner> = []
    /// The fragments each scene sent and still waits for.
    var sentFragments: [FormID: [SceneSentFragment]] = [:]
    /// Why each ending scene ends.
    var endReasons: [FormID: SceneEndReason] = [:]
    /// What each held actor did in the last frame. Absent after a load.
    var statuses: [FormID: [ReferenceKey: SceneActorStatus]] = [:]
    /// Waiting scenes whose wait is in the trace.
    var notedWaits: Set<FormID> = []
    /// Scene seconds since the last tick.
    private(set) var frameSeconds: Double = 0
    private var lastTick: Double?
    private var gapIsCounted = false

    init() {}

    var isEmpty: Bool {
        lines.isEmpty
    }

    func beginFrame(now: Double) {
        frameSeconds = lastTick.map { min(max(now - $0, 0), Self.longestFrame) } ?? 0
        lastTick = now
        gapIsCounted = false
    }

    /// Takes this frame off the gap, once a frame, as only a waiting conversation does.
    /// - Returns: true once the gap is over.
    func countConversationGap() -> Bool {
        if !gapIsCounted {
            gapIsCounted = true
            conversationGap = max(0, conversationGap - frameSeconds)
        }
        return conversationGap <= 0
    }

    /// Drops what belongs to a scene that ended.
    func forget(_ scene: FormID) {
        lines = lines.filter { $0.key.scene != scene }
        loopPauses = loopPauses.filter { $0.key.scene != scene }
        turningLines = turningLines.filter { $0.scene != scene }
        partnerPackages[scene] = nil
        pairs[scene] = nil
        sentFragments[scene] = nil
        endReasons[scene] = nil
        statuses[scene] = nil
        notedWaits.remove(scene)
    }
}
