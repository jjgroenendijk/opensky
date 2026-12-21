// What a clip annotation asks the engine to do, beyond the graph itself. The text is
// `<event>` or `<event>.<payload>`, as the census of the install's clips shows.
// See docs/skyrim/animation/animation-events.md.

import Foundation

nonisolated public enum AnimationEventAction: Equatable, Sendable {
    /// Plays the `SNDR` with this editor ID at the source, or at the bone or node that
    /// `SoundPlayAt` names in `node`.
    case playSound(editorID: String, node: String?)
    /// Ends the loop of this `SNDR` that the same source started.
    case stopSound(editorID: String)
    /// Lets that loop finish its current pass, then end.
    case releaseSound(editorID: String)
    /// Shakes the camera from the source, with a strength in 0...1.
    case cameraShake(strength: Float)
    /// Lets the source's head turn toward a target again, or holds it forward.
    case headTracking(enabled: Bool)
    /// Sends the payload of `Func.<name>` as its own event to the source's scripts. The
    /// graphs declare the bare name, and `dragonactorscript` registers for it.
    case raiseEvent(name: String)
    /// Plays one sound of the actor's `CSDT` sound type with this number, 0...7.
    case playSoundType(UInt32)
    /// Ends every loop the source started through these sound events.
    case endSounds

    /// The annotation names this parser reads, with the payload folded to `.*`, the way
    /// `HKXGapCensus` folds them. Compared without case.
    public static let handledEvents = [
        soundPlay + ".*", soundPlayAt + ".*",
        soundStop + ".*", soundRelease + ".*",
        cameraShake + ".*", headTrackingOn, headTrackingOff, function + ".*",
        soundAnimationEnd, soundAnimationEnd + ".*"
    ] + soundTypeEvents

    static let soundPlay = "SoundPlay"
    static let soundPlayAt = "SoundPlayAt"
    static let function = "Func"
    static let soundStop = "SoundStop"
    /// Ends a loop at the end of its current pass.
    static let soundRelease = "SoundRelease"
    static let cameraShake = "CameraShake"
    static let headTrackingOn = "HeadTrackingOn"
    static let headTrackingOff = "HeadTrackingOff"
    /// A NIF sequence text key, such as `Sound: DRSWoodGateHelgenOpen` on a door.
    static let textKeySound = "sound:"
    static let soundAnimationEnd = "SoundAnimationEnd"
    /// The events of the `CSDT` sound types, in type order.
    static let soundTypeEvents = [
        "enum_idle", "enum_aware", "enum_attack", "enum_hit",
        "enum_death", "enum_weapon", "enum_movement", "enum_awake"
    ]

    /// Nil for an annotation the graph or another runtime handles, or an empty payload.
    public static func parse(_ text: String) -> AnimationEventAction? {
        if let action = bare(text) {
            return action
        }
        if text.lowercased().hasPrefix(textKeySound) {
            let editorID = text.dropFirst(textKeySound.count).trimmingCharacters(in: .whitespaces)
            return editorID.isEmpty ? nil : .playSound(editorID: editorID, node: nil)
        }
        guard let dot = text.firstIndex(of: ".") else { return nil }
        let event = text[..<dot].lowercased()
        let parts = text[text.index(after: dot)...]
            .split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, !first.isEmpty else { return nil }
        switch event {
        case soundPlay.lowercased():
            return .playSound(editorID: first, node: nil)
        case function.lowercased():
            return .raiseEvent(name: first)
        case soundPlayAt.lowercased():
            // With no node part the game plays nothing.
            guard parts.count > 1, !parts[1].isEmpty else { return nil }
            return .playSound(editorID: first, node: parts[1])
        case soundStop.lowercased():
            return .stopSound(editorID: first)
        case soundRelease.lowercased():
            return .releaseSound(editorID: first)
        case cameraShake.lowercased():
            return shake(text[text.index(after: dot)...])
        default:
            return nil
        }
    }

    /// The annotations with no payload: head tracking, the sound-type events, and
    /// `SoundAnimationEnd`, which may also carry one.
    private static func bare(_ text: String) -> AnimationEventAction? {
        if text.caseInsensitiveCompare(headTrackingOn) == .orderedSame {
            return .headTracking(enabled: true)
        }
        if text.caseInsensitiveCompare(headTrackingOff) == .orderedSame {
            return .headTracking(enabled: false)
        }
        if
            text.caseInsensitiveCompare(soundAnimationEnd) == .orderedSame
            || text.lowercased().hasPrefix(soundAnimationEnd.lowercased() + ".")
        {
            return .endSounds
        }
        return soundTypeEvents.firstIndex {
            $0.caseInsensitiveCompare(text) == .orderedSame
        }.map { .playSoundType(UInt32($0)) }
    }

    private static func shake(_ payload: Substring) -> AnimationEventAction? {
        guard let strength = Float(payload), strength.isFinite, strength > 0 else { return nil }
        return .cameraShake(strength: min(strength, 1))
    }
}
