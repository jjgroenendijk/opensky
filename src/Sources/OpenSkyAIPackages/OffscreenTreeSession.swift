// The session side of a procedure tree whose actor no loaded cell holds: its places and
// targets may lie in any cell.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

@MainActor
struct OffscreenTreeSession: PackageTreeHost, PackageInputResolving {
    let world: any OffscreenScheduleWorld
    var actor: OffscreenActor
    /// Where the actor stood when its package began.
    let start: OffscreenPlace
    let values: [Int8: Package.DataValue]
    let seed: UInt64
    let translation: FormIDTranslation?
    let clock: GameClock
    var context: ConditionContext

    /// The cheap versions decide everything at an update of the actor.
    var startsProcedures: Bool {
        false
    }

    mutating func passes(_ conditions: [Condition]) -> Bool {
        context.subject = actor.key
        context.clock = clock
        var evaluator = ConditionEvaluator(context: context)
        evaluator.context.formIDTranslation = translation
        let outcome = evaluator.evaluate(conditions)
        evaluator.context.formIDTranslation = context.formIDTranslation
        context = evaluator.context
        return outcome.isTrue
    }

    func setup(
        for leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]]
    ) -> PackageLeafSetup {
        inputs(of: leaf, objectLists: objectLists).build(resolver: self)
    }

    private func inputs(
        of leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]]
    ) -> PackageProcedureInputs {
        PackageProcedureInputs(
            leaf: leaf, values: values, objectLists: objectLists, start: actor.place.point,
            seed: seed &+ UInt64(leaf.node)
        )
    }

    // MARK: - Places of a procedure

    /// The place a procedure works at, read again at each update. A package without a tree
    /// has no input indexes, and its first location counts.
    func place(
        of leaf: PackageProcedureLeaf, objectLists: [Int8: [PackageFind]]
    ) -> OffscreenPlace? {
        guard let location = location(of: leaf) else { return nil }
        guard location.kind == .dataInput else { return offscreenPlace(of: location) }
        guard let index = Int8(exactly: location.value) else { return nil }
        let reference: ReferenceKey? = if let list = objectLists[index] {
            list.first?.reference
        } else if case let .target(target)? = values[index] {
            self.reference(of: target)
        } else {
            nil
        }
        var place = reference.flatMap { world.offscreenTarget($0)?.place }
        place?.radius = Float(max(0, location.radius))
        return place
    }

    func location(of leaf: PackageProcedureLeaf) -> Package.Location? {
        guard !leaf.inputIndexes.isEmpty else { return firstLocation }
        let position = PackageProcedureParameters.table[leaf.kind]?.place
        let inputs = inputs(of: leaf, objectLists: [:])
        guard case let .location(location)? = inputs.value(at: position) else { return nil }
        return location
    }

    private var firstLocation: Package.Location? {
        for index in values.keys.sorted() {
            if case let .location(location)? = values[index] {
                return location
            }
        }
        return nil
    }

    /// The input that names what a procedure acts on, and the patrol's start.
    func target(of leaf: PackageProcedureLeaf) -> Package.Target? {
        guard leaf.inputIndexes.isEmpty else {
            return inputs(of: leaf, objectLists: [:])
                .target(at: PackageProcedureParameters.table[leaf.kind]?.target)
        }
        for index in values.keys.sorted() {
            if case let .target(target)? = values[index] {
                return target
            }
        }
        return nil
    }

    private func offscreenPlace(of location: Package.Location) -> OffscreenPlace? {
        switch location.kind {
        case .nearSelf:
            var place = actor.place
            place.radius = Float(max(0, location.radius))
            return place
        case .nearPackageStart:
            var place = start
            place.radius = Float(max(location.radius, Self.smallestLocationRadius))
            return place
        default:
            return world.offscreenPlace(of: location, actor: actor)
        }
    }

    /// `fAIDistanceRadiusMinLocation` (docs/skyrim/formats/packages.md).
    private static let smallestLocationRadius: Int32 = 100

    // MARK: - PackageInputResolving

    func place(of location: Package.Location) -> PackagePlace? {
        offscreenPlace(of: location)?.packagePlace
    }

    func reference(of target: Package.Target) -> ReferenceKey? {
        if target.kind == .actor {
            return actor.key
        }
        return target.referenceLocation
            .flatMap { world.offscreenPlace(of: $0, actor: actor)?.reference?.key }
    }

    func position(of reference: ReferenceKey) -> SIMD3<Float>? {
        world.offscreenTarget(reference)?.place.point
    }

    func kind(of reference: ReferenceKey) -> PackagePlaceReference.Kind {
        world.packageReferenceKind(reference)
    }

    func activateTarget(_ reference: ReferenceKey) -> PackageActivateTarget? {
        reference == actor.key ? nil : PackageActivateTarget(
            isActor: kind(of: reference) == .actor,
            extraReach: world.packageExtraReach(of: reference)
        )
    }

    func patrolPath(from start: Package.Target) -> [SIMD3<Float>]? {
        world.offscreenPatrol(from: start, actor: actor).map(\.place.point)
    }

    func patrolMarkers(from start: Package.Target) -> [PatrolMarker] {
        world.packagePatrolMarkers(from: start, actor: actor.key, aliasQuest: actor.aliasQuest)
    }

    /// Nobody sits at the low levels.
    func seat(in _: ReferenceKey, animation _: UInt16) -> PackageSeat? {
        nil
    }
}
