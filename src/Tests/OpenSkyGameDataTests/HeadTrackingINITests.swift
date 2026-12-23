// The INI section `[HeadTracking]` (docs/skyrim/animation/head-tracking.md).

import Foundation
@testable import OpenSkyGameData
import Testing

struct HeadTrackingINITests {
    private func settings(_ text: String) -> HeadTrackingINI {
        HeadTrackingINI(ini: INISettings(sources: [INISettingsSource(
            name: "Skyrim.ini", file: INIFile(data: Data(text.utf8))
        )]))
    }

    @Test func aMissingSectionKeepsTheDefaults() {
        #expect(settings("[Display]\nx=1") == HeadTrackingINI())
    }

    @Test func theSectionSetsEachValue() {
        let read = settings("""
        [HeadTracking]
        bDisableHeadTracking=1
        iUpdateActorsPerFrame=3
        fUpdateDelaySecondsMin=2
        fUpdateDelaySecondsMax=1
        fPathLookAtPointTime=4
        fMinPathLookAtPointDist=64
        fMaxPathLookAtPointDist=256
        """)
        #expect(read.isDisabled)
        #expect(read.checksPerFrame == 3)
        #expect(read.checkMinimum == 2)
        #expect(read.checkMaximum == 2, "the largest time is never below the smallest")
        #expect(read.pathLookSeconds == 4)
        #expect(read.pathLookMinimum == 64 && read.pathLookMaximum == 256)
    }

    @Test func aHugeCountIsHeldToWhatTheGameCanStore() {
        let read = settings("[HeadTracking]\niUpdateActorsPerFrame=1e20")
        #expect(read.checksPerFrame >= Int(Int32.max))
    }

    @Test func theSocialPassTakesItsChecksFromTheINI() {
        var ini = HeadTrackingINI()
        ini.checksPerFrame = 3
        ini.checkMinimum = 2
        ini.checkMaximum = 4
        let social = SocialSettings.documentedDefaults.applying(ini)
        #expect(social.lookChecksPerPass == 3)
        #expect(social.lookCheckMin == 2 && social.lookCheckMax == 4)
    }
}
