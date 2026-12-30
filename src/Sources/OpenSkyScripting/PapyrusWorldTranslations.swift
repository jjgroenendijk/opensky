// Scripted moves over time, for `TranslateTo` and the spline moves, with their three events
// (docs/skyrim/scripting/papyrus-translation.md). The renderer draws a move from the published
// poses. The store is written once, when it ends, because a transform write rebuilds the cell.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What a script asks of a move.
nonisolated public struct ScriptedMoveRequest: Sendable {
    public let position: SIMD3<Float>
    /// Radians.
    public let rotation: SIMD3<Float>
    /// The strength of the curve of a spline move; nil for a straight one.
    public var tangent: Float?
    /// Units per second.
    public let speed: Float
    /// Radians per second; zero means no cap.
    public var maxRotationSpeed: Float = 0

    public init(position: SIMD3<Float>, rotation: SIMD3<Float>, speed: Float) {
        self.position = position
        self.rotation = rotation
        self.speed = speed
    }

    func move(from start: ReferenceTransformOverride) -> PapyrusTranslation? {
        let short = PapyrusTranslation.shortTurn(from: start.rotation, to: rotation)
        let strength = tangent ?? 0
        return PapyrusTranslation(SavedTranslation(
            from: SavedTranslation.End(
                position: start.position,
                tangent: PapyrusTranslation.forward(of: start.rotation) * strength,
                rotation: start.rotation
            ),
            to: SavedTranslation.End(
                position: position,
                tangent: PapyrusTranslation.forward(of: rotation) * strength,
                rotation: tangent == nil ? start.rotation + short : rotation
            ),
            turning: tangent == nil ? .alongMove : .facesPath,
            speed: speed, maxRotationSpeed: maxRotationSpeed
        ))
    }
}

/// Why a move did not start. The raw value is the line in the script log.
nonisolated public enum ScriptedMoveRefusal: String, Error {
    case noPlace = "Failed to setup moving reference because it has no parent cell or no 3D"
    case failed = "Failed to setup moving reference"
}

extension PapyrusWorldStateBridge.ScriptedMoves {
    /// Starts a move from where `key` is now, in place of the one that runs. A nil `request`
    /// is one the script gave no usable numbers. A refusal sends `OnTranslationFailed`.
    public func startTranslation(
        of key: ReferenceKey, _ request: ScriptedMoveRequest?
    ) throws(ScriptedMoveRefusal) {
        guard let state = bridge.referenceState(for: key), state.isVisible else {
            queueTranslationEvent(PapyrusEngineEvents.onTranslationFailed, on: key)
            throw .noPlace
        }
        guard let move = request?.move(from: state.transform) else {
            if let old = bridge.runState.translations[key] {
                settle(key, at: old)
            }
            queueTranslationEvent(PapyrusEngineEvents.onTranslationFailed, on: key)
            publish()
            throw .failed
        }
        bridge.runState.settledTranslations[key] = nil
        bridge.runState.translations[key] = move
        publish()
    }

    /// Leaves the reference where it is now. False when no cell holds it.
    public func stopTranslation(of key: ReferenceKey) -> Bool {
        bridge.runState.pendingTranslations[key] = nil
        guard bridge.referenceState(for: key) != nil else { return false }
        if let move = bridge.runState.translations[key] {
            settle(key, at: move)
            queueTranslationEvent(PapyrusEngineEvents.onTranslationFailed, on: key)
            publish()
        }
        return true
    }

    /// Moves every running translation one frame on, in key order. A move whose
    /// reference left the resident cells ends without an event.
    public func advanceTranslations(by seconds: Float) {
        resumePendingTranslations()
        let hadSettled = dropDrawnSettled()
        guard hadSettled || !bridge.runState.translations.isEmpty else { return }
        for key in bridge.runState.translations.keys.sorted() {
            guard var move = bridge.runState.translations[key] else { continue }
            guard bridge.ports.references?.referenceEntry(key: key) != nil else {
                bridge.runState.translations[key] = nil
                continue
            }
            let events = move.advance(by: seconds)
            bridge.runState.translations[key] = move
            if events.contains(.almostComplete) {
                queueTranslationEvent(PapyrusEngineEvents.onTranslationAlmostComplete, on: key)
            }
            if events.contains(.complete) {
                settle(key, at: move)
                queueTranslationEvent(PapyrusEngineEvents.onTranslationComplete, on: key)
            }
        }
        publish()
    }

    /// A loaded game first drops the moves of the session it replaces.
    public func clearTranslations() {
        bridge.runState.pendingTranslations = [:]
        guard !translationPoses.isEmpty else { return }
        bridge.runState.translations = [:]
        bridge.runState.settledTranslations = [:]
        publish()
    }

    /// Every move a save keeps, running or still waiting for its cell.
    public func savedTranslations() -> [ReferenceKey: SavedTranslation] {
        bridge.runState.pendingTranslations.merging(bridge.runState.translations) { _, running in
            running
        }.mapValues(\.saved)
    }

    /// The moves a save kept. Each goes on once a resident cell holds its reference.
    public func restoreTranslations(_ saved: [ReferenceKey: SavedTranslation]) {
        clearTranslations()
        bridge.runState.pendingTranslations = saved.compactMapValues { PapyrusTranslation($0) }
        resumePendingTranslations()
    }

    private func resumePendingTranslations() {
        guard !bridge.runState.pendingTranslations.isEmpty else { return }
        var resumed = false
        for key in bridge.runState.pendingTranslations.keys.sorted()
            where bridge.ports.references?.referenceEntry(key: key) != nil
        {
            bridge.runState.translations[key] = bridge.runState.pendingTranslations
                .removeValue(forKey: key)
            resumed = true
        }
        if resumed {
            publish()
        }
    }

    /// Where each moving reference is drawn this frame, without scale.
    public var translationPoses: [ReferenceKey: ReferenceTransformOverride] {
        bridge.runState.settledTranslations.merging(
            bridge.runState.translations.mapValues { $0.pose(scale: 1) }
        ) { _, running in running }
    }

    /// Another call wrote the transform. A running move goes on, and only turns back from the
    /// new rotation.
    func noteWrite(of transform: ReferenceTransformOverride, for key: ReferenceKey) {
        bridge.runState.settledTranslations[key] = nil
        bridge.runState.translations[key]?.turn(to: transform.rotation)
    }

    /// Ends the move and writes its place. The pose stays published until the cell is built
    /// with it, or the object would be drawn at its old place until then.
    private func settle(_ key: ReferenceKey, at move: PapyrusTranslation) {
        bridge.runState.translations[key] = nil
        guard let previous = bridge.referenceState(for: key)?.transform else { return }
        var place = move.pose(scale: previous.scale)
        if bridge.isNonPlayerActor(key) {
            place = bridge.scriptMovedTransform(key, to: place.placement, previous: previous)
        }
        bridge.write(place.erased, for: key)
        bridge.runState.settledTranslations[key] = move.pose(scale: 1)
    }

    /// True when a pose left the list.
    private func dropDrawnSettled() -> Bool {
        let settled = bridge.runState.settledTranslations
        let waiting = settled.filter { entry in
            bridge.cellLocation(of: entry.key)
                .map { bridge.natives.session.awaitsRebuild?($0) == true } == true
        }
        bridge.runState.settledTranslations = waiting
        return waiting.count != settled.count
    }

    private func publish() {
        bridge.natives.session.publishTranslationPoses?(translationPoses)
    }

    private func queueTranslationEvent(_ name: String, on key: ReferenceKey) {
        guard let world = bridge.world else { return }
        for instance in world.instanceKeys(on: key) where world.scriptEvents.handlesEvent(
            name,
            key: instance
        ) {
            world.enqueue(PapyrusScriptEvent(target: instance, functionName: name, arguments: []))
        }
    }
}

extension PapyrusWorldStateBridge {
    /// Every scripted move a save keeps.
    public func savedTranslations() -> [ReferenceKey: SavedTranslation] {
        scriptedMoves.savedTranslations()
    }

    /// Starts a move to `position` that keeps the reference's rotation. False for a
    /// reference without 3D or a resident cell.
    public func translate(_ key: ReferenceKey, to position: SIMD3<Float>, speed: Float) -> Bool {
        TranslationStarts(host: self).translate(key, to: position, speed: speed)
    }

    /// The scripted moves a save kept, after the scripts are restored.
    public func restoreTranslations(_ saved: [ReferenceKey: SavedTranslation]) {
        scriptedMoves.restoreTranslations(saved)
    }
}

extension PapyrusWorldStateBridge {
    /// Starts a translation.
    struct TranslationStarts {
        let host: PapyrusWorldStateBridge

        func translate(_ key: ReferenceKey, to position: SIMD3<Float>, speed: Float) -> Bool {
            guard let rotation = host.referenceState(for: key)?.transform.rotation
            else { return false }
            do throws(ScriptedMoveRefusal) {
                try host.scriptedMoves.startTranslation(
                    of: key,
                    ScriptedMoveRequest(position: position, rotation: rotation, speed: speed)
                )
                return true
            } catch {
                return false
            }
        }
    }
}
