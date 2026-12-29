// The session side of one actor's procedure tree: branch conditions read the live
// context, and parameters resolve through the package world.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

@MainActor
struct PackageTreeSession: PackageTreeHost, PackageInputResolving {
    let world: any PackageWorld
    let actor: ReferenceKey
    let aliasQuest: FormID?
    let clock: GameClock
    let values: [Int8: Package.DataValue]
    let translation: FormIDTranslation?
    let seed: UInt64
    var guardWarnings = AggroWarningSettings.vanilla
    var sandboxSettings = SandboxSettings.vanilla
    var flightDistances = FlightDistances.vanilla
    /// Builds the context the branch conditions read; a coordinator shares one per frame.
    let makeContext: () -> ConditionContext
    /// Read once, on the first branch condition, because a context costs a world walk.
    private var context: ConditionContext?
    private let conditionFunctions: ConditionFunctionRegistry

    init(
        world: any PackageWorld, actor: ReferenceKey, aliasQuest: FormID?,
        package: ResolvedPackage, values: [Int8: Package.DataValue], clock: GameClock,
        translation: FormIDTranslation?, conditionFunctions: ConditionFunctionRegistry,
        makeContext: (() -> ConditionContext)? = nil
    ) {
        self.world = world
        self.conditionFunctions = conditionFunctions
        self.makeContext = makeContext ?? { world.packageConditionContext(clock: clock) }
        self.actor = actor
        self.aliasQuest = aliasQuest
        self.clock = clock
        self.translation = translation
        self.values = values
        seed = UInt64(package.package.formID.rawValue)
    }

    mutating func passes(_ conditions: [Condition]) -> Bool {
        var live = context ?? makeContext()
        live.subject = actor
        live.clock = clock
        context = live
        live.functions = conditionFunctions
        var evaluator = ConditionEvaluator(context: live)
        evaluator.context.formIDTranslation = translation
        let outcome = evaluator.evaluate(conditions)
        evaluator.context.formIDTranslation = live.formIDTranslation
        context = evaluator.context
        return outcome.isTrue
    }

    func setup(
        for leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]]
    ) -> PackageLeafSetup {
        var inputs = PackageProcedureInputs(
            leaf: leaf, values: values, objectLists: objectLists,
            start: world.packageActorPosition(actor) ?? .zero,
            seed: seed &+ UInt64(leaf.node)
        )
        inputs.sandboxSettings = sandboxSettings
        inputs.ownEnergy = leaf.kind == .sandbox ? world.packageActorEnergy(actor) : nil
        var result = inputs.build(resolver: self)
        result.setup.guardWarnings = guardWarnings
        result.setup.finds = result.setup.finds.map(current)
        result.setup.startsElsewhere = !SceneSpace.match(
            result.setup.placeSpace, world.packageActorSpace(actor)
        )
        return result
    }

    func exists(_ reference: ReferenceKey) -> Bool {
        world.packageActorPosition(reference) != nil
    }

    /// A holder that died since the Find is a body the actor may search.
    private func current(_ find: PackageFind) -> PackageFind {
        var find = find
        let isOnActor = find.place == .carried || find.place == .worn
        if isOnActor, world.packageActorActivity(find.reference) == .dead {
            find.place = .openHolder
        }
        return find
    }

    func senses(watching watched: ReferenceKey) -> PackageSenses? {
        guard let feet = world.packageActorPosition(actor) else { return nil }
        var senses = PackageSenses(
            actor: feet, watched: world.packageActorPosition(watched),
            watchedGait: world.packageActorGait(watched)
        )
        senses.flightDistances = flightDistances
        if case .interior = world.packageActorSpace(actor) {
            senses.isIndoors = true
        }
        return senses
    }

    func place(of location: Package.Location) -> PackagePlace? {
        world.packagePlace(of: location, actor: actor, aliasQuest: aliasQuest)
    }

    func reference(of target: Package.Target) -> ReferenceKey? {
        world.packageReference(target, actor: actor, aliasQuest: aliasQuest)
    }

    func position(of reference: ReferenceKey) -> SIMD3<Float>? {
        world.packageActorPosition(reference)
    }

    func kind(of reference: ReferenceKey) -> PackagePlaceReference.Kind {
        world.packageReferenceKind(reference)
    }

    func activateTarget(_ reference: ReferenceKey) -> PackageActivateTarget? {
        reference == actor ? nil : PackageActivateTarget(
            isActor: kind(of: reference) == .actor,
            extraReach: world.packageExtraReach(of: reference),
            hasEndHeading: world.packageHasEndHeading(reference)
        )
    }

    func find(of reference: ReferenceKey) -> PackageFind {
        world.packageFind(of: reference, actor: actor)
    }

    func patrolPath(from start: Package.Target) -> [SIMD3<Float>]? {
        world.packagePatrolPath(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    func skyMarkers(from start: Package.Target) -> [SkyMarker] {
        world.packageSkyMarkers(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    func patrolMarkers(from start: Package.Target) -> [PatrolMarker] {
        world.packagePatrolMarkers(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    func seat(in furniture: ReferenceKey, animation: UInt16) -> PackageSeat? {
        world.packageSeat(in: furniture, actor: actor, animation: animation)
    }

    func sitsIn(_ seat: PackageSeat) -> Bool {
        world.packageActorSeat(actor) == seat
    }
}
