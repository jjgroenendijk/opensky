// A guard warns an intruder three times and then attacks, a follower sprints and sneaks with
// its target, and the situation scan names combat, spectator, and dead-body situations.

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

struct PackageProcedureGuardTests {
    private static let intruder = ReferenceKey.player

    /// A guard at the origin: attack inside 100 units, an area of 500, warn inside 900.
    private func guardMachine(
        interval: Float = AggroWarningSettings.vanilla.warningSeconds, areaCell: FormID? = nil,
        isAtReference: Bool = false
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(
            kind: .guardArea, center: .zero, destination: .zero, radius: 500
        )
        setup.guardWarnings.warningSeconds = interval
        setup.areaCell = areaCell
        if isAtReference {
            setup.placeReference = PackagePlaceReference(key: .player, kind: .other)
        }
        setup.near = 100
        setup.far = 900
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        _ = machine.handle(.arrived)
        machine.intruder = Self.intruder
        return machine
    }

    private func observe(
        _ key: ReferenceKey, at x: Float, dead: Bool = false, fighting: Bool = false
    ) -> PackageSituationObservation {
        PackageSituationObservation(
            key: key,
            position: [x, 0, 0],
            isDead: dead,
            isFighting: fighting
        )
    }

    private func sense(
        _ machine: inout PackageProcedureMachine, at x: Float
    ) -> [PackageProcedureCommand] {
        sense(&machine, PackageSenses(actor: .zero, watched: [x, 0, 0]))
    }

    /// The commands of one look, with every act answered.
    private func sense(
        _ machine: inout PackageProcedureMachine, _ senses: PackageSenses,
        answer: PackageActionResult = .done
    ) -> [PackageProcedureCommand] {
        let commands = machine.handle(.sensed(senses))
        for _ in commands {
            _ = machine.handle(.acted(answer))
        }
        return commands
    }

    /// One warning interval passes, and the guard looks again.
    private func senseAfterInterval(
        _ machine: inout PackageProcedureMachine, at x: Float
    ) -> [PackageProcedureCommand] {
        _ = machine.handle(.tick(AggroWarningSettings.vanilla.warningSeconds))
        return sense(&machine, at: x)
    }

    @Test func aGuardWarnsThreeTimesThenAttacks() {
        var machine = guardMachine()
        #expect(machine.state == .waiting)
        #expect(sense(&machine, at: 1000).isEmpty)
        #expect(sense(&machine, at: 300) == [.act(.threaten(Self.intruder))])
        #expect(machine.isWarning)
        #expect(sense(&machine, at: 300).isEmpty)
        for count in 1 ... 3 {
            #expect(
                senseAfterInterval(&machine, at: 300)
                    == [.act(.warn(Self.intruder))]
            )
            #expect(machine.guardWatch.warnings == count)
        }
        #expect(senseAfterInterval(&machine, at: 300) == [
            .act(.endWarning(Self.intruder, sheathes: false)),
            .act(.attack(Self.intruder))
        ])
        #expect(machine.state == .waiting)
        #expect(!machine.isWarning)
    }

    /// Between the area's edge and the warn distance no warning counts.
    @Test func aGuardWarnsForEverOutsideItsArea() {
        var machine = guardMachine()
        _ = sense(&machine, at: 700)
        for _ in 0 ..< 6 {
            #expect(
                senseAfterInterval(&machine, at: 700)
                    == [.act(.warn(Self.intruder))]
            )
        }
        #expect(machine.guardWatch.warnings == 0)
    }

    @Test func theWarningTimerSettingSpacesTheWarnings() {
        var machine = guardMachine(interval: 2)
        // The time before the intruder came does not count.
        _ = machine.handle(.tick(30))
        #expect(sense(&machine, at: 300) == [.act(.threaten(Self.intruder))])
        _ = machine.handle(.tick(1))
        #expect(sense(&machine, at: 300).isEmpty)
        _ = machine.handle(.tick(1))
        #expect(sense(&machine, at: 300) == [.act(.warn(Self.intruder))])
    }

    @Test func aGuardAttacksAtOnceInsideTheImmediateRadius() {
        var machine = guardMachine()
        #expect(sense(&machine, at: 50) == [.act(.attack(Self.intruder))])
    }

    @Test func aGuardStandsDownWhenTheIntruderLeavesOrIsGone() {
        let gone = PackageSenses(actor: .zero, watched: nil)
        for left in [PackageSenses(actor: .zero, watched: [1000, 0, 0]), gone] {
            var machine = guardMachine()
            _ = sense(&machine, at: 300)
            #expect(
                sense(&machine, left)
                    == [.act(.endWarning(Self.intruder, sheathes: true))]
            )
            #expect(!machine.isWarning)
            #expect(machine.state == .waiting)
        }
    }

    /// A guard that looks away gives no warning and tries again at the next look. One that
    /// has no trespass line still counts its warning.
    @Test func aGuardThatLooksAwayWarnsOnceItFacesTheIntruder() {
        var machine = guardMachine()
        _ = sense(&machine, at: 300)
        _ = machine.handle(.tick(AggroWarningSettings.vanilla.warningSeconds))
        var senses = PackageSenses(actor: .zero, watched: [300, 0, 0])
        senses.facesWatched = false
        #expect(sense(&machine, senses).isEmpty)
        #expect(machine.guardWatch.warnings == 0)
        senses.facesWatched = true
        #expect(sense(&machine, senses, answer: .failed) == [.act(.warn(Self.intruder))])
        #expect(machine.state == .waiting)
        #expect(machine.guardWatch.warnings == 1)
    }

    /// The first search at a point reaches as far as the largest of the three distances,
    /// the edge included, flat and in height.
    @Test(arguments: [
        (SIMD3<Float>(900, 0, 900), true), (SIMD3<Float>(901, 0, 0), false),
        (SIMD3<Float>(0, 0, -901), false)
    ])
    func theFirstSearchRunsRoundThePoint(intruder: SIMD3<Float>, isFound: Bool) {
        var machine = guardMachine()
        let senses = PackageSenses(actor: intruder, watched: intruder)
        #expect(sense(&machine, senses).isEmpty == !isFound)
    }

    @Test func aGuardInAnotherSpaceThanItsPointFindsNobody() {
        var machine = guardMachine()
        var senses = PackageSenses(actor: .zero, watched: [300, 0, 0])
        senses.isInPlaceSpace = false
        #expect(sense(&machine, senses).isEmpty)
        senses.isInPlaceSpace = true
        #expect(sense(&machine, senses) == [.act(.threaten(Self.intruder))])
    }

    /// A whole cell has no limit, so every warning counts. The attack distance runs from
    /// the guard.
    @Test func aGuardOfACellCountsEveryWarning() {
        var machine = guardMachine(areaCell: FormID(0x800))
        #expect(sense(&machine, at: 9000) == [.act(.threaten(Self.intruder))])
        #expect(machine.guardWatch.zone == .warnOrAttack)
        let near = PackageSenses(actor: [9000, 0, 0], watched: [9050, 0, 0])
        #expect(sense(&machine, near).last == .act(.attack(Self.intruder)))
    }

    /// With a centre reference the distances run from it, and else from the guard itself.
    @Test func theDistancesOfAPointRunFromTheGuard() {
        let senses = PackageSenses(actor: [800, 0, 0], watched: [850, 0, 0])
        var point = guardMachine()
        #expect(sense(&point, senses) == [.act(.attack(Self.intruder))])
        var reference = guardMachine(isAtReference: true)
        #expect(sense(&reference, senses) == [.act(.threaten(Self.intruder))])
        #expect(reference.guardWatch.zone == .warn)
    }

    /// The first search is round the point. After that the point's cell counts as inside.
    @Test func aWarningGuardOfAPointKeepsAnIntruderInItsCell() {
        var machine = guardMachine()
        var senses = PackageSenses(actor: .zero, watched: [2000, 0, 0])
        senses.isInsideArea = true
        #expect(sense(&machine, senses).isEmpty)
        #expect(sense(&machine, at: 700) == [.act(.threaten(Self.intruder))])
        #expect(sense(&machine, senses).isEmpty)
        #expect(machine.guardWatch.zone == .warnOrAttack)
    }

    /// The guard must notice the intruder first, and warns only while it detects it.
    @Test func aGuardWarnsOnlyWhomItKnowsOf() {
        var machine = guardMachine()
        var senses = PackageSenses(actor: .zero, watched: [300, 0, 0])
        senses.awareness = .unaware
        #expect(sense(&machine, senses).isEmpty)
        senses.awareness = .noticed
        #expect(sense(&machine, senses) == [.act(.threaten(Self.intruder))])
        _ = machine.handle(.tick(AggroRadiusRule.forgetSeconds))
        #expect(sense(&machine, senses).isEmpty)
        #expect(machine.guardWatch.warnings == 0)
        _ = machine.handle(.tick(0.1))
        #expect(sense(&machine, senses) == [.act(.endWarning(Self.intruder, sheathes: true))])
    }

    @Test func aFollowerMatchesItsTargetsGait() {
        #expect(PackageProcedureMachine.followGait(distance: 50, targetGait: .sneak) == .sneak)
        #expect(PackageProcedureMachine.followGait(distance: 50, targetGait: .sprint) == .sprint)
        #expect(PackageProcedureMachine.followGait(distance: 50, targetGait: .walk) == nil)
        #expect(PackageProcedureMachine.followGait(distance: 400, targetGait: .walk) == .sprint)
    }

    @Test func aFollowerWalksAgainWhenItsTargetStartsToSprint() {
        var setup = PackageProcedureSetup(kind: .follow, center: .zero)
        setup.watched = Self.intruder
        setup.far = 100
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        let first = machine.handle(.sensed(PackageSenses(
            actor: .zero, watched: [200, 0, 0], watchedGait: .walk
        )))
        #expect(first == [.pace(nil), .move(to: [200, 0, 0])])
        let sprint = machine.handle(.sensed(PackageSenses(
            actor: .zero, watched: [200, 0, 0], watchedGait: .sprint
        )))
        #expect(sprint == [.pace(.sprint), .move(to: [200, 0, 0])])
    }

    @Test func theSituationScanNamesEachSituation() {
        let fighter = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
        let watcher = ReferenceKey.plugin(name: "skyrim.esm", objectID: 2)
        let mourner = ReferenceKey.plugin(name: "skyrim.esm", objectID: 3)
        let body = ReferenceKey.plugin(name: "skyrim.esm", objectID: 4)
        let far = ReferenceKey.plugin(name: "skyrim.esm", objectID: 5)
        let observations = [
            observe(fighter, at: 0, fighting: true), observe(watcher, at: 1000),
            observe(mourner, at: 9000), observe(body, at: 9300, dead: true),
            observe(far, at: 50000)
        ]
        let situations = PackageSituationScan.situations(
            of: [fighter, watcher, mourner, body, far], observations: observations
        ) { _, _, _ in true }
        #expect(situations == [fighter: .combat, watcher: .spectator, mourner: .observeDeadBody])
        let blind = PackageSituationScan.situations(
            of: [fighter, watcher, mourner], observations: observations
        ) { _, _, _ in false }
        #expect(blind == [fighter: .combat])
    }
}
