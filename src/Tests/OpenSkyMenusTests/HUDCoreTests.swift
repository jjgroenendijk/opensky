// The HUD's pure rules: prompt text, compass values, frame refresh, and scale.

@testable import OpenSkyFormatsESM
@testable import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyWorldInterface
import simd
import Testing

struct HUDCoreTests {
    static func target(reference: UInt32 = 1, position: SIMD3<Float> = [0, 10, 0])
        -> InteractionTarget
    {
        let interaction = PlacedInteraction(
            reference: FormID(reference),
            base: FormID(2),
            position: position,
            name: "Test Door",
            action: .open,
            actionLabel: "Open",
            sounds: nil
        )
        return InteractionTarget(interaction: interaction, hitPosition: position, distance: 10)
    }

    @Test
    func promptPutsTheVerbAboveTheName() {
        #expect(HUDCore.prompt(for: Self.target()) == "Open\nTest Door")
        #expect(HUDCore.prompt(for: nil) == nil)
    }

    private static func prompt(_ change: (inout PlacedInteraction) -> Void) -> String? {
        var interaction = target().interaction
        change(&interaction)
        return HUDCore.prompt(for: InteractionTarget(
            interaction: interaction, hitPosition: .zero, distance: 1
        ))
    }

    @Test
    func theThirdLineStartsWithTheDiamond() {
        #expect(Self.prompt { $0.promptDetail = "Adept" }
            == "Open\nTest Door\n\(HUDCore.diamond)Adept")
        #expect(Self.prompt { $0 = $0.relabelled("") } == "Test Door")
        #expect(Self.prompt { $0.isAutomaticDoor = true } == "Open Test Door")
    }

    /// A perk's label stands alone, also where the target itself has no words. A fight with
    /// the player hides every text.
    @Test
    func aFixedTextReplacesThePromptAndAFightHidesIt() {
        #expect(Self.prompt { $0.fixedPrompt = "Feed" } == "Feed")
        #expect(Self.prompt {
            $0.fixedPrompt = "Feed"
            $0.hidesPrompt = true
        } == "Feed")
        #expect(Self.prompt {
            $0.fixedPrompt = "Feed"
            $0.fightsPlayer = true
        } == nil)
    }

    /// An actor the player can do nothing with stays the target, without words or a marker.
    @Test
    func aTargetWithoutWordsShowsNothing() {
        var interaction = Self.target().interaction
        interaction.hidesPrompt = true
        let target = InteractionTarget(
            interaction: interaction.relabelled("Open"), hitPosition: [0, 10, 0], distance: 10
        )
        #expect(HUDCore.prompt(for: target) == nil)
        #expect(HUDCore.markers(for: target, cameraPosition: .zero).isEmpty)
    }

    @Test
    func headingCountsClockwiseFromNorth() {
        #expect(HUDCore.headingDegrees(.pi / 2) == 0)
        #expect(HUDCore.headingDegrees(0) == 90)
        #expect(HUDCore.headingDegrees(-.pi / 2) == 180)
        #expect(HUDCore.headingDegrees(.pi) == 270)
    }

    @Test
    func markerPointsFromCameraToTarget() throws {
        let marker = try #require(HUDCore.markers(for: Self.target(), cameraPosition: .zero).first)
        // North may round to just under 360 rather than to 0.
        #expect(min(marker.headingDegrees, 360 - marker.headingDegrees) < 0.001)
        #expect(marker.kind == .location)
    }

    /// Quest targets follow the location marker, each pointing from the camera.
    @Test
    func questTargetsBecomeQuestMarkers() {
        let markers = HUDCore.markers(
            for: nil, questTargets: [Self.quest([100, 0, 0]), Self.quest([0, 0, 50])],
            cameraPosition: .zero
        )
        #expect(markers.map(\.kind) == [.quest])
        #expect(markers.first?.headingDegrees == 90)
    }

    /// A route through a door puts the quest door marker on the door.
    @Test
    func aDoorRouteShowsTheQuestDoorMarker() {
        let door = QuestCompassTarget(position: [0, 100, 0], isDoor: true)
        let markers = HUDCore.markers(for: nil, questTargets: [door], cameraPosition: .zero)
        #expect(markers.map(\.kind) == [.questDoor])
    }

    @Test
    func atMostSixteenQuestTargetsAreDrawn() {
        let targets = (1 ... 20).map { Self.quest([Float($0), 1, 0]) }
        let markers = HUDCore.markers(for: nil, questTargets: targets, cameraPosition: .zero)
        #expect(markers.count == HUDCore.maximumQuestTargets)
    }

    @Test
    func atMostFortyEightMarkersAreDrawn() {
        let places = (1 ... 60).map {
            CompassLocation(position: [Float($0), 1, 0], isKnown: true, opacityPercent: 100)
        }
        let markers = HUDCore.markers(for: nil, locations: places, cameraPosition: .zero)
        #expect(markers.count == HUDCore.maximumCompassMarkers)
    }

    private static func quest(_ position: SIMD3<Float>) -> QuestCompassTarget {
        QuestCompassTarget(position: position)
    }

    @Test
    func thePlayersOwnMarkerComesLast() {
        let markers = HUDCore.markers(
            for: nil, questTargets: [Self.quest([100, 0, 0])], playerSet: [0, -100, 0],
            cameraPosition: .zero
        )
        #expect(markers.map(\.kind) == [.quest, .playerSet])
        #expect(markers.last?.headingDegrees == 180)
    }

    @Test
    func markerIsDroppedWhenCameraStandsOnTarget() {
        let target = Self.target(position: [5, 5, 100])
        #expect(HUDCore.markers(for: target, cameraPosition: [5, 5, 0]).isEmpty)
    }

    @Test
    func disabledSettingsHidePromptAndMarkers() {
        var settings = HUDSettings()
        settings.promptEnabled = false
        settings.markersEnabled = false
        #expect(HUDCore.effectivePrompt(settings, target: Self.target()) == nil)
        #expect(HUDCore.effectiveMarkers(settings, target: Self.target(), cameraPosition: .zero)
            .isEmpty)
    }

    @Test
    func frameUpdateSendsOnlyWhatChanged() {
        var sync = HUDSyncState()
        sync.lastCameraPosition = .zero
        sync.lastHeadingDegrees = 90
        let idle = HUDCore.frameUpdate(
            sync: sync, hasTarget: true, cameraPosition: .zero, heading: 90
        )
        #expect(idle.isEmpty)

        let moved = HUDCore.frameUpdate(
            sync: sync, hasTarget: true, cameraPosition: [1, 0, 0], heading: 90
        )
        #expect(moved == HUDFrameUpdate(prompt: false, markers: true, heading: false))

        let movedWithoutTarget = HUDCore.frameUpdate(
            sync: sync, hasTarget: false, cameraPosition: [1, 0, 0], heading: 45
        )
        #expect(movedWithoutTarget == HUDFrameUpdate(prompt: false, markers: false, heading: true))
    }

    @Test
    func scaleIsClampedAndFinite() {
        #expect(HUDCore.clampedScale(5) == 2)
        #expect(HUDCore.clampedScale(0.1) == 0.5)
        #expect(HUDCore.clampedScale(.nan) == 1)
        #expect(HUDCore.clampedScale(1.25) == 1.25)
    }
}
