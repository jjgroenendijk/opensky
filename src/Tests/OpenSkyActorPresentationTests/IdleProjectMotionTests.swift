// A clip name is looked up in the actor's own project first: a man and a woman move
// differently in clips of one name
// (docs/skyrim/ai/path-animations.md#how-the-clip-moves-the-actor).

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import simd
import Testing

struct IdleProjectMotionTests {
    private static let folder = "meshes\\actors\\character\\"

    private static func resolver() -> IdlePlaybackResolver {
        var files = InMemoryFileSource()
        for (stem, side) in [("defaultfemale", 10), ("defaultmale", 20)] {
            files[folder + stem + ".hkx"] = Data()
            files["meshes\\animationdata\\\(stem).txt"] = Data("""
            1
            1
            Behaviors\\A.hkx
            1
            Turn
            7
            1
            0
            0
            1
            PathTweenerEnd:0.8
            """.utf8)
            files["meshes\\animationdata\\boundanims\\anims_\(stem).txt"] = Data("""
            7
            1
            1
            1 \(side) 5 0
            1
            1 0 0 0.7071068 0.7071068
            """.utf8)
        }
        return IdlePlaybackResolver(
            files: files, animatedObjects: IdleStore(plugins: []).animatedObjects
        )
    }

    @Test(arguments: [("defaultmale", 20), ("defaultfemale", 10), (nil, 10)])
    func theOwnProjectWins(project: String?, side: Float) throws {
        let resolver = Self.resolver()
        resolver.animationProject = project
        let motion = try #require(resolver.rootMotion(generator: "Turn", project: Self.folder))
        #expect(motion.offset(at: 1) == SIMD3(side, 5, 0))
        #expect(motion.tweenStart == nil)
        #expect(motion.tweenEnd == 0.8)
        #expect(motion.mirrored.offset(at: 1) == SIMD3(-side, 5, 0))
        #expect(abs(motion.mirrored.yaw(at: 1) + motion.yaw(at: 1)) < 1e-5)
        #expect(motion.mirrored.tweenEnd == 0.8)
    }
}
