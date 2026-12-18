// The parse of `animation --bone` and `nif --physics`, which tools/probe.sh runs.

import OpenSkyCLIArguments
import Testing

extension CommandLineTests {
    @Test func animationTakesABoneWithItsSkeleton() throws {
        let probe = try command(
            ["animation", "clip.hkx", "--bone", "Camera1st [Cam1]", "--skeleton", "skeleton.hkx"],
            as: AnimationArguments.self
        )
        #expect(probe.bone == "Camera1st [Cam1]")
        #expect(probe.skeleton == "skeleton.hkx")
        #expect(
            exitCode(["animation", "clip.hkx", "--bone", "Camera1st"])
                == OpenSkyCommandLine.usageExitCode
        )
        #expect(
            exitCode(["animation", "clip.hkx", "--skeleton", "skeleton.hkx"])
                == OpenSkyCommandLine.usageExitCode
        )
    }

    @Test func nifTakesThePhysicsFlag() throws {
        let probe = try command(["nif", "cart.nif", "--physics"], as: NIFArguments.self)
        #expect(probe.physics)
        #expect(try !command(["nif", "cart.nif"], as: NIFArguments.self).physics)
    }
}
