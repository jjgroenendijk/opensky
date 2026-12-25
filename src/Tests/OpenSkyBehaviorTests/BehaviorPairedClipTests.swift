// A paired clip poses two actors: each one plays only its own tracks, found by bone name,
// and hears every annotation of the clip.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorPairedClipTests {
    private struct NamedClip: BehaviorClip {
        let duration: Float = 1
        let trackNames: [String?]
        let annotations: [HKAAnnotation]

        func samples(at _: Float) -> [HKABoneTransformSample] {
            trackNames.indices.map {
                HKABoneTransformSample(boneIndex: $0, pose: HKABonePose(
                    translation: .zero, rotation: BehaviorPoseMath.identityRotation,
                    scale: SIMD3(1, 1, 1)
                ))
            }
        }
    }

    private static let tracks: [String?] = ["PairedRoot", "2_HorsePelvis", "NPC Root [Root]", nil]

    @Test func theLeadActorTakesThePlainTracks() {
        let map = PairedTrackMap(
            trackNames: Self.tracks, prefix: "", boneNames: ["NPC Root [Root]", "NPC Pelvis"]
        )
        #expect(map.bones == [2: 0])
    }

    @Test func theOtherActorTakesItsPrefixedTracks() {
        let map = PairedTrackMap(
            trackNames: Self.tracks, prefix: "2_", boneNames: ["HorseRoot", "HorsePelvis"]
        )
        #expect(map.bones == [1: 1])
        #expect(PairedTrackMap.boneName(of: "12_Bone", prefix: "") == nil)
        #expect(PairedTrackMap.boneName(of: "Bone_2", prefix: "") == "Bone_2")
    }

    @Test func theViewRemapsSamplesAndKeepsEveryAnnotation() {
        let sound = HKAAnnotation(time: 0, text: "SoundPlay.NPCHorseMount")
        let horse = HKAAnnotation(time: 0.5, text: "2_HorseOnly")
        let clip = NamedClip(trackNames: Self.tracks, annotations: [sound, horse])
        let rider = PairedBehaviorClip(clip, map: PairedTrackMap(
            trackNames: Self.tracks, prefix: "", boneNames: ["NPC Root [Root]"]
        ))
        #expect(rider.samples(at: 0).map(\.boneIndex) == [0])
        #expect(rider.annotations == [sound, horse])
    }

    /// `NPC` and `2_` hold where each actor starts; their root tracks move from there.
    private struct TravellingClip: BehaviorClip {
        let duration: Float = 1
        let trackNames: [String?] = ["PairedRoot", "2_", "NPC", "NPC Root [Root]"]

        func samples(at time: Float) -> [HKABoneTransformSample] {
            let places: [SIMD3<Float>] = [
                .zero, SIMD3(0, 121, 0), SIMD3(-60, 0, 0), SIMD3(time * 100, 0, 0)
            ]
            return places.enumerated().map { track, place in
                HKABoneTransformSample(boneIndex: track, pose: HKABonePose(
                    translation: place, rotation: BehaviorPoseMath.identityRotation,
                    scale: SIMD3(1, 1, 1)
                ))
            }
        }
    }

    @Test func eachHalfStartsOnItsParentTrack() {
        let map = PairedTrackMap(trackNames: [], prefix: "", boneNames: [])
        let clip = TravellingClip()
        #expect(PairedBehaviorClip(clip, map: map).start.translation == SIMD3(-60, 0, 0))
        #expect(
            PairedBehaviorClip(clip, map: map, prefix: "2_").start.translation
                == SIMD3(0, 121, 0)
        )
        #expect(PairedBehaviorClip(clip, map: map, prefix: "3_").start == .identity)
    }

    /// The root track moves the drawn body, or the actor when the generator says so.
    @Test(arguments: [false, true]) func theRootTrackMovesTheBodyOrTheActor(moves: Bool) {
        var table = BehaviorObjectTable()
        let inner = table.add(
            BehaviorFixture.clipGenerator("off", animationName: "off"), at: 0x100
        )
        let root = table.add(
            BSSynchronizedClipGenerator(
                node: BehaviorFixture.nodeHeader("sync"), clipGenerator: inner,
                syncAnimPrefix: nil, syncClipIgnoreMarkPlacement: false, getToMarkTime: 0,
                markErrorThreshold: 0.1, leadCharacter: false, reorientSupportChar: true,
                applyMotionFromRoot: moves, animationBindingIndex: -1, unresolved: []
            ),
            at: 0x150
        )
        let graph = BehaviorGraphInstance(
            root: root, data: BehaviorFixture.graphData(events: ["pairedStop"]), source: table,
            skeleton: BehaviorSkeleton(
                referencePose: [.identity], boneNames: ["NPC Root [Root]"]
            ),
            clips: BehaviorClipTable(byName: ["off": TravellingClip()])
        )
        graph.update(deltaTime: 0)
        let bones = graph.update(deltaTime: 0.5).bones
        #expect(graph.synchronizedMark?.start.translation == SIMD3(-60, 0, 0))
        #expect(graph.synchronizedMark?.root.translation.x == 50)
        #expect(bones.first?.translation.x == (moves ? 0 : 50))
    }
}
