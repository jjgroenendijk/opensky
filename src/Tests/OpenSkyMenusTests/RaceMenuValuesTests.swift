// The race menu's choice rows: head parts with a "none" choice, hair colour,
// complexion, and war paint with its own colour row.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

struct RaceMenuValuesTests {
    private static let identity = PlayerIdentityState(
        race: FormID(0x13746), isFemale: false, name: "Prisoner"
    )
    private static let red = RaceMenuColor(formID: FormID(0x10), color: [200, 0, 0, 255])
    private static let blue = RaceMenuColor(
        formID: FormID(0x11), color: [0, 0, 200, 255], strength: 0.5
    )

    private static func model() -> RaceMenuModel {
        let options = RaceMenuOptions(
            headParts: [.facialHair: [FormID(0xB1), FormID(0xB2)], .hair: [FormID(0xA1)]],
            hairColors: [red, blue],
            tintMasks: [
                RaceMenuTintMask(index: 30, type: RaceMenuModel.paintType, colors: [red, blue]),
                RaceMenuTintMask(index: 31, type: RaceMenuModel.paintType, colors: [red])
            ],
            complexions: [FormID(0xC1), FormID(0xC2)]
        )
        return RaceMenuModel(identity: identity, races: [], limited: false, options: options)
    }

    @Test func theMorphCountSettingsNarrowTheTypeRanges() {
        var model = Self.model()
        #expect(model.range(.part(2))?.bounds == 0 ... 28, "the TRI holds fewer than 38")
        model.morphCounts.eye = 10
        model.morphCounts.nose = 0
        #expect(model.range(.part(2))?.bounds == 0 ... 9)
        #expect(model.range(.part(0))?.bounds == 0 ... 0)
        model.options.partTypes = [2: 5, 3: 37]
        #expect(model.range(.part(2))?.bounds == 0 ... 5, "the race's own TRI holds 5")
        #expect(model.range(.part(3))?.bounds == 0 ... 30, "iLipMorphCount stops at 30")
    }

    @Test func anOptionalPartCountsNoneAsZero() {
        var model = Self.model()
        #expect(model.range(.headPart(.facialHair))?.bounds == 0 ... 2)
        #expect(model.range(.headPart(.hair))?.bounds == 0 ... 0, "hair has no none choice")
        model.set(.headPart(.facialHair), to: 2)
        #expect(model.identity.face.headParts == [FormID(0xB2)])
        model.step(.headPart(.facialHair), by: -1)
        #expect(model.identity.face.headParts == [FormID(0xB1)], "the old beard is replaced")
        model.set(.headPart(.facialHair), to: 0)
        #expect(model.identity.face.headParts.isEmpty)
    }

    @Test func hairColourAndComplexionPickFromTheRace() {
        var model = Self.model()
        model.set(.hairColor, to: 1)
        #expect(model.identity.face.hairColor == FormID(0x11))
        model.set(.complexion, to: 2)
        #expect(model.identity.face.faceTexture == FormID(0xC2))
        #expect(model.position(.complexion) == 2)
        model.set(.complexion, to: 0)
        #expect(model.identity.face.faceTexture == nil)
    }

    @Test func warPaintPicksAMaskThenItsColour() {
        var model = Self.model()
        let paint = RaceMenuModel.paintType
        #expect(model.position(.tintMask(paint)) == 0, "no paint at first")
        model.set(.tintMask(paint), to: 1)
        #expect(model.identity.face.tints.map(\.maskIndex) == [30])
        model.set(.tintColor(paint), to: 1)
        #expect(model.identity.face.tints.first?.color == Self.blue.color)
        #expect(model.identity.face.tints.first?.strength == 0.5)
        model.set(.tintMask(paint), to: 2)
        #expect(model.identity.face.tints.map(\.maskIndex) == [31], "one paint at a time")
        model.set(.tintMask(paint), to: 0)
        #expect(model.identity.face.tints.isEmpty)
    }

    /// The full menu resets the tint list to the race and sex defaults when it opens;
    /// the limited menu keeps the player's own list.
    @Test func openingResetsTheTintsToTheRaceDefaults() {
        let tone = RaceMenuColor(formID: FormID(0x20), color: [198, 176, 168, 0], strength: 1)
        let unused = RaceMenuColor(formID: FormID(0x22), color: [1, 2, 3, 0], strength: 0)
        let options = RaceMenuOptions(tintMasks: [
            RaceMenuTintMask(
                index: 1, type: RaceMenuModel.skinToneType, colors: [tone], defaultColor: tone
            ),
            RaceMenuTintMask(index: 2, type: 7, colors: [unused], defaultColor: unused),
            RaceMenuTintMask(index: 3, type: 7, colors: [Self.red])
        ])
        var identity = Self.identity
        identity.face.headParts = [FormID(0xA1)]
        identity.face.tints = [PlayerTintLayer(maskIndex: 3, color: [90, 60, 40, 255], strength: 1)]
        let full = RaceMenuModel(identity: identity, races: [], limited: false, options: options)
        #expect(full.identity.face.tints == [
            PlayerTintLayer(maskIndex: 1, color: [198, 176, 168, 0], strength: 1)
        ])
        #expect(full.identity.face.headParts == [FormID(0xA1)])
        let limited = RaceMenuModel(identity: identity, races: [], limited: true, options: options)
        #expect(limited.identity.face.tints.contains(identity.face.tints[0]))
    }

    /// The menu opens on the race defaults, not on a preset's tints. The skin layer takes
    /// the mask's `TIND` colour at its strength, so it is not white, and the body tone
    /// follows it.
    @Test func aPresetWithoutSkinToneTakesTheRaceDefault() {
        let grey = RaceMenuColor(formID: FormID(0x21), color: [235, 235, 235, 0], strength: 0.79)
        let skin = RaceMenuTintMask(
            index: 4, type: RaceMenuModel.skinToneType, colors: [Self.red, grey],
            defaultColor: grey
        )
        let lips = PlayerTintLayer(maskIndex: 9, color: [80, 9, 1, 0], strength: 0.5)
        let preset = RacePreset(name: "Khajiit", face: PlayerFace(tints: [lips]))
        let model = RaceMenuModel(
            identity: Self.identity, races: [], limited: false,
            options: RaceMenuOptions(presets: [preset], tintMasks: [skin])
        )
        let layer = PlayerTintLayer(maskIndex: 4, color: [235, 235, 235, 0], strength: 0.79)
        #expect(model.identity.face.tints == [layer])
        #expect(model.position(.tintColor(RaceMenuModel.skinToneType)) == 1)
        #expect(model.bodyToneLine == "Body tone: rgb 212 212 212")
    }
}
