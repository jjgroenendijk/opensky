// Havok class name -> decoder, so a graph walk needs no switch over class names.
// The class name comes from the virtual-fixup inventory. A census class from
// the vanilla player files that is missing here fails the sweep.

import Foundation

/// Every behavior class OpenSky can decode, keyed by Havok class name.
nonisolated public enum HKBClassRegistry: Sendable {
    /// Decodes the object registered at `target`, or nil when the bytes are
    /// unreadable. Never throws: a malformed object costs that object.
    ///
    /// `@Sendable` so the `decoders` table below can be a `static let`: under
    /// Swift 6 a stored table of plain closures reads as shared mutable state.
    /// Every entry is a static decode function that captures nothing.
    public typealias Decoder = @Sendable (HKXPointerTarget, HKXObjectGraph) -> (any HKBClass)?

    /// Builds a type-erased decoder for one class, so the table below stays a
    /// list of class names rather than a list of closures.
    ///
    /// `Value` is constrained to `Sendable` because the erasing closure below
    /// implicitly captures `Value.Type`, and a metatype is only `Sendable` when
    /// its type is.
    private static func entry<Value: HKBClass & Sendable>(
        _ decode: @escaping @Sendable (HKXPointerTarget, HKXObjectGraph) -> Value?
    ) -> (String, Decoder) {
        (Value.className, { target, graph in decode(target, graph) })
    }

    /// Graph-level classes are decoded by `HKBBehaviorCensus`
    /// and its own types, which predate this protocol; they are listed here as
    /// known-but-not-node classes so the coverage assertion can tell "no
    /// decoder exists" from "decoded elsewhere".
    public static let graphLevelClassNames: Set<String> = [
        "hkRootLevelContainer",
        HKBBehaviorGraph.className,
        HKBBehaviorGraphData.className,
        HKBBehaviorGraphStringData.className,
        HKBVariableValueSet.className
    ]

    public static let decoders: [String: Decoder] = Dictionary(
        uniqueKeysWithValues: Graph.entries + Modifiers.entries + BethesdaModifiers.entries
            + Physics.entries
    )

    public static func decoder(for className: String) -> Decoder? {
        decoders[className]
    }

    /// Decodes the object at `target`, looking its class up in the packfile's
    /// inventory. Nil when the location registers no class, when no decoder
    /// exists for it, or when the object's bytes are unreadable.
    public static func decode(at target: HKXPointerTarget, in graph: HKXObjectGraph)
        -> (any HKBClass)?
    {
        guard let className = graph.className(at: target) else { return nil }
        return decoders[className]?(target, graph)
    }

    /// The graph nodes: bindings, state machines, generators, and conditions.
    private enum Graph {
        static let entries: [(String, Decoder)] = [
            // Bindable leaves and payloads.
            entry(HKBVariableBindingSet.decode),
            entry(HKBBoneWeightArray.decode),
            entry(HKBBoneIndexArray.decode),
            entry(HKBStringEventPayload.decode),
            // State machine.
            entry(HKBStateMachine.decode),
            entry(HKBStateMachineStateInfo.decode),
            entry(HKBStateMachineTransitionInfoArray.decode),
            entry(HKBStateMachineEventPropertyArray.decode),
            // Generators.
            entry(HKBClipGenerator.decode),
            entry(HKBClipTriggerArray.decode),
            entry(HKBBlenderGenerator.decode),
            entry(HKBBlenderGeneratorChild.decode),
            entry(HKBPoseMatchingGenerator.decode),
            entry(HKBManualSelectorGenerator.decode),
            entry(HKBModifierGenerator.decode),
            entry(HKBBehaviorReferenceGenerator.decode),
            entry(HKBBlendingTransitionEffect.decode),
            // Conditions and expressions.
            entry(HKBExpressionCondition.decode),
            entry(HKBStringCondition.decode),
            entry(HKBExpressionDataArray.decode),
            entry(HKBEventRangeDataArray.decode)
        ]
    }

    /// The stock modifiers and the Bethesda generators.
    private enum Modifiers {
        static let entries: [(String, Decoder)] = [
            // Stock modifiers.
            entry(HKBModifierList.decode),
            entry(HKBEventDrivenModifier.decode),
            entry(HKBEvaluateExpressionModifier.decode),
            entry(HKBEventsFromRangeModifier.decode),
            entry(HKBTimerModifier.decode),
            entry(HKBDampingModifier.decode),
            entry(HKBTwistModifier.decode),
            entry(HKBRotateCharacterModifier.decode),
            entry(HKBKeyframeBonesModifier.decode),
            entry(HKBGetUpModifier.decode),
            entry(HKBFootIkControlsModifier.decode),
            entry(HKBPoweredRagdollControlsModifier.decode),
            entry(HKBRigidBodyRagdollControlsModifier.decode),
            entry(HKBFootIkModifier.decode),
            entry(HKBTransformVectorModifier.decode),
            entry(HKBReferencePoseGenerator.decode),
            // Bethesda generators.
            entry(BSSynchronizedClipGenerator.decode),
            entry(BSiStateTaggingGenerator.decode),
            entry(BSBoneSwitchGenerator.decode),
            entry(BSBoneSwitchGeneratorBoneData.decode),
            entry(BSCyclicBlendTransitionGenerator.decode),
            entry(BSOffsetAnimationGenerator.decode)
        ]
    }

    /// The Bethesda modifiers and the character helpers.
    private enum BethesdaModifiers {
        static let entries: [(String, Decoder)] = [
            // Bethesda modifiers.
            entry(BSIsActiveModifier.decode),
            entry(BSEventEveryNEventsModifier.decode),
            entry(BSEventOnDeactivateModifier.decode),
            entry(BSEventOnFalseToTrueModifier.decode),
            entry(BSInterpValueModifier.decode),
            entry(BSModifyOnceModifier.decode),
            entry(BSSpeedSamplerModifier.decode),
            entry(BSRagdollContactListenerModifier.decode),
            entry(BSDirectAtModifier.decode),
            entry(BSLookAtModifier.decode),
            entry(BSTimerModifier.decode),
            entry(BSDecomposeVectorModifier.decode),
            entry(BSGetTimeStepModifier.decode),
            entry(BSIStateManagerModifier.decode),
            entry(BSTweenerModifier.decode),
            entry(BSPassByTargetTriggerModifier.decode),
            entry(BSLimbIKModifier.decode),
            entry(BGSGamebryoSequenceGenerator.decode),
            // Character helpers.
            entry(HKBMirroredSkeletonInfo.decode),
            entry(HKBFootIkDriverInfo.decode)
        ]
    }

    /// Ragdoll and physics classes, resources, and animation extras.
    private enum Physics {
        static let entries: [(String, Decoder)] = [
            // Ragdoll and physics (docs/skyrim/formats/hkx-physics.md).
            entry(HKARagdollInstance.decode),
            entry(HKASkeletonMapper.decode),
            entry(HKPPhysicsData.decode),
            entry(HKPPhysicsSystem.decode),
            entry(HKPRigidBody.decode),
            entry(HKPConstraintInstance.decode),
            entry(HKPRagdollConstraintData.decode),
            entry(HKPLimitedHingeConstraintData.decode),
            entry(HKPPositionConstraintMotor.decode),
            entry(HKPShapeInfo.decode),
            entry(HKPCapsuleShape.decode),
            entry(HKPBoxShape.decode),
            entry(HKPConvexTranslateShape.decode),
            entry(HKPConvexTransformShapeObject.decode),
            entry(HKPConvexVerticesShape.decode),
            entry(HKPConvexVerticesConnectivity.decode),
            entry(HKPListShape.decode),
            entry(HKPMoppBvTreeShape.decode),
            entry(HKPMoppCode.decode),
            // Resources and animation extras.
            entry(HKMemoryResourceContainer.decode),
            entry(HKMemoryResourceHandle.decode),
            entry(HKADefaultAnimatedReferenceFrame.decode),
            entry(HKAInterleavedUncompressedAnimation.decode),
            entry(HKAAnnotationTrackObject.decode)
        ]
    }
}
