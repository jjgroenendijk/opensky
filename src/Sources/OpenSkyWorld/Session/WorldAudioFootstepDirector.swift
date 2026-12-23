// Routes the bridge's graph events to footstep audio. No step timer: vanilla clips carry
// `FootLeft` and `FootRight` events at the frame a foot lands, and a speed cadence would
// drift from the animation. Driven by the per-frame audio tick, skipped while paused.

import Foundation
import OpenSkyAudio
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import simd

@MainActor
public final class WorldAudioFootstepDirector {
    static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "WorldAudioFootstep"
    )

    private let engine: WorldAudioEngine
    private let footstepStore: FootstepStore?
    private let soundStore: SoundRecordStore?
    private let assets: AudioAssetLoader
    /// MATT index, for naming the ground material in the readout. Empty in a
    /// synthetic session, and then a material is reported by FormID.
    var materialTypes = MaterialTypeIndex.empty

    /// Footstep playback. On by default, like the SFX and ambience beds; the
    /// audio controls write back here.
    /// Each routed step's impact, for its dust model; set by the session.
    public var onImpact: ((Impact, SIMD3<Float>) -> Void)?
    var footstepsEnabled = true
    /// The SOPM output models, so another actor's step past its sound's range is skipped.
    var outputModels: ((FormID) -> OutputModelProfile?)?

    /// The MATT under the player's feet in the last routed frame. Nil while airborne.
    private(set) var groundMaterial: FormID?

    /// A material the readout pins in place of the ground contact's, for
    /// verifying that a chosen surface really does select a different sound.
    /// Nil — the default — follows the ground.
    var forcedMaterial: FormID?

    /// The distinct sets of the pieces the player wears, or the store's default set. A step
    /// plays one sound per set.
    public private(set) var footstepSets: [FootstepSet]

    private(set) var lastFootstepError: String?
    /// Events routed and events played since construction. The two differ by
    /// the tags the current set has no footstep for, which is normal vanilla
    /// data rather than a fault, so both are reported.
    private(set) var routedEventCount = 0
    private(set) var playedFootstepCount = 0

    init(
        engine: WorldAudioEngine,
        footstepStore: FootstepStore?,
        soundStore: SoundRecordStore?,
        assets: AudioAssetLoader
    ) {
        self.engine = engine
        self.footstepStore = footstepStore
        self.soundStore = soundStore
        self.assets = assets
        footstepSets = footstepStore?.sets(forArmatures: []) ?? []
    }

    /// Test seam: same shape, with the file loader injected directly.
    init(
        engine: WorldAudioEngine,
        footstepStore: FootstepStore?,
        soundStore: SoundRecordStore?,
        fileLoader: @escaping (String) throws -> Data
    ) {
        self.engine = engine
        self.footstepStore = footstepStore
        self.soundStore = soundStore
        assets = AudioAssetLoader(immediate: fileLoader)
        footstepSets = footstepStore?.sets(forArmatures: []) ?? []
    }

    /// Picks the footstep sets of the armatures the player wears. Called when the player body
    /// is assembled or re-equipped; an empty list restores the default.
    public func updateFootstepSets(armatures: [FormID]) {
        footstepSets = footstepStore?.sets(forArmatures: armatures) ?? []
    }

    /// Routes one frame's graph events. Events with no tag in the gait's footstep lists are
    /// dropped. Steps play at the player's feet with the ground contact's MATT, so snow and
    /// wood sound different.
    func handleGraphEvents(
        _ names: [String],
        gait: LocomotionGait,
        position: SIMD3<Float>,
        material: FormID? = nil
    ) {
        groundMaterial = material
        let walker = Walker(sets: footstepSets, material: activeMaterial, isPlayer: true)
        route(names, gait: gait, position: position, walker: walker)
    }

    /// Routes one NPC's or creature's graph events and leaves the player's readout alone.
    /// Each distinct set of `armatures` plays, else the default set.
    /// A horse's skin names the set that answers `FootFront`.
    public func handleActorGraphEvents(
        _ names: [String],
        gait: LocomotionGait,
        position: SIMD3<Float>,
        armatures: [FormID] = [],
        material: FormID? = nil
    ) {
        let sets = footstepStore?.sets(forArmatures: armatures) ?? []
        let walker = Walker(sets: sets, material: material, isPlayer: false)
        route(names, gait: gait, position: position, walker: walker)
    }

    /// Whose steps a route plays: their sets, the ground under them, and whether a
    /// step out of the listener's range may be skipped.
    private struct Walker {
        let sets: [FootstepSet]
        let material: FormID?
        let isPlayer: Bool
    }

    private func route(
        _ names: [String],
        gait: LocomotionGait,
        position: SIMD3<Float>,
        walker: Walker
    ) {
        guard footstepsEnabled, engine.isRunning, !names.isEmpty, let footstepStore else {
            return
        }
        let steps = names.flatMap { name in
            walker.sets.map { (name: name, set: $0) }
        }
        for (name, set) in steps {
            guard
                let resolved = footstepStore.resolve(
                    tag: name,
                    gait: Self.footstepGait(for: gait),
                    in: set,
                    material: walker.material,
                    isPlayer: walker.isPlayer
                )
            else { continue }
            routedEventCount += 1
            onImpact?(resolved.impact, position)
            play(resolved, tag: name, at: position, culls: !walker.isPlayer)
        }
    }

    /// Which of the FSTS lists a locomotion gait reads. One-to-one: the five
    /// gaits the bridge resolves are the five lists a footstep set carries.
    nonisolated static func footstepGait(for gait: LocomotionGait) -> FootstepGait {
        switch gait {
        case .walk: .walking
        case .run: .running
        case .sprint: .sprinting
        case .sneak: .sneaking
        case .swim: .swimming
        }
    }

    /// The tags the current sets answer to for one gait, each once, for the readout.
    func tags(for gait: LocomotionGait) -> [String] {
        guard let footstepStore else { return [] }
        return footstepSets.reduce(into: []) { tags, set in
            tags += footstepStore.tags(for: Self.footstepGait(for: gait), in: set)
                .filter { !tags.contains($0) }
        }
    }

    /// Plays one footstep for `tag` without waiting for the graph to fire it.
    /// The verification control; nil when the step played.
    func forcePlayFootstep(
        tag: String,
        gait: LocomotionGait,
        position: SIMD3<Float>
    ) -> AudioTriggerRefusal? {
        guard engine.isRunning else { return .engineNotRunning }
        guard let footstepStore, !footstepSets.isEmpty else { return .noFootstepRecords }
        let resolved = footstepSets.compactMap { set in
            footstepStore.resolve(
                tag: tag,
                gait: Self.footstepGait(for: gait),
                in: set,
                material: activeMaterial,
                isPlayer: true
            )
        }
        guard !resolved.isEmpty else {
            return .tagUnresolved(tag: tag, footstepSet: footstepSetDescription)
        }
        let refusals = resolved.map { step in
            routedEventCount += 1
            onImpact?(step.impact, position)
            return play(step, tag: tag, at: position)
        }
        return refusals.contains(nil) ? nil : refusals[0]
    }

    /// The material every resolution is made against: the readout's pinned one
    /// when it has pinned one, else the ground contact's.
    var activeMaterial: FormID? {
        forcedMaterial ?? groundMaterial
    }

    /// How the readout names the current sets.
    var footstepSetDescription: String {
        footstepSets.isEmpty ? "none" : footstepSets
            .map { $0.editorID ?? $0.formID.description }
            .joined(separator: ", ")
    }

    /// How the readout names the surface footsteps currently resolve against.
    var materialDescription: String {
        guard let material = activeMaterial else { return "none" }
        let name = materialTypes.describe(material)
        return forcedMaterial == nil ? name : "\(name) (forced)"
    }

    /// Nil when the step played or waits for its file; else the reason it did not.
    @discardableResult
    private func play(
        _ resolved: ResolvedFootstep,
        tag: String,
        at position: SIMD3<Float>,
        culls: Bool = false
    ) -> AudioTriggerRefusal? {
        guard let soundStore else { return refuse(.noSoundRecords) }
        guard
            let sound = attempt({ try soundStore.resolveAny(resolved.sound) }),
            let play = engine.nextPlay(of: sound)
        else { return refuse(.soundUnresolved(tag: tag, sound: resolved.sound)) }
        if culls, isOutOfRange(sound, at: position) {
            return nil
        }
        // The SNCT chain places vanilla footstep descriptors under
        // `AudioCategoryFST`; the fallback is for a chain that reaches no menu category.
        var request = AudioPlayRequest(
            name: play.path, category: sound.audioCategory ?? .footsteps, worldPosition: position,
            soundCategory: sound.descriptor.category
        )
        request.apply(play)
        var reason: AudioTriggerRefusal?
        assets.request(play.path, rank: play.loadRank) { [weak self, request] result in
            reason = self?.start(result, request: request)
        }
        return reason
    }

    /// Past its output model's maximum distance the game plays the sound silent, so
    /// a voice for it is wasted. Vanilla NPC steps use `SOMMono01800`: 1,800 units.
    private func isOutOfRange(_ sound: ResolvedSound, at position: SIMD3<Float>) -> Bool {
        guard
            let model = sound.descriptor.outputModel,
            let range = outputModels?(model)?.attenuation?.maximumDistance
        else { return false }
        return simd_distance(position, engine.listenerWorldPosition) > range
    }

    private func start(
        _ result: Result<AudioFileAsset, AssetLoadFailure>,
        request: AudioPlayRequest
    ) -> AudioTriggerRefusal? {
        do {
            try engine.playPositional(asset: result.get(), request: request)
            playedFootstepCount += 1
            lastFootstepError = nil
            return nil
        } catch {
            let reason = String(describing: error)
            lastFootstepError = reason
            Self.logger.warning(
                "[WARNING] footstep play failed: \(reason, privacy: .public)"
            )
            return .playFailed(reason: reason)
        }
    }

    private func refuse(_ refusal: AudioTriggerRefusal) -> AudioTriggerRefusal {
        lastFootstepError = refusal.text
        return refusal
    }
}
