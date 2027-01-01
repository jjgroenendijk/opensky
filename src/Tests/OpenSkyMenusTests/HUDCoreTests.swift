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

    /// An actor the player can do nothing with stays the target, without words.
    @Test
    func aTargetWithoutWordsShowsNothing() {
        var interaction = Self.target().interaction
        interaction.hidesPrompt = true
        let target = InteractionTarget(
            interaction: interaction.relabelled("Open"), hitPosition: [0, 10, 0], distance: 10
        )
        #expect(HUDCore.prompt(for: target) == nil)
    }

    @Test
    func headingCountsClockwiseFromNorth() {
        #expect(HUDCore.headingDegrees(.pi / 2) == 0)
        #expect(HUDCore.headingDegrees(0) == 90)
        #expect(HUDCore.headingDegrees(-.pi / 2) == 180)
        #expect(HUDCore.headingDegrees(.pi) == 270)
    }

    @Test
    func aDisabledPromptIsHidden() {
        var settings = HUDSettings()
        settings.promptEnabled = false
        #expect(HUDCore.effectivePrompt(settings, target: Self.target()) == nil)
    }

    @Test
    func frameUpdateSendsOnlyWhatChanged() {
        let marker = HUDCompassMarker(headingDegrees: 10, kind: .enemy)
        let floating = HUDFloatingMarker(stagePoint: [1, 2], opacityPercent: 100, isDoor: false)
        var sync = HUDSyncState()
        sync.lastHeadingDegrees = 90
        #expect(HUDCore.frameUpdate(sync: sync, markers: [], floating: [], heading: 90).isEmpty)
        let moved = HUDCore.frameUpdate(
            sync: sync, markers: [marker], floating: [nil, floating], heading: 90
        )
        #expect(moved == HUDFrameUpdate(
            prompt: false, markers: true, floating: true, heading: true
        ))
        sync.markers = [marker]
        sync.floating = [nil, floating]
        let turned = HUDCore.frameUpdate(
            sync: sync, markers: [marker], floating: [nil, floating], heading: 45
        )
        #expect(turned == HUDFrameUpdate(
            prompt: false, markers: false, floating: false, heading: true
        ))
    }

    @Test
    func scaleIsClampedAndFinite() {
        #expect(HUDCore.clampedScale(5) == 2)
        #expect(HUDCore.clampedScale(0.1) == 0.5)
        #expect(HUDCore.clampedScale(.nan) == 1)
        #expect(HUDCore.clampedScale(1.25) == 1.25)
    }
}
