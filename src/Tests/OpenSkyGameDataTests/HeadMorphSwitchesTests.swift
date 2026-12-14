// The head morph switches, with each morph kind. No game assets.

import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

struct HeadMorphSwitchesTests {
    /// Both INI switches are on by default; an expression morph always applies.
    @Test func eachSwitchGatesItsOwnKind() {
        #expect(HeadMorphSwitches.vanilla.applies(.race))
        #expect(HeadMorphSwitches.vanilla.applies(.chargen))
        let off = HeadMorphSwitches(raceMorphs: false, chargenMorphs: false)
        #expect(!off.applies(.race))
        #expect(!off.applies(.chargen))
        #expect(off.applies(.expression))
    }
}
