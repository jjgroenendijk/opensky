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
    /// Scene seconds from which the next conversation scene may begin. Not saved.
    var conversationFreeAt: Double = 0
    /// The conversation scene whose partners walk together now, and since when.
    var meeting: (scene: FormID, since: Double)?
    /// Scenes whose partners did not meet in time, and when each may try again.
    var meetingRetryAt: [FormID: Double] = [:]
    /// When each waiting line began to turn its speaker to the listener.
    var facingSince: [ScenePackageOwner: Double] = [:]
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

    init() {}

    var isEmpty: Bool {
        lines.isEmpty
    }

    func beginFrame(now: Double) {
        frameSeconds = lastTick.map { min(max(now - $0, 0), Self.longestFrame) } ?? 0
        lastTick = now
    }

    /// Drops what belongs to a scene that ended.
    func forget(_ scene: FormID) {
        lines = lines.filter { $0.key.scene != scene }
        loopPauses = loopPauses.filter { $0.key.scene != scene }
        facingSince = facingSince.filter { $0.key.scene != scene }
        sentFragments[scene] = nil
        endReasons[scene] = nil
        statuses[scene] = nil
        notedWaits.remove(scene)
    }
}
