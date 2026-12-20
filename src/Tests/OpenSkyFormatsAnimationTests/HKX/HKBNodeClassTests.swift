// Three cases per behavior node class, from one table: a zeroed object decodes
// with only `noFixup` misses; a truncated one records misses without a trap;
// a bad pointer at 0x10 records `sectionMissing`. The declared sizes match
// docs/skyrim/formats/hkx-behavior-nodes.md.

import Foundation
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

/// One registry class and the Havok size of its instances.
struct HKBClassCase: CustomStringConvertible, Sendable {
    let name: String
    let size: Int

    var description: String {
        name
    }
}

@Suite(.tags(.parser))
struct HKBNodeClassTests {
    /// Every class the registry decodes, with its declared Havok instance size.
    /// Order matches HKBClassRegistry's table.
    static let classes: [HKBClassCase] = [
        HKBClassCase(name: "hkbVariableBindingSet", size: 40),
        HKBClassCase(name: "hkbBoneWeightArray", size: 64),
        HKBClassCase(name: "hkbBoneIndexArray", size: 64),
        HKBClassCase(name: "hkbStringEventPayload", size: 24),
        HKBClassCase(name: "hkbStateMachine", size: 264),
        HKBClassCase(name: "hkbStateMachineStateInfo", size: 120),
        HKBClassCase(name: "hkbStateMachineTransitionInfoArray", size: 32),
        HKBClassCase(name: "hkbStateMachineEventPropertyArray", size: 32),
        HKBClassCase(name: "hkbClipGenerator", size: 272),
        HKBClassCase(name: "hkbClipTriggerArray", size: 32),
        HKBClassCase(name: "hkbBlenderGenerator", size: 160),
        HKBClassCase(name: "hkbBlenderGeneratorChild", size: 80),
        HKBClassCase(name: "hkbPoseMatchingGenerator", size: 240),
        HKBClassCase(name: "hkbManualSelectorGenerator", size: 96),
        HKBClassCase(name: "hkbModifierGenerator", size: 88),
        HKBClassCase(name: "hkbBehaviorReferenceGenerator", size: 88),
        HKBClassCase(name: "hkbBlendingTransitionEffect", size: 144),
        HKBClassCase(name: "hkbExpressionCondition", size: 32),
        HKBClassCase(name: "hkbStringCondition", size: 24),
        HKBClassCase(name: "hkbExpressionDataArray", size: 32),
        HKBClassCase(name: "hkbEventRangeDataArray", size: 32),
        HKBClassCase(name: "hkbModifierList", size: 96),
        HKBClassCase(name: "hkbEventDrivenModifier", size: 104),
        HKBClassCase(name: "hkbEvaluateExpressionModifier", size: 112),
        HKBClassCase(name: "hkbEventsFromRangeModifier", size: 112),
        HKBClassCase(name: "hkbTimerModifier", size: 112),
        HKBClassCase(name: "hkbDampingModifier", size: 192),
        HKBClassCase(name: "hkbTwistModifier", size: 144),
        HKBClassCase(name: "hkbRotateCharacterModifier", size: 128),
        HKBClassCase(name: "hkbKeyframeBonesModifier", size: 104),
        HKBClassCase(name: "hkbGetUpModifier", size: 128),
        HKBClassCase(name: "hkbFootIkControlsModifier", size: 176),
        HKBClassCase(name: "hkbPoweredRagdollControlsModifier", size: 144),
        HKBClassCase(name: "hkbRigidBodyRagdollControlsModifier", size: 160),
        HKBClassCase(name: "hkbFootIkModifier", size: 256),
        HKBClassCase(name: "hkbTransformVectorModifier", size: 160),
        HKBClassCase(name: "hkbReferencePoseGenerator", size: 80),
        HKBClassCase(name: "BSSynchronizedClipGenerator", size: 304),
        HKBClassCase(name: "BSiStateTaggingGenerator", size: 96),
        HKBClassCase(name: "BSBoneSwitchGenerator", size: 112),
        HKBClassCase(name: "BSBoneSwitchGeneratorBoneData", size: 64),
        HKBClassCase(name: "BSCyclicBlendTransitionGenerator", size: 176),
        HKBClassCase(name: "BSOffsetAnimationGenerator", size: 176),
        HKBClassCase(name: "BSIsActiveModifier", size: 96),
        HKBClassCase(name: "BSEventEveryNEventsModifier", size: 128),
        HKBClassCase(name: "BSEventOnDeactivateModifier", size: 96),
        HKBClassCase(name: "BSEventOnFalseToTrueModifier", size: 160),
        HKBClassCase(name: "BSInterpValueModifier", size: 104),
        HKBClassCase(name: "BSModifyOnceModifier", size: 112),
        HKBClassCase(name: "BSSpeedSamplerModifier", size: 96),
        HKBClassCase(name: "BSRagdollContactListenerModifier", size: 136),
        HKBClassCase(name: "BSDirectAtModifier", size: 224),
        HKBClassCase(name: "BSLookAtModifier", size: 224),
        HKBClassCase(name: "BSTimerModifier", size: 112),
        HKBClassCase(name: "BSDecomposeVectorModifier", size: 112),
        HKBClassCase(name: "BSGetTimeStepModifier", size: 96),
        HKBClassCase(name: "BSIStateManagerModifier", size: 128),
        HKBClassCase(name: "BSTweenerModifier", size: 208),
        HKBClassCase(name: "BSPassByTargetTriggerModifier", size: 160),
        HKBClassCase(name: "BSLimbIKModifier", size: 128)
    ]

    /// Classes beside the behaviour nodes. Their first member need not be a pointer,
    /// so the dangling-pointer case skips them.
    static let helperClasses: [HKBClassCase] = [
        HKBClassCase(name: "BGSGamebryoSequenceGenerator", size: 112),
        HKBClassCase(name: "hkbMirroredSkeletonInfo", size: 48),
        HKBClassCase(name: "hkbFootIkDriverInfo", size: 80),
        HKBClassCase(name: "hkaRagdollInstance", size: 80),
        HKBClassCase(name: "hkaSkeletonMapper", size: 144),
        HKBClassCase(name: "hkpPhysicsData", size: 40),
        HKBClassCase(name: "hkpPhysicsSystem", size: 104),
        HKBClassCase(name: "hkpRigidBody", size: 720),
        HKBClassCase(name: "hkpConstraintInstance", size: 112),
        HKBClassCase(name: "hkpRagdollConstraintData", size: 384),
        HKBClassCase(name: "hkpLimitedHingeConstraintData", size: 272),
        HKBClassCase(name: "hkpPositionConstraintMotor", size: 48),
        HKBClassCase(name: "hkpShapeInfo", size: 128),
        HKBClassCase(name: "hkpCapsuleShape", size: 80),
        HKBClassCase(name: "hkpBoxShape", size: 64),
        HKBClassCase(name: "hkpConvexTranslateShape", size: 80),
        HKBClassCase(name: "hkpConvexTransformShape", size: 128),
        HKBClassCase(name: "hkpConvexVerticesShape", size: 144),
        HKBClassCase(name: "hkpConvexVerticesConnectivity", size: 48),
        HKBClassCase(name: "hkpListShape", size: 144),
        HKBClassCase(name: "hkpMoppBvTreeShape", size: 112),
        HKBClassCase(name: "hkpMoppCode", size: 64),
        HKBClassCase(name: "hkMemoryResourceContainer", size: 64),
        HKBClassCase(name: "hkMemoryResourceHandle", size: 48),
        HKBClassCase(name: "hkaDefaultAnimatedReferenceFrame", size: 80),
        HKBClassCase(name: "hkaInterleavedUncompressedAnimation", size: 88),
        HKBClassCase(name: "hkaAnnotationTrack", size: 24)
    ]

    /// Bytes left in the section for the truncated case; every class in the set
    /// declares its first serialized member at 0x10 or later, so 16 bytes puts
    /// all of them out of bounds while still leaving the object addressable.
    private static let truncatedPayloadSize = 16

    /// The table and the registry describe the same set, so neither can grow
    /// without the other.
    @Test
    func tableMatchesTheRegistry() {
        let tabled = Set((Self.classes + Self.helperClasses).map(\.name))
        let registered = Set(HKBClassRegistry.decoders.keys)
        let difference = "table minus registry: \(tabled.subtracting(registered)); "
            + "registry minus table: \(registered.subtracting(tabled))"
        #expect(tabled == registered, "\(difference)")
    }

    @Test(arguments: HKBNodeClassTests.classes + HKBNodeClassTests.helperClasses)
    func decodesAZeroFilledObject(_ entry: HKBClassCase) throws {
        var fixture = HKBNodeFixture(payloadSize: entry.size)
        let target = fixture.addObject(entry.name, at: 0)
        let graph = try fixture.buildGraph()
        let decoder = try #require(HKBClassRegistry.decoder(for: entry.name))
        let object = try #require(decoder(target, graph), "\(entry.name) did not decode")

        #expect(object.className == entry.name)
        let misreads = object.unresolved.filter { $0.miss != .noFixup }
        let detail = "\(entry.name) read past its \(entry.size) bytes: "
            + "\(misreads.map { "\($0.field) \($0.miss.rawValue)" })"
        #expect(misreads.isEmpty, "\(detail)")
        // A zero-filled object has no pointers patched, so nothing is reachable
        // from it; the summary must still be produced rather than trap.
        #expect(object.references.isEmpty)
        #expect(!object.summary.isEmpty)
    }

    @Test(arguments: HKBNodeClassTests.classes + HKBNodeClassTests.helperClasses)
    func toleratesATruncatedObject(_ entry: HKBClassCase) throws {
        var fixture = HKBNodeFixture(payloadSize: entry.size)
        let target = fixture.addObject(entry.name, at: 0)
        fixture.truncatePayload(to: Self.truncatedPayloadSize)
        let graph = try fixture.buildGraph()
        let decoder = try #require(HKBClassRegistry.decoder(for: entry.name))
        let object = try #require(
            decoder(target, graph), "\(entry.name) lost its object entirely"
        )

        let outOfBounds = object.unresolved.filter { $0.miss == .outOfBounds }
        let detail = "\(entry.name) reported no out-of-bounds member despite only "
            + "\(Self.truncatedPayloadSize) bytes of object data"
        #expect(!outOfBounds.isEmpty, "\(detail)")
    }

    @Test(arguments: HKBNodeClassTests.classes)
    func recordsAnUnresolvablePointer(_ entry: HKBClassCase) throws {
        // 0x20 covers the smallest classes so the array-size word at 0x18 fits.
        var fixture = HKBNodeFixture(payloadSize: max(entry.size, 0x20))
        let target = fixture.addObject(entry.name, at: 0)
        // Every class in the set holds a pointer, an hkStringPtr, or an hkArray
        // at 0x10. A non-empty count makes the array cases follow the pointer;
        // for the pointer and string cases 0x18 is ignored padding.
        fixture.setInt32(1, at: 0x18)
        fixture.setDanglingPointer(at: 0x10)
        let graph = try fixture.buildGraph()
        let decoder = try #require(HKBClassRegistry.decoder(for: entry.name))
        let object = try #require(decoder(target, graph))

        let detail = "\(entry.name) did not report the dangling pointer at 0x10: "
            + "\(object.unresolved.map { "\($0.field) \($0.miss.rawValue)" })"
        #expect(object.unresolved.contains { $0.miss == .sectionMissing }, "\(detail)")
    }
}
