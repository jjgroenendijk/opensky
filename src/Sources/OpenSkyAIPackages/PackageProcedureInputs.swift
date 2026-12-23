// Reads one procedure's parameters, by the `PKC2` data input indexes of its leaf,
// into the setup its machine runs. Parameter order is the Creation Kit wiki's, and
// matches the `BNAM` input names of the vanilla templates.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
import simd

/// The world lookups a procedure's parameters need.
@MainActor
protocol PackageInputResolving {
    func place(of location: Package.Location) -> PackagePlace?
    func reference(of target: Package.Target) -> ReferenceKey?
    func position(of reference: ReferenceKey) -> SIMD3<Float>?
    func kind(of reference: ReferenceKey) -> PackagePlaceReference.Kind
    /// What an Activate must know of `reference`, or nil for the actor itself.
    func activateTarget(_ reference: ReferenceKey) -> PackageActivateTarget?
    /// A named reference as an entry of an object list.
    func find(of reference: ReferenceKey) -> PackageFind
    func patrolPath(from start: Package.Target) -> [SIMD3<Float>]?
    /// The Sky Markers among the points of `patrolPath`.
    func skyMarkers(from start: Package.Target) -> [SkyMarker]
    /// What the markers at those points ask of the walk to them.
    func patrolMarkers(from start: Package.Target) -> [PatrolMarker]
    func seat(in furniture: ReferenceKey, animation: UInt16) -> PackageSeat?
    /// Whether the actor already sits in `seat`, so a sit there needs no walk.
    func sitsIn(_ seat: PackageSeat) -> Bool
}

extension PackageInputResolving {
    func kind(of _: ReferenceKey) -> PackagePlaceReference.Kind {
        .other
    }

    func activateTarget(_: ReferenceKey) -> PackageActivateTarget? {
        PackageActivateTarget()
    }

    func find(of reference: ReferenceKey) -> PackageFind {
        PackageFind(reference: reference)
    }

    func sitsIn(_: PackageSeat) -> Bool {
        false
    }

    func skyMarkers(from _: Package.Target) -> [SkyMarker] {
        []
    }

    func patrolMarkers(from _: Package.Target) -> [PatrolMarker] {
        []
    }
}

/// Where each kind reads its parameters, as positions in its `PKC2` list.
nonisolated struct PackageProcedureParameters: Sendable {
    var place: Int?
    var target: Int?
    var watched: Int?
    var topic: Int?
    var selector: Int?
    var seconds: Int?
    var near: Int?
    var far: Int?
    var height: Int?
    var flag: Int?
    var warning: Int?
    var count: Int?
    var headtrack: Int?
    var approach: Int?
    var createsFood: Int?

    static let table: [PackageProcedureKind: Self] = [
        .travel: Self(place: 0), .wander: Self(place: 0), .sandbox: Self(place: 0),
        .patrol: Self(target: 0), .sleep: Self(target: 0), .sit: Self(target: 0),
        .eat: Self(selector: 0, createsFood: 1), .wait: Self(seconds: 0),
        .acquire: Self(target: 0, count: 1), .activate: Self(target: 0, count: 1),
        .dialogueActivate: Self(place: 1, target: 0),
        .escort: Self(place: 2, watched: 0, far: 5),
        .find: Self(place: 0, selector: 1),
        .flee: Self(place: 1, watched: 0, far: 5, flag: 2),
        .flightGrab: Self(target: 0),
        .follow: Self(watched: 0, near: 1, far: 2),
        .followTo: Self(place: 1, watched: 0, near: 2, far: 3),
        .forceGreet: Self(place: 2, topic: 0, approach: 1),
        .guardArea: Self(place: 0, watched: 1, near: 3, far: 2),
        .holdPosition: Self(place: 0),
        .hover: Self(place: 0, height: 1), .keepAnEyeOn: Self(target: 0),
        .lockDoors: Self(place: 0, warning: 1), .unlockDoors: Self(place: 0),
        .orbit: Self(place: 0, near: 1, far: 2, height: 3),
        .say: Self(target: 1, topic: 0),
        .shout: Self(place: 0, target: 2, selector: 1, flag: 3, headtrack: 4),
        .useIdleMarker: Self(target: 0),
        .useMagic: Self(place: 0, target: 2, selector: 1),
        .useWeapon: Self(place: 0, target: 2, selector: 1)
    ]

    /// Find writes what it found into its third parameter, an object list.
    static let findOutput = 2
    /// Find's "search the actor's own inventory" and "randomise the list".
    static let findOwnInventory = 3
    static let findShuffles = 4
    /// Acquire's AllowStealing, AllowPickpocket, and AllowKilling.
    static let acquireSteals = 2
    static let acquirePickpockets = 3
    static let acquireKills = 4
}

/// A leaf's machine and what the coordinator keeps beside it.
nonisolated public struct PackageLeafSetup: Equatable, Sendable {
    public var setup: PackageProcedureSetup
    var seat: PackageSeat?
    /// A static-pathing patrol walks straight between its markers.
    var isDirect = false
}

/// One leaf's parameter values, with the object lists earlier leaves filled.
@MainActor
struct PackageProcedureInputs {
    let leaf: PackageProcedureLeaf
    /// The package's data inputs by index, its own over its template's.
    let values: [Int8: Package.DataValue]
    let objectLists: [Int8: [PackageFind]]
    let start: SIMD3<Float>
    let seed: UInt64
    var sandboxSettings = SandboxSettings.vanilla
    /// The actor's own Energy, for a sandbox with no Energy input.
    var ownEnergy: Float?

    /// The data inputs of `package` over those of `template`, by index.
    nonisolated static func values(
        of package: Package, template: Package?
    ) -> [Int8: Package.DataValue] {
        var values: [Int8: Package.DataValue] = [:]
        for input in (template?.dataInputs ?? []) + package.dataInputs {
            if let index = input.index {
                values[index] = input.value
            }
        }
        return values
    }

    /// The input index of the parameter at `position`, when it has one.
    func index(at position: Int?) -> Int8? {
        guard let position, leaf.inputIndexes.indices.contains(position) else { return nil }
        return leaf.inputIndexes[position]
    }

    func value(at position: Int?) -> Package.DataValue? {
        index(at: position).flatMap { values[$0] }
    }

    func number(at position: Int?) -> Float? {
        value(at: position)?.number
    }

    func references(at position: Int?, resolver: some PackageInputResolving) -> [ReferenceKey] {
        finds(at: position, resolver: resolver).map(\.reference)
    }

    /// What a target parameter names: a filled object list, or one reference.
    func finds(at position: Int?, resolver: some PackageInputResolving) -> [PackageFind] {
        guard let index = index(at: position) else { return [] }
        if let list = objectLists[index] {
            return list
        }
        guard case let .target(target)? = values[index] else { return [] }
        return resolver.reference(of: target).map { [resolver.find(of: $0)] } ?? []
    }

    func target(at position: Int?) -> Package.Target? {
        if case let .target(target)? = value(at: position) {
            return target
        }
        return nil
    }

    func place(at position: Int?, resolver: some PackageInputResolving) -> PackagePlace? {
        guard case let .location(location)? = value(at: position) else { return nil }
        guard location.kind == .dataInput else { return resolver.place(of: location) }
        return inputPlace(location, resolver: resolver)
    }

    /// `PLDT` kind 11: near the reference that another data input names, with this radius.
    /// An input that names no reference gives no place (docs/skyrim/formats/packages.md).
    private func inputPlace(
        _ location: Package.Location, resolver: some PackageInputResolving
    ) -> PackagePlace? {
        guard let index = Int8(exactly: location.value) else { return nil }
        let reference: ReferenceKey? = if let list = objectLists[index] {
            list.first?.reference
        } else if case let .target(target)? = values[index] {
            resolver.reference(of: target)
        } else {
            nil
        }
        guard let reference, let point = resolver.position(of: reference) else { return nil }
        return PackagePlace(
            point: point, radius: location.radius,
            reference: PackagePlaceReference(key: reference, kind: resolver.kind(of: reference))
        )
    }

    func topic(at position: Int?) -> FormID? {
        guard case let .topic(topic)? = value(at: position) else { return nil }
        return topic.nonNull
    }

    /// The subtype `HELO` picks no line, so the actor says its normal greeting
    /// (docs/skyrim/ai/force-greet-procedure.md#the-line).
    func greetingTopic(at position: Int?) -> Package.GreetingTopic? {
        switch value(at: position) {
        case let .topic(topic)?: topic.nonNull.map { .topic($0) }
        case let .topicSubtype(code)? where code != "HELO": .subtype(FourCC(code: code))
        default: nil
        }
    }
}
