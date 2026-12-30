// Walk-mode targeting and engine-owned activation events over synthetic
// streamed scenes. A nil interaction ray represents fly mode.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

private typealias Fixture = CellStreamerFixture

extension CellStreamerTests {
    @Test
    func viewRayPublishesTargetAndGenericActivationEvent() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        var targets: [InteractionTarget?] = []
        var events: [InteractionEvent] = []
        streamer.events.onInteractionTargetChanged = { targets.append($0) }
        streamer.events.onInteraction.register(.scripts) { events.append($0) }

        streamer.update(cameraPosition: Fixture.center)
        let position = Fixture.center + SIMD3<Float>(10, 0, 0)
        let interaction = Fixture.interaction(
            reference: 0x21,
            position: position,
            action: .activate,
            name: "Test Lever",
            actionLabel: "Pull"
        )
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [interaction.reference: interaction],
            staticCollision: Fixture.collision(reference: 0x21, position: position)
        )))
        let ray = Fixture.interactionRay(from: Fixture.center, to: position)
        streamer.update(cameraPosition: Fixture.center, interactionRay: ray)

        #expect(streamer.interactionTarget?.interaction == interaction)
        #expect(targets.last.flatMap(\.self)?.interaction == interaction)

        streamer.update(
            cameraPosition: Fixture.center,
            interactionRay: ray,
            activate: true
        )
        #expect(events.count == 1)
        #expect(events.first?.target.interaction == interaction)
        #expect(runner.enqueuedDoorTransitions.isEmpty)

        streamer.update(cameraPosition: Fixture.center, activate: true)
        #expect(streamer.interactionTarget == nil)
        #expect(events.count == 1)
    }

    /// docs/skyrim/world/interaction.md#picking-a-target: the pick passes over an object that
    /// Filter Activation refuses, and takes the one behind it.
    @Test
    func theRayPassesThroughAFilteredObject() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let near = Fixture.center + SIMD3<Float>(10, 0, 0)
        let far = Fixture.center + SIMD3<Float>(30, 0, 0)
        let interactions = [(UInt32(0x21), near), (0x22, far)].map {
            Fixture.interaction(reference: $0.0, position: $0.1)
        }
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: Dictionary(uniqueKeysWithValues: interactions.map { ($0.reference, $0) }),
            staticCollision: Fixture.collisionSet(shapes: [
                Fixture.collisionShape(reference: 0x21, position: near),
                Fixture.collisionShape(reference: 0x22, position: far)
            ])
        )))
        let ray = Fixture.interactionRay(from: Fixture.center, to: far)
        streamer.update(cameraPosition: Fixture.center, interactionRay: ray)
        #expect(streamer.interactionTarget?.interaction.reference == FormID(0x21))

        var asked: [FormID] = []
        streamer.activationGate.isFiltered = {
            asked.append($0)
            return $0 == FormID(0x21)
        }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ray)
        #expect(streamer.interactionTarget?.interaction.reference == FormID(0x22))
        #expect(asked.count == 2)
    }

    @Test
    func aThingUnderTheLandIsNoTarget() throws {
        #expect(try Self.targetUnderLand(height: -100) == FormID(0x21))
        #expect(try Self.targetUnderLand(height: 100) == nil)
    }

    /// What a ray straight down finds at height 0, with flat land at `height`.
    private static func targetUnderLand(height: Float) throws -> FormID? {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let position = SIMD3<Float>(Fixture.center.x, Fixture.center.y, 0)
        let door = Fixture.interaction(reference: 0x21, position: position)
        let field = try #require(TerrainHeightField(
            coordinate: Fixture.coordinate(0, 0),
            heights: Array(repeating: height, count: 33 * 33)
        ))
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [door.reference: door],
            staticCollision: Fixture.collision(reference: 0x21, position: position),
            terrainHeightField: field
        )))
        streamer.update(
            cameraPosition: Fixture.center,
            interactionRay: Fixture.interactionRay(
                from: position + SIMD3(0, 0, 150), to: position
            )
        )
        return streamer.interactionTarget?.interaction.reference
    }

    /// docs/skyrim/world/interaction.md: an inaccessible door and an object with no name refuse,
    /// while a flagged piece of furniture stays usable.
    @Test
    func anInaccessibleDoorIsNoTargetAndFlaggedFurnitureIs() {
        #expect(Self.targetReference { $0.isInaccessibleDoor = true } == nil)
        #expect(Self.targetReference { $0.isUnnamed = true } == nil)
        let chair = Self.targetReference { chair in
            var seat = FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
            seat.rules.disablesActivation = true
            chair.seats = [seat]
        }
        #expect(chair == FormID(0x21))
    }

    /// docs/skyrim/world/mount-travel.md#doors
    @Test
    func aLoadDoorHasNoPromptForARider() {
        let door = { (isRiding: Bool) in
            Self.target(isRiding: isRiding) { $0.isLoadDoor = true }?.interaction.hidesPrompt
        }
        #expect(door(false) == false)
        #expect(door(true) == true)
        #expect(Self.target(isRiding: true) { _ in }?.interaction.hidesPrompt == false)
    }

    private static func targetReference(_ edit: (inout PlacedInteraction) -> Void) -> FormID? {
        target(edit)?.interaction.reference
    }

    /// What the crosshair targets on one object that `edit` changes.
    private static func target(
        isRiding: Bool = false, _ edit: (inout PlacedInteraction) -> Void
    ) -> InteractionTarget? {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        let position = Fixture.center + SIMD3<Float>(10, 0, 0)
        var object = Fixture.interaction(
            reference: 0x21, position: position, action: .open, name: "Thing", actionLabel: "Open"
        )
        edit(&object)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [object.reference: object],
            staticCollision: Fixture.collision(reference: 0x21, position: position)
        )))
        streamer.doorState.riderFeet = isRiding ? Fixture.center : nil
        streamer.update(
            cameraPosition: Fixture.center,
            interactionRay: Fixture.interactionRay(from: Fixture.center, to: position)
        )
        return streamer.interactionTarget
    }

    @Test
    func nonInteractiveCollisionOccludesTargetBehindIt() {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)

        let blockerPosition = Fixture.center + SIMD3<Float>(10, 0, 0)
        let targetPosition = Fixture.center + SIMD3<Float>(20, 0, 0)
        let target = Fixture.interaction(
            reference: 0x32,
            position: targetPosition,
            action: .search,
            name: "Test Chest",
            actionLabel: "Search"
        )
        let collision = Fixture.collisionSet(shapes: [
            Fixture.collisionShape(reference: 0x31, position: blockerPosition),
            Fixture.collisionShape(reference: 0x32, position: targetPosition)
        ])
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: [target.reference: target],
            staticCollision: collision
        )))
        streamer.update(
            cameraPosition: Fixture.center,
            interactionRay: Fixture.interactionRay(from: Fixture.center, to: targetPosition)
        )

        #expect(streamer.interactionTarget == nil)
    }

    /// A streamer over one cell with `shapes` and `interactions`.
    private func pickStreamer(
        shapes: [StaticCollisionShape], interactions: [PlacedInteraction] = []
    ) -> CellStreamer {
        let runner = ManualCellBuildRunner()
        let streamer = Fixture.makeStreamer(runner: runner, radius: 0)
        streamer.update(cameraPosition: Fixture.center)
        runner.complete(Fixture.coordinate(0, 0), with: .success(Fixture.cellScene(
            location: .exterior(Fixture.coordinate(0, 0)),
            interactions: Dictionary(uniqueKeysWithValues: interactions.map { ($0.reference, $0) }),
            staticCollision: Fixture.collisionSet(shapes: shapes)
        )))
        return streamer
    }

    private func ahead(cast: Float = InteractionRay.defaultMaximumDistance) -> InteractionRay? {
        InteractionRay(
            origin: Fixture.center, direction: SIMD3(1, 0, 0), maximumDistance: cast,
            limit: InteractionRay.defaultMaximumDistance
        )
    }

    /// The line meets the wall, and the door stands 9 units beside the line in front of it.
    @Test
    func aDoorBesideTheLineIsPickedInFrontOfAWall() {
        var wall = Fixture.collisionShape(
            reference: 0x31, position: Fixture.center + SIMD3(30, 0, 0)
        )
        wall.layer = 1
        let position = Fixture.center + SIMD3<Float>(20, 10, 0)
        let door = Fixture.interaction(reference: 0x32, position: position)
        let streamer = pickStreamer(
            shapes: [wall, Fixture.collisionShape(reference: 0x32, position: position)],
            interactions: [door]
        )
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionRayHit?.reference == FormID(0x31))
        #expect(streamer.interactionTarget?.interaction == door)
    }

    /// The reach is checked last: a winner that is too far leaves no target.
    @Test
    func aTargetPastTheLimitIsDroppedAlsoWhenTheCastIsLonger() {
        let far = Fixture.center + SIMD3<Float>(250, 0, 0)
        let lever = Fixture.interaction(reference: 0x32, position: far, action: .activate)
        let streamer = pickStreamer(
            shapes: [Fixture.collisionShape(reference: 0x32, position: far)],
            interactions: [lever]
        )
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead(cast: 400))
        #expect(streamer.interactionRayHit?.reference == FormID(0x32))
        #expect(streamer.interactionTarget == nil)
    }

    /// An actor of an extra large race is a target up to 500 units, inside the cast.
    @Test
    func anExtraLargeActorIsPickedFromFartherAway() {
        let streamer = pickStreamer(shapes: [])
        var dragon = TalkCandidate(
            key: .generated(4), reference: FormID(0x44), base: FormID(0x45),
            feet: Fixture.center + SIMD3(250, 0, -64), name: "Dragon"
        )
        streamer.talk.candidateSource = { _ in [dragon] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead(cast: 400))
        #expect(streamer.interactionTarget == nil && streamer.talk.speaker == nil)
        dragon.isExtraLarge = true
        streamer.talk.candidateSource = { _ in [dragon] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead(cast: 400))
        #expect(streamer.interactionTarget?.interaction.action == .talk)
        #expect(streamer.talk.speaker == .generated(4))
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionTarget == nil)
    }

    /// The drawn model counts only for an actor whose body the moving sphere met.
    @Test
    func aDrawnModelWithoutABodyNearTheLineIsNotPicked() {
        let streamer = pickStreamer(shapes: [])
        var actor = TalkCandidate(
            key: .generated(4), reference: FormID(0x44), base: FormID(0x45),
            feet: Fixture.center + SIMD3(100, 0, -64), name: "Horse"
        )
        actor.drawnShapes = [.sphere(BoundingSphere(
            center: Fixture.center + SIMD3(100, 0, 0), radius: 40
        ))]
        streamer.talk.candidateSource = { _ in [actor] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionTarget?.interaction.reference == FormID(0x44))

        actor.isOffItsController = true
        actor.hitBodies = [Fixture.collisionShape(
            reference: 0x44, position: Fixture.center + SIMD3(100, 90, 0)
        )]
        streamer.talk.candidateSource = { _ in [actor] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionTarget == nil)
    }

    /// The crosshair stops at an actor with nothing to offer, and at one whose furniture
    /// refuses use, so the lever behind them stays out of reach.
    @Test
    func anActorBlocksWhatIsBehindIt() {
        let behind = Fixture.center + SIMD3<Float>(150, 0, 0)
        let lever = Fixture.interaction(reference: 0x33, position: behind, action: .activate)
        let streamer = pickStreamer(
            shapes: [Fixture.collisionShape(reference: 0x33, position: behind)],
            interactions: [lever]
        )
        var used: [FormID] = []
        streamer.events.onInteraction.register(.scripts) { event in
            used.append(event.target.interaction.reference)
        }
        var talks = 0
        streamer.talk.activations.register(.dialogue) { _ in talks += 1 }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionTarget?.interaction.reference == FormID(0x33))

        var beast = TalkCandidate(
            key: .generated(4), reference: FormID(0x44), base: FormID(0x45),
            feet: Fixture.center + SIMD3(80, 0, -64), name: "Beast"
        )
        beast.hidesPrompt = true
        streamer.talk.candidateSource = { _ in [beast] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead(), activate: true)
        #expect(streamer.interactionTarget?.interaction.reference == FormID(0x44))
        #expect(streamer.interactionTarget?.interaction.hidesPrompt == true)
        #expect(used == [FormID(0x44)], "scripts hear the use of an actor that cannot talk")
        #expect(talks == 0)

        beast.isRefused = true
        streamer.talk.candidateSource = { _ in [beast] }
        streamer.update(cameraPosition: Fixture.center, interactionRay: ahead())
        #expect(streamer.interactionTarget == nil)
    }
}
