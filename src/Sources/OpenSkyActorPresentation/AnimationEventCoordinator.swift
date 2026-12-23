// Clip annotations that ask the engine, not the graph, to act: sounds, camera shake,
// head tracking, and script events. The player graph, the NPC idles, and the object graphs
// all send their fired names here. See docs/skyrim/animation/animation-events.md.

import Foundation
public import OpenSkyBehavior
public import OpenSkyFormatsESM
import simd

/// What the coordinator needs from the session.
public protocol AnimationEventWorld: AnyObject {
    /// Where `source` stands. Nil when it is not loaded.
    func animationEventPosition(of source: ReferenceKey) -> SIMD3<Float>?
    /// Where the posed bone or node `node` of `source` is now. Nil when it has no such bone.
    func animationEventPosition(of source: ReferenceKey, node: String) -> SIMD3<Float>?
    /// False when no `SNDR` has the editor ID.
    /// Plays a sound that follows `node` of `source`, or its root for a nil node. A nil
    /// `position` plays it with no position.
    func playAnimationSound(
        editorID: String, source: ReferenceKey, node: String?, at position: SIMD3<Float>?
    ) -> Bool
    func stopAnimationSound(editorID: String, source: ReferenceKey)
    /// Lets the loop finish its current pass, then end.
    func releaseAnimationSound(editorID: String, source: ReferenceKey)
    /// A far source shakes the camera less.
    func shakeCamera(from position: SIMD3<Float>, strength: Float)
    func setHeadTracking(_ enabled: Bool, for actor: ReferenceKey)
    /// Sends `name` to the `OnAnimationEvent` of the scripts that registered on `source`.
    func sendScriptAnimationEvent(_ name: String, from source: ReferenceKey)
    /// Sends `name` to the behaviour graphs of the effects on `source`.
    func sendEffectGraphEvent(_ name: String, from source: ReferenceKey)
    /// Sends `name` to the behaviour graph of the furniture `source` sits in, if any.
    func sendFurnitureGraphEvent(_ name: String, from source: ReferenceKey)
    /// The vanilla event `name` stands for in the response files; nil when it asks for
    /// nothing.
    func engineEvent(_ name: String, from source: ReferenceKey) -> String?
    /// Plays one sound of the `CSDT` sound type `type` of the actor `source`. False when
    /// the actor has no sound of that type or no roll passed.
    func playSoundType(_ type: UInt32, source: ReferenceKey, at position: SIMD3<Float>) -> Bool
    /// Ends every loop `source` started through its animation sound events.
    func endAnimationSounds(source: ReferenceKey)
    /// Plays or stops the sound `event` asks of the weapon `source` holds. False when the
    /// weapon has no such sound.
    func playWeaponSound(_ event: WeaponSoundEvent, source: ReferenceKey, at position: SIMD3<Float>)
        -> Bool
}

extension AnimationEventWorld {
    public func animationEventPosition(of _: ReferenceKey, node _: String) -> SIMD3<Float>? {
        nil
    }

    public func releaseAnimationSound(editorID: String, source: ReferenceKey) {
        stopAnimationSound(editorID: editorID, source: source)
    }
}

public final class AnimationEventCoordinator {
    let world: any AnimationEventWorld
    /// Off drops every action, so the graph's own events still run.
    public var isEnabled = true
    /// Actions run, by kind, for the readout.
    public private(set) var counts: [String: Int] = [:]
    /// The last annotation acted on, and its source, for the readout.
    public private(set) var lastEvent: String?
    /// Sound editor IDs a clip named that no `SNDR` has.
    public private(set) var missingSounds: Set<String> = []

    public init(world: any AnimationEventWorld) {
        self.world = world
    }

    /// Runs the annotation's action. Returns it, or nil when `name` is not one. Every
    /// event also reaches the source's effect graphs, unless one of them raised it.
    @discardableResult
    public func handle(
        _ name: String, from source: ReferenceKey, reachesEffectGraphs: Bool = true
    ) -> AnimationEventAction? {
        if reachesEffectGraphs {
            world.sendEffectGraphEvent(name, from: source)
            world.sendFurnitureGraphEvent(name, from: source)
        }
        guard isEnabled, let event = world.engineEvent(name, from: source) else { return nil }
        if
            let event = WeaponSoundEvent(event),
            let position = world.animationEventPosition(of: source),
            world.playWeaponSound(event, source: source, at: position)
        {
            counts["weapon sound", default: 0] += 1
        }
        guard let action = AnimationEventAction.parse(event) else { return nil }
        switch action {
        case .playSound, .stopSound, .releaseSound, .playSoundType, .endSounds:
            guard runSound(action, from: source) else { return nil }
        case let .cameraShake(strength):
            guard let position = world.animationEventPosition(of: source) else { return nil }
            world.shakeCamera(from: position, strength: strength)
        case let .headTracking(enabled):
            world.setHeadTracking(enabled, for: source)
        case let .raiseEvent(event):
            world.sendScriptAnimationEvent(event, from: source)
        }
        counts[Self.kind(action), default: 0] += 1
        lastEvent = "\(name) from \(source)"
        return action
    }

    /// False when the sound has no place to play, so the event is not counted.
    private func runSound(_ action: AnimationEventAction, from source: ReferenceKey) -> Bool {
        switch action {
        case let .playSound(editorID, node):
            // A `SoundPlayAt` node that is missing still plays, with no position.
            let position: SIMD3<Float>?
            if let node {
                position = world.animationEventPosition(of: source, node: node)
            } else {
                guard let root = world.animationEventPosition(of: source) else { return false }
                position = root
            }
            let followed = position == nil ? nil : node
            if
                !world.playAnimationSound(
                    editorID: editorID, source: source, node: followed, at: position
                )
            {
                missingSounds.insert(editorID)
            }
        case let .stopSound(editorID):
            world.stopAnimationSound(editorID: editorID, source: source)
        case let .releaseSound(editorID):
            world.releaseAnimationSound(editorID: editorID, source: source)
        case let .playSoundType(type):
            guard let position = world.animationEventPosition(of: source) else { return false }
            return world.playSoundType(type, source: source, at: position)
        case .endSounds:
            world.endAnimationSounds(source: source)
        default:
            break
        }
        return true
    }

    /// One readout line per action kind, in name order.
    var readout: [String] {
        counts.keys.sorted().map { "\($0): \(counts[$0] ?? 0)" }
    }

    static func kind(_ action: AnimationEventAction) -> String {
        switch action {
        case .playSound: "sound play"
        case .stopSound: "sound stop"
        case .releaseSound: "sound release"
        case .cameraShake: "camera shake"
        case .headTracking: "head tracking"
        case .raiseEvent: "script event"
        case .playSoundType: "sound type"
        case .endSounds: "sound end"
        }
    }
}
