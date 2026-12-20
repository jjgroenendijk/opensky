---
type: Subsystem
title: HKX behavior modifier classes in OpenSky
description: Which behavior modifier members OpenSky decodes and which it skips.
tags: [format, havok, hkx, behavior, animation]
---

# HKX behavior modifier classes in OpenSky

The class layouts are on [the Skyrim page](../../skyrim/formats/hkx-behavior-modifiers.md).

## Not decoded

- `hkbRigidBodyRagdollControlsModifier`: OpenSky reads `m_durationToBlend` as the blend
  time from animation to physics (see [ragdoll](../physics/ragdoll.md)). It does not read
  `m_bones`: the ragdoll uses every bone that has a body in the skeleton NIF.
  `hkbPoweredRagdollControlsModifier` gives the motor settings, and
  `BSRagdollContactListenerModifier` gives the contact event. Neither reads its `m_bones`.
- OpenSky skips the `hkaKeyFrameHierarchyUtilityControlData` of
  `hkbRigidBodyRagdollControlsModifier::m_controlData`.
- The elements of `hkbStateMachineStateInfo::m_listeners` are not decoded.
- `SERIALIZE_IGNORED` members are not read.
