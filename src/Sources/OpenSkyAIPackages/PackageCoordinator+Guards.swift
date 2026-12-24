// Whom a guard takes for an intruder, and what it senses of it
// (docs/skyrim/ai/guard-procedure.md#who-is-an-intruder).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What a guard asks of every actor near it.
nonisolated public struct GuardSuspectQuery: Equatable, Sendable {
    /// The SuspiciousOf input. Nil is any actor.
    public let suspiciousOf: Package.Target?
    /// The reference at the centre of the guarded area.
    public let center: ReferenceKey?
    public let aliasQuest: FormID?

    public init(suspiciousOf: Package.Target?, center: ReferenceKey?, aliasQuest: FormID?) {
        self.suspiciousOf = suspiciousOf
        self.center = center
        self.aliasQuest = aliasQuest
    }
}

/// What is the same about an actor for every guard that looks at it.
nonisolated public struct GuardCandidate: Equatable, Sendable {
    public let key: ReferenceKey
    public let point: SIMD3<Float>

    public init(key: ReferenceKey, point: SIMD3<Float>) {
        self.key = key
        self.point = point
    }
}

/// An actor that a guard would warn if it came near enough.
nonisolated public struct GuardSuspect: Equatable, Sendable {
    public let key: ReferenceKey
    public let point: SIMD3<Float>
    /// The guard detects it now, or did a moment ago.
    public let isKnown: Bool

    public init(key: ReferenceKey, point: SIMD3<Float>, isKnown: Bool) {
        self.key = key
        self.point = point
        self.isKnown = isKnown
    }
}

extension PackageCoordinator.CommandSteps {
    /// A guard that warns also turns to its intruder.
    func guardSenses(
        of actor: ReferenceKey, machine: PackageProcedureMachine, session: PackageTreeSession
    ) -> PackageSenses? {
        guard let world = host.world, let feet = world.packageActorPosition(actor) else {
            return nil
        }
        var senses = PackageSenses(actor: feet, watched: nil)
        senses.isInPlaceSpace = SceneSpace.match(
            machine.setup.placeSpace, world.packageActorSpace(actor)
        )
        guard machine.state != .moving else { return senses }
        let suspects = world.packageGuardSuspects(of: actor, matching: GuardSuspectQuery(
            suspiciousOf: machine.setup.suspect, center: machine.placeReference?.key,
            aliasQuest: session.aliasQuest
        ), among: host.guardCandidates())
        senses.suspects = suspects.map(\.key)
        let present = presentIntruder(of: machine, world: world)
        senses.intruder = machine.chosenIntruder(
            among: suspects, present: present?.point, senses: senses
        ) ?? present?.key
        guard let intruder = senses.intruder else { return senses }
        senses.watched = world.packageActorPosition(intruder)
        senses.awareness = world.packageActorAwareness(of: actor, toward: intruder)
        if !machine.isWarning, senses.awareness == .unaware {
            // It was detected a moment ago, which is enough to start.
            senses.awareness = .noticed
        }
        senses.isInsideArea = senses.watched.map { point in
            isInCell(of: machine.center, intruder: point, watched: intruder, actor: actor)
        } ?? false
        if machine.isWarning, let point = senses.watched {
            senses.facesWatched = faces(point, from: feet, actor: actor, world: world)
        }
        return senses
    }

    /// Whom the guard warns now, unless it is gone or down.
    private func presentIntruder(
        of machine: PackageProcedureMachine, world: any PackageWorld
    ) -> (key: ReferenceKey, point: SIMD3<Float>)? {
        guard
            let key = machine.warnedIntruder, !world.packageActorIsDown(key),
            let point = world.packageActorPosition(key)
        else { return nil }
        return (key, point)
    }

    private func faces(
        _ point: SIMD3<Float>, from feet: SIMD3<Float>, actor: ReferenceKey,
        world: any PackageWorld
    ) -> Bool {
        let offset = point - feet
        let tolerance = AggroRadiusRule.lineFacingRadians
        let left = world.turnPackageActor(
            actor, toHeading: atan2f(offset.x, offset.y), within: tolerance
        )
        return left.map { abs($0) <= tolerance } ?? true
    }

    /// Whether the intruder is in the cell that holds `point`: the guard's interior, or
    /// the point's square of its worldspace.
    private func isInCell(
        of point: SIMD3<Float>, intruder: SIMD3<Float>, watched: ReferenceKey,
        actor: ReferenceKey
    ) -> Bool {
        guard
            let space = host.world?.packageActorSpace(watched),
            space == host.world?.packageActorSpace(actor)
        else { return false }
        if case .interior = space {
            return true
        }
        return CellCoordinate(containing: intruder) == CellCoordinate(containing: point)
    }
}
