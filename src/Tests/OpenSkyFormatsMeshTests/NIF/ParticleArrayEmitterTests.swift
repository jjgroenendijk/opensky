// `BSPSysArrayEmitter` and the `AttachT` techniques. Rules:
// docs/skyrim/formats/art-objects.md#particle-arrays.

import Foundation
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ParticleArrayEmitterTests {
    /// Root with `AttachT`, a system with one array emitter, and an emitter object at
    /// (0, 0, 10) with two children.
    private func arrayFile(attachT: [String]) -> Data {
        var emitter = NIFParticleFixture.modifierBase(order: 1)
        emitter.append(NIFParticleFixture.emitterBase())
        emitter.appendUInt32(2) // emitter object
        var strings = NIFBlockFixture.uint32(UInt32(attachT.count))
        for entry in attachT {
            strings.append(NIFFixture.sizedString(entry))
        }
        return NIFFixture.file(
            blocks: [
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(extraDataRefs: [5]), children: [1, 2]
                )),
                .init("NiParticleSystem", NIFParticleFixture.particleSystemSSE(
                    dataRef: 3, modifierRefs: [4]
                )),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(nameIndex: 1, translation: SIMD3(0, 0, 10)),
                    children: [6, 7]
                )),
                .init("NiPSysData", NIFParticleFixture.psysData(maxParticles: 8)),
                .init("BSPSysArrayEmitter", emitter),
                .init("NiStringsExtraData", NIFBlockFixture.extraData(nameIndex: 0, strings)),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(translation: SIMD3(1, 0, 0))
                )),
                .init("NiNode", NIFFixture.niNode(
                    prefix: NIFFixture.avObjectPrefix(translation: SIMD3(0, 2, 0))
                ))
            ],
            strings: ["AttachT", "Emitter"]
        )
    }

    @Test func readsTheOwnSourcesOfAnArrayEmitter() throws {
        let file = try NIFFile(data: arrayFile(attachT: ["PArrayOnHand&ignored"]))
        let system = try #require(try file.particleSystems().first)
        guard case let .array(source) = try #require(system.emitters.first).shape else {
            Issue.record("expected an array emitter")
            return
        }
        #expect(source.emitterObjectName == "Emitter")
        #expect(source.followsTarget)
        #expect(source.segments == [
            ParticleArraySegment(parent: SIMD3(0, 0, 10), source: SIMD3(1, 0, 10)),
            ParticleArraySegment(parent: SIMD3(0, 0, 10), source: SIMD3(0, 2, 10))
        ])
        #expect(source.segments[0].point(at: 0.5) == SIMD3(0.5, 0, 10))
    }

    @Test func anArrayWithoutTheTechniqueKeepsToItsOwnSources() throws {
        let file = try NIFFile(data: arrayFile(attachT: ["NamedNode&Hand"]))
        let system = try #require(try file.particleSystems().first)
        guard case let .array(source) = try #require(system.emitters.first).shape else {
            Issue.record("expected an array emitter")
            return
        }
        #expect(!source.followsTarget)
        #expect(file.attachTechniqueEntries == ["NamedNode&Hand"])
    }

    @Test func splitsAnEntryAtItsFirstAmpersand() {
        #expect(AttachTechnique(entry: "NamedNode&Hand&X") == AttachTechnique(
            name: "NamedNode", argument: "Hand&X"
        ))
        let trailing = AttachTechnique(entry: "PArrayOnHand&")
        #expect(trailing.name == "PArrayOnHand&")
        #expect(trailing.argument == nil)
        #expect(!trailing.isNamed(AttachTechnique.particleArrayOnHand))
        #expect(AttachTechnique(entry: "parrayonhand").isNamed(AttachTechnique.particleArrayOnHand))
        #expect(!AttachTechnique(entry: " PArrayOnHand")
            .isNamed(AttachTechnique.particleArrayOnHand))
    }

    @Test func aRaceKeywordReplacesTheWholeEntry() {
        let keywords = ["Other", "AttachT_PArrayOnHand_NamedNode&Foo", "AttachT_PArrayOnHand_Late"]
        #expect(AttachTechnique.resolve(["PArrayOnHand"], raceKeywords: keywords) == [
            AttachTechnique(name: "NamedNode", argument: "Foo")
        ])
        #expect(AttachTechnique.overridden("A [b]", raceKeywords: ["AttachT_A%SPC%%LBR%b%RBR%_C"])
            == "C")
        #expect(AttachTechnique.overridden("PArrayOnHand", raceKeywords: ["AttachT_PArrayOnHandX"])
            == "PArrayOnHand")
        #expect(AttachTechnique.overridden("PArrayOnHand", raceKeywords: ["attacht_PArrayOnHand_X"])
            == "PArrayOnHand")
    }
}
