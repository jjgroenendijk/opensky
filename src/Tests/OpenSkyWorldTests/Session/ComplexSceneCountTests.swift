// The complex scene count (docs/skyrim/formats/body-parts.md#blood-around-a-hit).

import OpenSkyWorld
import Testing

struct ComplexSceneCountTests {
    @Test func aCommandChangesOneFrameAndTheCountHasNoLowerLimit() {
        var count = ComplexSceneCount()
        #expect(!count.isComplex)
        count.command(0)
        #expect(!count.isComplex, "the next frame counts the change")
        count.startFrame(objects: 0)
        #expect(count.value == -1)
        #expect(count.isComplex)
        count.startFrame(objects: 0)
        #expect(!count.isComplex)
        count.command(1)
        count.command(7)
        count.startFrame(objects: 1)
        #expect(count.value == 3)
        count.command(0)
        count.startFrame(objects: 1)
        #expect(!count.isComplex)
    }
}
