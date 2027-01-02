// View-ray target state and use-key action dispatch. Split from
// CellStreamer so streaming scheduling remains below strict type/file limits.

import OpenSkyActorPresentation
public import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// The Filter Activation answers of one pick, each asked once.
private struct ActivationFilter {
    let isFiltered: ((FormID) -> Bool)?
    private var answers: [FormID: Bool] = [:]

    init(isFiltered: ((FormID) -> Bool)?) {
        self.isFiltered = isFiltered
    }

    mutating func refuses(_ reference: FormID) -> Bool {
        guard let isFiltered else { return false }
        if let known = answers[reference] {
            return known
        }
        let answer = isFiltered(reference)
        answers[reference] = answer
        return answer
    }
}

extension CellStreamer.ResidentSteps {
    public func updateInteractionTarget(ray: InteractionRay?) {
        var filter = ActivationFilter(isFiltered: streamer.activationGate.isFiltered)
        let hit = ray.flatMap { ray in
            streamer.collision.nearestCollisionHit(ray: ray) { filter.refuses($0) }
        }
        streamer.interactionRayHit = hit
        // With no pick the To line of an automatic door still shows (#2920 tracks its own line).
        var pick = ray.map { pickInteraction(ray: $0, filter: &filter) }
            ?? (target: streamer.transitions.shownAutomaticDoor(), speaker: nil)
        pick.target = pick.target.map(keepingFight)
        streamer.talk.speaker = pick.speaker
        guard pick.target != streamer.interactionTarget else { return }
        streamer.interactionTarget = pick.target
        streamer.events.onInteractionTargetChanged?(pick.target)
    }

    /// The end of a fight brings no prompt back until the player looks away
    /// (docs/skyrim/ui/activate-prompt.md#when-the-text-changes).
    private func keepingFight(_ target: InteractionTarget) -> InteractionTarget {
        guard
            let shown = streamer.interactionTarget?.interaction, shown.fightsPlayer,
            shown.reference == target.interaction.reference, target.interaction.action == .talk
        else { return target }
        var interaction = target.interaction
        interaction.fightsPlayer = true
        return InteractionTarget(
            interaction: interaction, hitPosition: target.hitPosition, distance: target.distance
        )
    }

    /// The nearest object that the thin ray meets: some by their collision, the others and
    /// every actor by their drawn model. An object the ray misses blocks nothing.
    private func exactHit(
        ray: InteractionRay, near: [StaticCollisionShape], actors: [TalkCandidate],
        filter: inout ActivationFilter
    ) -> InteractionRayHit? {
        // A `CollisionMarker`, or a reference no cell built, has no model: its collision counts.
        let byCollision = near.filter {
            $0.isPickedByCollision || streamer.collision.drawnModels(of: $0.reference) == nil
        }
        let byDrawing = near.filter {
            !$0.isPickedByCollision && streamer.collision.drawnModels(of: $0.reference) != nil
        }
        let touches = ActivationPick.touches(
            along: ray, shapes: byDrawing + actors.flatMap(\.touchShapes)
        )
        let drawn = ActivationPick.firstMet(touches) { filter.refuses($0) }
            .compactMap { reference in
                actors.first { $0.reference == reference }.map { $0.exactHit(along: ray) }
                    ?? InteractionRaycaster.nearestHit(
                        ray: ray,
                        drawn: streamer.collision.drawnShapes(of: reference, along: ray) ?? [],
                        of: reference
                    )
            }
        let collision = ActivationPick.collisionHit(along: ray, shapes: byCollision) {
            filter.refuses($0)
        }
        return (drawn + [collision].compactMap(\.self)).min { $0.distance < $1.distance }
    }

    /// What one view ray points at. The thin ray and the moving sphere each give one hit,
    /// `ActivationPick` chooses between the usable ones, and the reach is checked last, so a
    /// winner that is too far leaves no target.
    private func pickInteraction(
        ray: InteractionRay, filter: inout ActivationFilter
    ) -> (target: InteractionTarget?, speaker: ReferenceKey?) {
        let actors = (streamer.talk.candidateSource?(ray) ?? [])
            .filter { !filter.refuses($0.reference) }
        let bodies = actors.flatMap(\.exactShapes).filter { !$0.holds(ray.origin) }
        // The land hides what is behind it. A land hit names no reference.
        let landHit = { (ray: InteractionRay) -> InteractionRayHit? in
            InteractionRaycaster.nearestHit(
                ray: ray,
                shapes: streamer.collision.terrainCollisionCandidates(overlapping: ray.bounds)
            )
        }
        let nearest = { (hits: [InteractionRayHit?]) -> InteractionRayHit? in
            hits.compactMap(\.self).min { $0.distance < $1.distance }
        }
        let near = ActivationPick.near(
            ray,
            shapes: streamer.collision
                .pickCandidates(overlapping: ActivationPick.bounds(of: ray))
        )
        let touches = ActivationPick.touches(
            along: ray,
            shapes: near.filter { !$0.isFixedScenery } + actors.flatMap(\.touchShapes)
        ).filter { !filter.refuses($0.reference) }
        let fuzzy = ActivationPick.fuzzyWinner(of: touches, along: ray) { sight in
            nearest([
                streamer.collision.pickSightHit(ray: sight), landHit(sight),
                InteractionRaycaster.nearestHit(ray: sight, shapes: bodies)
            ])
        }
        let exact = exactHit(ray: ray, near: near, actors: actors, filter: &filter)
        let winner = ActivationPick.winner(
            exact: nearest([exact, landHit(ray)]).flatMap { target(at: $0, actors: actors) },
            fuzzy: fuzzy.flatMap { target(at: $0, actors: actors) }
        )
        let actor = actors.first { $0.reference == winner?.interaction.reference }
        let limit = actor?.isExtraLarge == true
            ? max(ray.limit, InteractionReach.extraLargeLimit) : ray.limit
        guard let winner, winner.distance <= limit, !winner.interaction.isInaccessibleDoor else {
            return (streamer.transitions.shownAutomaticDoor(), nil)
        }
        return (winner, actor?.key)
    }

    /// The usable object behind a hit. An automatic door has no prompt of its own here.
    private func target(
        at hit: InteractionRayHit, actors: [TalkCandidate]
    ) -> InteractionTarget? {
        if let actor = actors.first(where: { $0.reference == hit.reference }) {
            return actor.isRefused ? nil : InteractionTarget(
                actor: actor, hitPosition: hit.position, distance: hit.distance
            )
        }
        guard
            var interaction = activeInteraction(reference: hit.reference),
            !interaction.isAutomaticDoor, !interaction.isUnnamed
        else { return nil }
        if interaction.isLoadDoor, streamer.doorState.riderFeet != nil {
            interaction.hidesPrompt = true
        }
        return InteractionTarget(
            interaction: interaction, hitPosition: hit.position, distance: hit.distance
        )
    }

    /// FULL name of a resident reference, or nil when nothing loaded names it.
    ///
    /// The journal's alias substitution reads this: a `<Alias=...>`
    /// tag stands for the display name of whatever fills the alias, and an
    /// interaction is the only place a placed reference's resolved name is
    /// already sitting.
    public func interactionName(reference: FormID) -> String? {
        activeInteraction(reference: reference)?.name
    }

    public func interactionVoiceType(reference: FormID) -> FormID? {
        activeInteraction(reference: reference)?.voiceType
    }

    /// Every activatable reference in the loaded cells. An interior replaces the exterior.
    public var residentInteractions: [PlacedInteraction] {
        if let interiorScene = streamer.interiorScene {
            return Array(interiorScene.interactions.values)
        }
        return streamer.composition.cells.values.flatMap(\.interactions.values)
    }

    /// Every runtime reference in the loaded cells, in no fixed order.
    public var residentReferences: [RuntimeReferenceEntry] {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.references.sortedEntries()
        }
        return streamer.composition.cells.values.flatMap { $0.references.sortedEntries() }
    }

    /// Built once per change of the resident references, so an activation does not walk
    /// every loaded reference.
    public func activateChildren(of key: ReferenceKey) -> [ActivateChild] {
        guard let parent = referenceEntry(key: key) else { return [] }
        let revision = SIMD2(streamer.composition.residentRevision, streamer.interiorRevision)
        if let index = streamer.activateChildIndex, index.revision == revision {
            return index.children[parent.formID] ?? []
        }
        let children = ActivateChild.index(residentReferences)
        streamer.activateChildIndex = (revision, children)
        return children[parent.formID] ?? []
    }

    public func residentInteraction(reference: FormID) -> PlacedInteraction? {
        activeInteraction(reference: reference)
    }

    private func activeInteraction(reference: FormID) -> PlacedInteraction? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.interactions[reference].map { namedByLoadedPlace($0) }
        }
        return streamer.composition.interaction(reference: reference)
            .map { namedByLoadedPlace($0) }
    }

    /// A load door into a cell that is loaded shows that cell's place name
    /// (docs/skyrim/formats/weather.md#regn).
    func namedByLoadedPlace(_ interaction: PlacedInteraction) -> PlacedInteraction {
        guard
            let arrival = interaction.arrival,
            let scene = streamer.composition.cells[arrival.cell],
            scene.worldspace == arrival.worldspace
        else { return interaction }
        var named = interaction
        named.name = RegionPlaceName.name(
            of: .loadedCell(regions: [], name: scene.placeName), worldName: arrival.worldName
        )
        return named
    }

    /// Full decoded record behind a reference the player is looking at or
    /// otherwise addressing. An interior scene replaces the
    /// exterior composition entirely, so it answers alone when present.
    public func referenceEntry(formID: FormID) -> RuntimeReferenceEntry? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.references.entry(for: formID)
        }
        return streamer.composition.referenceEntry(formID: formID)
    }

    public func referenceEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.references[key]
        }
        return streamer.composition.referenceEntry(key: key)
    }

    public func enableParent(formID: FormID) -> RuntimeReferenceEntry? {
        referenceEntry(formID: formID)
            ?? streamer.placedRecords?.referenceKey(of: formID)
            .flatMap { pluginPlacement(of: $0)?.entry }
    }

    public func residentEntries() -> [RuntimeReferenceEntry] {
        streamer.interiorScene?.references.sortedEntries() ?? streamer.composition
            .referenceEntries()
    }

    public func pluginPlacement(of key: ReferenceKey) -> PluginPlacement? {
        if let known = streamer.pluginPlacements[key] {
            return known
        }
        let placement = readPluginPlacement(of: key)
        streamer.pluginPlacements[key] = .some(placement)
        return placement
    }

    private func readPluginPlacement(of key: ReferenceKey) -> PluginPlacement? {
        guard
            let placedRecords = streamer.placedRecords, let entry = placedRecords.entry(for: key),
            let home = placedRecords.home(of: entry)
        else { return nil }
        guard case .exterior = home else { return PluginPlacement(entry: entry, home: home) }
        return PluginPlacement(
            entry: entry, home: home,
            worldspace: placedRecords.worldspaceEditorID(holding: entry.formID)
        )
    }

    /// One resident ACHR in constant time. An interior scene replaces the
    /// exterior composition.
    public func residentActorPlacement(key: ReferenceKey) -> ResidentActorPlacement? {
        if let interiorActorPlacements = streamer.interiorActorPlacements.byKey {
            return interiorActorPlacements[key]
        }
        return streamer.composition.actorPlacements[key]
    }

    /// One entry of `residentActorEntries()` in constant time.
    public func residentActorEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        if let interiorScene = streamer.interiorScene {
            return streamer.interiorActorPlacements.byKey?[key] == nil ? nil : interiorScene
                .references[key]
        }
        return streamer.composition.actorEntry(key: key)
    }

    /// The resident ACHR closest to `position`, or nil when none is loaded. The
    /// equipment readout uses it. Linear over resident actors, with deterministic
    /// ties through `actorEntries()`.
    public func nearestActorEntry(to position: SIMD3<Float>) -> RuntimeReferenceEntry? {
        residentActorEntries().min { lhs, rhs in
            distanceSquared(lhs, position) < distanceSquared(rhs, position)
        }
    }

    /// Every resident ACHR, deterministically ordered: the set actor-value
    /// regeneration advances. An interior scene replaces the exterior composition.
    public func residentActorEntries() -> [RuntimeReferenceEntry] {
        streamer.interiorScene?.references.sortedActorEntries ?? streamer.composition.actorEntries()
    }

    /// Every resident cell's built scene: the interior alone, or the loaded exterior cells.
    public var residentScenes: [CellScene] {
        if let interiorScene = streamer.interiorScene {
            return [interiorScene]
        }
        return Array(streamer.composition.cells.values)
    }

    /// The built scene for one resident cell, or nil. It gives a cell's `XOWN` owner
    /// and `XLCN` link. An interior scene replaces the exterior composition.
    public func residentScene(at location: CellSceneLocation) -> CellScene? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.location == location ? interiorScene : nil
        }
        return streamer.composition.cells.values.first { $0.location == location }
    }

    /// Snapshot index for live package-condition evaluation. Unlike the actor
    /// list, this includes disabled REFRs that an explicit run-on may name.
    public func residentReferenceIndex() -> RuntimeReferenceIndex {
        streamer.interiorScene?.references ?? streamer.composition.mergedReferenceIndex()
    }

    private func distanceSquared(
        _ entry: RuntimeReferenceEntry,
        _ position: SIMD3<Float>
    ) -> Float {
        guard let actor = entry.placedActor else { return .greatestFiniteMagnitude }
        return simd_length_squared(actor.placement.position - position)
    }

    /// The appearance skips the last build reported for one ACHR, matched on the
    /// "ACHR <id>: " prefix. Empty when the actor resolved cleanly or is not
    /// resident; the readout tells those apart.
    public func appearanceSkipReasons(forActor formID: FormID) -> [String] {
        let prefix = "ACHR \(formID): "
        let summaries = streamer.interiorScene.map { [$0.summary] } ?? streamer.composition
            .actorSummaries()
        return summaries
            .flatMap(\.actorAppearanceSkipReasons)
            .filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }

    /// Which resident cell holds a reference, so a Papyrus world write can be
    /// attributed to one cell instead of every resident one.
    public func cellLocation(of key: ReferenceKey) -> CellSceneLocation? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.references[key] == nil ? nil : interiorScene.location
        }
        return streamer.composition.cellLocation(of: key)
    }

    public func activateInteractionTarget() {
        guard let interactionTarget = streamer.interactionTarget else {
            streamer.activationGate.onFailedPress?(nil)
            return
        }
        CellStreamer.Activation(
            streamer: streamer, isPress: true, speaker: streamer.talk.speaker
        ).activate(interactionTarget)
    }

    public func activate(_ target: InteractionTarget, offeringPerkChoices: Bool = true) {
        CellStreamer.Activation(streamer: streamer, speaker: streamer.talk.speaker)
            .activate(target, offeringPerkChoices: offeringPerkChoices)
    }

    public func scriptActivate(
        _ target: InteractionTarget, defaultProcessingOnly: Bool
    ) -> Bool {
        CellStreamer.Activation(streamer: streamer)
            .activate(
                target, offeringPerkChoices: false, defaultProcessingOnly: defaultProcessingOnly
            )
    }

    public func scriptUse(actor: ReferenceKey, defaultProcessingOnly: Bool) -> Bool? {
        guard let candidate = streamer.talk.candidate?(actor) else { return nil }
        guard !candidate.isRefused else { return false }
        let target = InteractionTarget(actor: candidate, hitPosition: candidate.feet, distance: 0)
        return CellStreamer.Activation(streamer: streamer, speaker: actor)
            .activate(
                target, offeringPerkChoices: false, defaultProcessingOnly: defaultProcessingOnly
            )
    }
}

/// The streamer is the app's answer to "what does this reference decode to,
/// and where is it right now" for the Papyrus world bridge. Only the player's
/// cell needs a new name here; the other members already existed.
extension CellStreamer: PapyrusWorldReferenceSource {
    public var playerCellLocation: CellSceneLocation? {
        currentCellLocation
    }
}

extension CellStreamer.Activation {
    /// One activation of `target`: the gate first, then the perk choices, the event,
    /// talk, and door. The lockpicking menu calls this again after a lock opens, and
    /// the perk choice menu with `offeringPerkChoices` false. An actor without a prompt
    /// gets the event and opens nothing. False when the target is blocked or refuses.
    @discardableResult
    func activate(
        _ target: InteractionTarget, offeringPerkChoices: Bool = true,
        defaultProcessingOnly: Bool = false
    ) -> Bool {
        let gate = streamer.activationGate
        if let refusal = gate.refusal(for: target, defaultProcessingOnly: defaultProcessingOnly) {
            let event = ActivationRefusalEvent(
                target: target, refusal: refusal, defaultProcessingOnly: defaultProcessingOnly
            )
            gate.refusals(event)
            if isPress {
                gate.onFailedPress?(event)
            }
            switch refusal {
            case .unlocked:
                // The opened lock starts a new, normal activation.
                return activate(target, offeringPerkChoices: offeringPerkChoices)
            case .notice:
                // Furniture that turns the player away with a message still answers true.
                return target.interaction.action == .use
            default:
                return false
            }
        }
        if offeringPerkChoices, gate.perkChoices?(target) == true {
            return true
        }
        // Read first, because the event closes the door.
        let onlyCloses = target.interaction.action == .open
            && streamer.events.isLoadDoorOpen?(target.interaction.reference) == true
        streamer.events.onInteraction(InteractionEvent(
            target: target, defaultProcessingOnly: defaultProcessingOnly
        ))
        // After the plain event, so an activated actor reaches the audio and
        // Papyrus subscribers in the same order an activated door does before
        // anything opens a menu on top of the world.
        if
            !target.interaction.hidesPrompt,
            let event = TalkActivationEvent(
                interaction: target.interaction,
                pickedSpeaker: speaker,
                placedKey: {
                    CellStreamer.ResidentSteps(streamer: streamer)
                        .referenceEntry(formID: target.interaction.reference)?.key
                }
            )
        {
            streamer.talk.activations(event)
        }
        let doors = streamer.doorState.doors
        let fade = target.interaction.isAutomaticDoor ? doors.automaticFade : doors.normalFade
        guard
            target.interaction.action == .open, !onlyCloses,
            streamer.events.isLoadDoorMoving?(target.interaction.reference) != true,
            streamer.transitions.requestDoorTransition(
                activeDoor(reference: target.interaction.reference), fade: fade, startsFade: false
            )
        else { return true }
        streamer.doorState.doorMotionInteraction = target.interaction
        // A random door moves only once its search found a target.
        if streamer.doorState.randomDoorFade == nil {
            streamer.transitions.startDoorMotion(target.interaction, fade: fade)
        }
        return true
    }

    /// A load door or a random door, which leads somewhere else.
    func activeDoor(reference: FormID) -> PlacedDoor? {
        if let interiorScene = streamer.interiorScene {
            return interiorScene.doors.first { $0.reference == reference }
        }
        return streamer.composition.door(reference: reference)
    }
}

extension InteractionTarget {
    /// One actor as a crosshair target, so HUD prompt, compass and readout read it the
    /// usual way. No sounds: a greeting is voice, not the base record's activation sound.
    /// A dead actor is searched, as a container is.
    init(actor: TalkCandidate, hitPosition: SIMD3<Float>, distance: Float) {
        let action: InteractionAction = actor.isDead ? .search : .talk
        var interaction = PlacedInteraction(
            reference: actor.reference,
            base: actor.base,
            position: actor.feet,
            name: actor.name,
            action: action,
            actionLabel: actor.actionLabel ?? action.defaultLabel,
            sounds: nil
        )
        interaction.hasLabelOverride = actor.actionLabel != nil
        interaction.talkOpensPockets = actor.opensPockets
        interaction.isCorpse = actor.isDead
        interaction.hidesPrompt = actor.hidesPrompt
        interaction.fightsPlayer = actor.fightsPlayer
        interaction.fixedPrompt = actor.fixedPrompt
        self.init(interaction: interaction, hitPosition: hitPosition, distance: distance)
    }
}
