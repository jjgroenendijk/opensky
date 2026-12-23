// Builds a leaf's machine setup from its parameters. A package with no procedure
// tree keeps the one-procedure reading: its first location and its first target.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureSetup {
    /// A place near a named or linked reference can be missing, and then the procedure fails.
    mutating func notePlace(_ place: PackagePlace?, of location: Package.Location) {
        guard location.kind == .nearLinkedReference || location.kind == .nearReference
        else { return }
        linkedPlace = location
        lacksPlace = place == nil
    }
}

extension PackageProcedureInputs {
    /// Orbit walks this many points round its circle.
    static let orbitPoints = 8

    /// An actor that already sits in the seat its procedure reserved skips the walk, so
    /// the step ends at once and the actor stays seated (docs/skyrim/world/furniture.md).
    func build(resolver: some PackageInputResolving) -> PackageLeafSetup {
        var result = leaf.inputIndexes.isEmpty
            ? legacy(resolver: resolver) : withInputs(resolver: resolver)
        if let seat = result.seat, resolver.sitsIn(seat) {
            result.setup.walks = false
        }
        return result
    }

    private func withInputs(resolver: some PackageInputResolving) -> PackageLeafSetup {
        let parameters = PackageProcedureParameters.table[leaf.kind] ?? PackageProcedureParameters()
        let place = place(at: parameters.place, resolver: resolver)
        let finds = finds(at: parameters.target, resolver: resolver)
        let targets = finds.map(\.reference)
        let targetPoint = targets.first.flatMap(resolver.position(of:))
        var setup = PackageProcedureSetup(
            kind: leaf.kind, center: place?.point ?? start,
            destination: targetPoint ?? place?.point, radius: Float(place?.radius ?? 0)
        )
        setup.seed = seed
        setup.placeReference = place?.reference
        setup.placeSpace = place?.space
        if case let .location(location)? = value(at: parameters.place) {
            setup.notePlace(place, of: location)
        }
        setup.targets = targets
        if targets.count > 1 {
            setup.targetPoints = targets.map(resolver.position(of:))
        }
        if leaf.kind == .activate || leaf.kind == .acquire {
            setup.activateTargets = targets.map(resolver.activateTarget)
        }
        setup.finds = finds
        setup.watched = references(at: parameters.watched, resolver: resolver).first
        setup.topic = topic(at: parameters.topic)
        setup.selector = target(at: parameters.selector)
        setup.seconds = number(at: parameters.seconds) ?? 0
        setup.near = number(at: parameters.near) ?? 0
        setup.far = number(at: parameters.far) ?? 0
        setup.height = number(at: parameters.height) ?? 0
        setup.flag = (number(at: parameters.flag) ?? 0) != 0
        setup.skipsWarning = number(at: parameters.warning) == 0
        setup.justHeadtracks = (number(at: parameters.headtrack) ?? 0) != 0
        setup.walks = setup.destination != nil && !setup.justHeadtracks
        if let count = parameters.count {
            setup.activationCount = Int(number(at: count) ?? 1)
        }
        var result = PackageLeafSetup(setup: setup)
        specialise(&result, parameters: parameters, resolver: resolver)
        if let seat = result.seat {
            result.setup.destination = seat.seat.root
            result.setup.walks = true
        }
        if leaf.kind == .sandbox {
            result.setup.sandbox = sandbox()
        }
        return result
    }

    /// What one kind of procedure adds to the common inputs.
    private func specialise(
        _ result: inout PackageLeafSetup, parameters: PackageProcedureParameters,
        resolver: some PackageInputResolving
    ) {
        let targets = result.setup.targets
        switch leaf.kind {
        case .patrol: result = patrol(result, resolver: resolver)
        case .sit, .sleep:
            let animation = Self.seatAnimation(of: leaf.kind)
            result.seat = targets.first.flatMap { resolver.seat(in: $0, animation: animation) }
        case .activate where result.setup.activationCount > 0:
            // Only furniture has seats, so any other target leaves the seat nil.
            result.seat = targets.first.flatMap {
                resolver.seat(in: $0, animation: FurnitureSeat.sitAnimation)
            }
            result.setup.sitsInTarget = result.seat != nil
        case .orbit: result.setup = orbit(result.setup)
        case .hover: result.setup.destination = result.setup.destination.map { $0 + height }
        case .forceGreet:
            greetSetup(&result.setup, parameters: parameters, resolver: resolver)
        // With the player as target the actor walks up before it talks.
        case .dialogueActivate where targets.first == .player:
            result.setup.watched = .player
            result.setup.approach = place(at: parameters.place, resolver: resolver)
        default: specialiseAct(&result.setup, parameters: parameters, resolver: resolver)
        }
    }

    private func specialiseAct(
        _ setup: inout PackageProcedureSetup, parameters: PackageProcedureParameters,
        resolver: some PackageInputResolving
    ) {
        switch leaf.kind {
        case .useWeapon:
            let place = place(at: parameters.place, resolver: resolver)
            setup = weaponSetup(setup, place: place?.point)
        case .keepAnEyeOn: setup = watchSetup(setup, resolver: resolver)
        case .guardArea: setup = guardSetup(setup, parameters: parameters)
        case .acquire: setup.acquireRules = acquireRules
        case .useMagic:
            setup.lacksTarget = setup.targets.isEmpty && target(at: parameters.target) != nil
        case .find: findSetup(&setup, parameters: parameters)
        case .eat:
            setup.meal = setup.selector.flatMap(Self.meal(of:))
            setup.eatsRealFood = number(at: parameters.createsFood) == 0
        default: break
        }
    }

    private func findSetup(
        _ setup: inout PackageProcedureSetup, parameters: PackageProcedureParameters
    ) {
        setup.searchesOwnInventory = number(
            at: PackageProcedureParameters.findOwnInventory
        ) != 0
        setup.shufflesFinds = isOn(at: PackageProcedureParameters.findShuffles)
        if case let .location(area)? = value(at: parameters.place), area.kind == .inCell {
            setup.findsInWholeCell = true
        }
    }

    private var acquireRules: PackageAcquireRules {
        PackageAcquireRules(
            steals: isOn(at: PackageProcedureParameters.acquireSteals),
            pickpockets: isOn(at: PackageProcedureParameters.acquirePickpockets),
            kills: isOn(at: PackageProcedureParameters.acquireKills)
        )
    }

    private func isOn(at position: Int) -> Bool {
        (number(at: position) ?? 0) != 0
    }

    /// Any object type gives the default food. A target that names a reference is no food.
    private static func meal(of food: Package.Target) -> PackageMeal? {
        switch food.kind {
        case .objectType: .defaultFood
        case .objectID: .form(FormID(food.value))
        default: nil
        }
    }

    /// A force greet always greets the player, from inside a place of its own.
    private func greetSetup(
        _ setup: inout PackageProcedureSetup, parameters: PackageProcedureParameters,
        resolver: some PackageInputResolving
    ) {
        setup.watched = .player
        setup.greetingTopic = greetingTopic(at: parameters.topic)
        setup.approach = place(at: parameters.approach, resolver: resolver)
        if case .location? = value(at: parameters.approach), setup.approach == nil {
            setup.lacksPlace = true
        }
    }

    /// SuspiciousOf names a group more often than one reference, so the guard looks for its
    /// intruder itself. A missing WarnOnlyRadius is the area's radius
    /// (docs/skyrim/ai/guard-procedure.md).
    private func guardSetup(
        _ base: PackageProcedureSetup, parameters: PackageProcedureParameters
    ) -> PackageProcedureSetup {
        var setup = base
        setup.watched = nil
        setup.suspect = target(at: parameters.watched)
        setup.far = number(at: parameters.far) ?? base.radius
        if case let .location(area)? = value(at: parameters.place), area.kind == .inCell {
            setup.areaCell = area.formID
        }
        return setup
    }

    /// The vanilla `Sandbox` template's ten inputs by `BNAM` name, which differ from the
    /// wiki's twelve: Allow Eating 1, Allow Sleeping 2, Allow Conversation 3, Allow Idle
    /// Markers 4, Allow Sitting 5, Allow Wandering 6, Energy 8, Allow Special Furniture 9
    /// (docs/skyrim/ai/sandbox.md).
    private func sandbox() -> PackageSandboxSetup {
        var sandbox = plainSandbox
        sandbox.eats = (number(at: 1) ?? 0) != 0
        sandbox.usesIdleMarkers = (number(at: 4) ?? 1) != 0
        sandbox.sleeps = (number(at: 2) ?? 0) != 0
        sandbox.allowsConversation = (number(at: 3) ?? 1) != 0
        sandbox.sits = (number(at: 5) ?? 1) != 0
        sandbox.wanders = (number(at: 6) ?? 1) != 0
        sandbox.usesSpecialFurniture = number(at: 9).map { $0 != 0 } ?? sandbox.sits
        sandbox.energy = min(max(number(at: 8) ?? sandbox.energy, 0), 100)
        return sandbox
    }

    /// A sandbox before its inputs are read.
    private var plainSandbox: PackageSandboxSetup {
        var sandbox = PackageSandboxSetup(settings: sandboxSettings, start: start)
        sandbox.energy = min(max(ownEnergy ?? sandbox.energy, 0), 100)
        sandbox.ownEnergy = sandbox.energy
        return sandbox
    }

    /// Sleep lies down in a bed's sleep marker; Sit takes a sit marker first.
    static func seatAnimation(of kind: PackageProcedureKind) -> UInt16 {
        kind == .sleep ? FurnitureSeat.sleepAnimation : FurnitureSeat.sitAnimation
    }

    private var height: SIMD3<Float> {
        SIMD3(0, 0, number(at: PackageProcedureParameters.table[leaf.kind]?.height) ?? 0)
    }

    /// Patrol's Bool parameters: Repeatable?, Start At Nearest?, Ride Horse if Possible?,
    /// and Static Pathing?, after Patrol Start and Patrol Radius.
    private func patrol(
        _ base: PackageLeafSetup, resolver: some PackageInputResolving
    ) -> PackageLeafSetup {
        let flags = (2 ... 5).map { (number(at: $0) ?? 0) != 0 }
        let walk = target(at: 0).flatMap(resolver.patrolPath(from:)) ?? []
        var result = Self.patrolSetup(base, walk: walk, flags: flags, start: start)
        result.setup.skyMarkers = target(at: 0).map(resolver.skyMarkers(from:)) ?? []
        result.setup.noteMarkers(target(at: 0).map(resolver.patrolMarkers(from:)) ?? [])
        result.setup.radius = max(0, number(at: 1) ?? 0)
        return result
    }

    static func patrolSetup(
        _ base: PackageLeafSetup, walk path: [SIMD3<Float>], flags: [Bool], start: SIMD3<Float>
    ) -> PackageLeafSetup {
        var result = base
        let flags = flags.count == 4 ? flags : [false, false, false, false]
        // A static path always uses the whole list from the first marker.
        let nearest = flags[1] && !flags[3] ? Self.nearest(of: path, to: start) : 0
        // A plain patrol drops the markers before its start. A repeatable one walks them later.
        let walk = flags[0] ? path : Array(path.dropFirst(nearest))
        result.setup.firstStop = flags[0] ? nearest : 0
        result.isDirect = flags[3]
        result.setup.staticPathing = flags[3]
        result.setup.repeats = flags[0]
        result.setup.destination = walk.first ?? base.setup.destination
        result.setup.path = Array(walk.dropFirst())
        result.setup.walks = result.setup.destination != nil
        return result
    }

    /// One circle round the place at the middle of the two radii, above it by the height.
    private func orbit(_ base: PackageProcedureSetup) -> PackageProcedureSetup {
        var setup = base
        let ring = max((setup.near + setup.far) / 2, setup.radius)
        let points = (0 ..< Self.orbitPoints).map { step -> SIMD3<Float> in
            let angle = Float(step) / Float(Self.orbitPoints) * 2 * Float.pi
            return setup.center + SIMD3(cos(angle) * ring, sin(angle) * ring, setup.height)
        }
        setup.destination = points.first
        setup.path = Array(points.dropFirst()) + points.prefix(1)
        setup.loopStop = 1
        setup.walks = true
        return setup
    }

    /// A package with no tree: its first location input is the place, and its first
    /// single-reference input the patrol start or the furniture.
    private func legacy(resolver: some PackageInputResolving) -> PackageLeafSetup {
        let all = values.keys.sorted().compactMap { values[$0] }
        let location = all.lazy.compactMap { value -> Package.Location? in
            if case let .location(location) = value {
                return location
            }
            return nil
        }.first
        let target = all.lazy.compactMap { value -> Package.Target? in
            if case let .target(target) = value {
                return target
            }
            return nil
        }.first
        let place = location.flatMap(resolver.place(of:))
        let seat = leaf.kind == .sit || leaf.kind == .sleep
            ? target.flatMap(resolver.reference(of:)).flatMap {
                resolver.seat(in: $0, animation: Self.seatAnimation(of: leaf.kind))
            } : nil
        var setup = PackageProcedureSetup(
            kind: leaf.kind, center: place?.point ?? start,
            destination: seat?.seat.root ?? place?.point,
            radius: Float(place?.radius ?? 0)
        )
        setup.seed = seed
        setup.placeReference = place?.reference
        if let location {
            setup.notePlace(place, of: location)
        }
        if leaf.kind == .sandbox {
            setup.sandbox = plainSandbox
        }
        var result = PackageLeafSetup(setup: setup, seat: seat)
        if leaf.kind == .patrol {
            let flags = all.compactMap { value -> Bool? in
                if case let .boolean(flag) = value {
                    return flag
                }
                return nil
            }
            let walk = target.flatMap(resolver.patrolPath(from:)) ?? []
            result = Self.patrolSetup(result, walk: walk, flags: flags, start: start)
            result.setup.skyMarkers = target.map(resolver.skyMarkers(from:)) ?? []
            result.setup.noteMarkers(target.map(resolver.patrolMarkers(from:)) ?? [])
            result.setup.walks = true
        }
        return result
    }

    /// "Start At Nearest?": the marker nearest `start`.
    static func nearest(of path: [SIMD3<Float>], to start: SIMD3<Float>) -> Int {
        path.indices.min {
            simd_distance_squared(path[$0], start) < simd_distance_squared(path[$1], start)
        } ?? 0
    }
}

extension PackageProcedureSetup {
    /// What the markers of a patrol ask, and where the last one leads back to.
    mutating func noteMarkers(_ markers: [PatrolMarker]) {
        patrolMarkers = markers
        let stops = [destination].compactMap(\.self) + path
        loopStop = markers.last?.leadsBackTo.flatMap(stops.firstIndex(of:))
    }
}
