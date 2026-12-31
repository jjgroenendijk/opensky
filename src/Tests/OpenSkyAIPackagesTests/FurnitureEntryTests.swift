// The way onto a seat: the entry point, the slide from where an NPC stands, and what happens
// without motion data (docs/skyrim/world/furniture.md#arriving-at-the-seat).

@testable import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct FurnitureEntryTests {
    private static let chair = ReferenceKey.plugin(name: "seat.esm", objectID: 10)
    private static let farmer = ReferenceKey.plugin(name: "seat.esm", objectID: 2)
    /// The left clip of a chair: 52.09 forward and a quarter turn to the left.
    private static let leftClip = PathClipFixture.track(
        travel: SIMD2(0, 52.09), turn: .pi / 2, seconds: 1.77
    )
    private static let seat = FurnitureSeat(
        position: [0, 0, 34], heading: 0, animationType: 1, keyword: nil, entryPoints: 13,
        root: .zero
    )
    private static let left = FurnitureEntry(side: 8, onto: seat, by: leftClip)

    private let world: FakeFurnitureWorld
    private let furniture: FurnitureCoordinator

    init() {
        world = FakeFurnitureWorld()
        world.seats[Self.chair] = [Self.seat]
        world.entry = .chosen(Self.left)
        world.changing = [Self.farmer: .readyToSit, .player: .readyToSit]
        furniture = FurnitureCoordinator(world: world)
    }

    /// The page's example for `CommonChair01`.
    @Test func theEntryPointIsTheSeatRunBackThroughTheClip() {
        #expect(simd_distance(Self.left.pose.root, [-52.09, 0, 0]) < 0.01)
        #expect(abs(Self.left.pose.heading - .pi / 2) < 0.001)
        let front = FurnitureEntry(
            side: 1, onto: Self.seat, by: PathClipFixture.track(travel: SIMD2(0, -63.51), turn: 0)
        )
        #expect(simd_distance(front.pose.root, [0, 63.51, 0]) < 0.01)
        let large = ClipTrack(Self.leftClip.motion, scale: 2)
        #expect(simd_distance(
            FurnitureEntry(side: 8, onto: Self.seat, by: large).pose.root, [-104.18, 0, 0]
        ) < 0.01)
        let still = FurnitureEntry(side: 0, onto: Self.seat, by: nil)
        #expect(still.pose == Self.seat.seatedPose && !still.hasMotion)
    }

    /// The page's example: an NPC 40 units to the side slides there during the clip.
    @Test func anNPCSlidesOntoTheSeatFromWhereItStands() throws {
        world.poses[Self.farmer] = FurniturePose(root: [-52.09, -40, 0], heading: .pi / 2 + 0.1)
        let occupancy = try furniture.use(Self.chair, by: Self.farmer).get()
        #expect(occupancy.entry == 8)
        #expect(world.moved[Self.farmer] == nil, "an NPC is not put on the entry point")
        furniture.advance()
        #expect(world.moved[Self.farmer]?.root == [-52.09, -40, 0], "its clip still loads")

        for (time, slid) in [(0, 0), (0.42, 6.3), (0.83, 19.8), (1.67, 40)] as [(Float, Float)] {
            world.motions[Self.farmer] = FurnitureMotionSample(Self.leftClip, elapsed: time)
            furniture.advance()
            let pose = try #require(world.moved[Self.farmer])
            // The start heading turns the clip's travel by 0.1 to the right of +x.
            let along = 52.09 * time / 1.77
            let share = slid / 40
            let expected = SIMD3<Float>(
                -52.09 + along * cos(0.1) + share * 52.09 * (1 - cos(0.1)),
                -40 - along * sin(0.1) + share * (40 + 52.09 * sin(0.1)), 0
            )
            #expect(simd_distance(pose.root, expected) < 0.3, "\(time) s: \(pose)")
        }
        world.motions[Self.farmer] = FurnitureMotionSample(Self.leftClip, elapsed: 1.77)
        furniture.advance()
        let seated = try #require(world.moved[Self.farmer])
        #expect(simd_distance(seated.root, .zero) < 0.01)
        #expect(abs(remainder(seated.heading, 2 * .pi)) < 0.001)

        // The loop clip of the seat starts no new slide.
        world.motions[Self.farmer] = FurnitureMotionSample(
            PathClipFixture.track(seconds: 5), elapsed: 0
        )
        furniture.advance()
        #expect(world.moved[Self.farmer] == Self.seat.seatedPose)
    }

    @Test func thePlayerIsPutOnTheEntryPoint() throws {
        world.positions[.player] = [-90, 0, 0]
        world.poses[.player] = FurniturePose(root: [-90, 0, 0], heading: 0)
        _ = try furniture.use(Self.chair, by: .player).get()
        #expect(world.moved[.player] == Self.left.pose)
        furniture.advance()
        #expect(world.moved[.player] == Self.left.pose, "until the clip plays")
    }

    @Test func anEntryWithoutMotionPutsTheActorOnTheSeat() throws {
        world.poses[Self.farmer] = FurniturePose(root: [30, 0, 0], heading: 0)
        world.entry = .chosen(FurnitureEntry(side: 4, onto: Self.seat, by: nil))
        #expect(try furniture.use(Self.chair, by: Self.farmer).get().entry == 4)
        #expect(world.moved[Self.farmer] == Self.seat.seatedPose)
    }

    @Test func theEntryWaitsForTheMotionOfItsClip() throws {
        world.entry = .loading
        _ = try furniture.use(Self.chair, by: Self.farmer).get()
        furniture.advance()
        #expect(world.seated.isEmpty && world.moved.isEmpty)
        world.entry = .chosen(Self.left)
        furniture.advance()
        #expect(world.seated[Self.farmer]?.entry == 8)
    }

    @Test func aStandUpBeforeTheEntryLeavesTheActorWhereItIs() throws {
        world.entry = .loading
        _ = try furniture.use(Self.chair, by: Self.farmer).get()
        #expect(furniture.stand(Self.farmer))
        #expect(world.exitIdles.isEmpty && !furniture.isLeavingSeat(Self.farmer))

        world.entry = .chosen(Self.left)
        let start = FurniturePose(root: [-60, 10, 0], heading: 1)
        world.poses[Self.farmer] = start
        _ = try furniture.use(Self.chair, by: Self.farmer).get()
        #expect(furniture.stand(Self.farmer))
        #expect(world.stoodAt[Self.farmer] == start.root, "its clip never began")
    }

    /// The entry of the walk counts, not the one that would be chosen on arrival.
    @Test func thePlannedEntryIsTaken() throws {
        let seat = try #require(furniture.reserve(in: Self.chair, for: Self.farmer, animation: 1))
        furniture.planEntry(Self.left, into: seat, for: Self.farmer)
        world.entry = .chosen(FurnitureEntry(side: 4, onto: Self.seat, by: nil))
        #expect(furniture.sit(Self.farmer, in: seat)?.entry == 8)
    }
}
