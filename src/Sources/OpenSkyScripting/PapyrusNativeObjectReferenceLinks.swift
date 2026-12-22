// Activation and linked-reference natives of the `ObjectReference` family: the
// parts of a lever-opens-a-door script. The policy is the one stated in
// `PapyrusNativeObjectReference.swift`.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface

extension PapyrusNativeFunctions.ObjectReferenceLinksNatives {
    /// `bool Activate(ObjectReference akActivator, bool abDefaultProcessingOnly = false)`.
    /// It does what a use by the activator does. `None` as the activator is an error.
    public static func installActivate(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: "Activate"
        ) { call, context in
            guard
                let target = worldTarget(call, context),
                let bridge = target.world as? PapyrusWorldStateBridge
            else { return needsWorld(call) }
            guard
                case let .object(handle)? = call.arguments.first,
                let activator = bridge.referenceKey(for: handle)
            else { return failure(call, "Activate needs an ObjectReference activator") }
            let defaultOnly = call.arguments.dropFirst().first == .boolean(true)
            return .returned(.boolean(bridge.activations.scriptActivate(
                target.key, by: activator, defaultProcessingOnly: defaultOnly
            )))
        })
    }

    /// `ObjectReference GetLinkedRef(Keyword apKeyword = None)`. With a keyword it
    /// returns the first XLKR link tagged with it; with `None`, the first untagged
    /// link. Every missing answer is `None`. Only a wrong argument type fails,
    /// because that is a broken call rather than an absent link.
    public static func installLinkedReference(into registry: inout PapyrusNativeRegistry) {
        registry.register(PapyrusNativeFunction(
            scriptName: "ObjectReference",
            functionName: "GetLinkedRef"
        ) { call, context in
            guard let target = worldTarget(call, context) else {
                return needsWorld(call)
            }
            var keyword: ReferenceKey?
            if call.arguments.indices.contains(0) {
                switch call.arguments[0] {
                case .none:
                    break
                case let .object(handle):
                    guard let key = target.world.referenceKey(for: handle) else {
                        return .returned(.none)
                    }
                    keyword = key
                default:
                    return failure(call, "GetLinkedRef needs a Keyword or None")
                }
            }
            return .returned(linkedReferenceValue(
                of: target.key, keyword: keyword, world: target.world
            ))
        })
    }

    /// The `PapyrusValue` `GetLinkedRef` answers with, once the keyword
    /// argument has been reduced to world identity.
    private static func linkedReferenceValue(
        of key: ReferenceKey,
        keyword: ReferenceKey?,
        world: any PapyrusWorldBridge
    ) -> PapyrusValue {
        guard
            let link = linkedReference(
                in: world.linkedReferences(of: key), keyword: keyword, world: world
            ),
            let linkedKey = world.referenceKey(forFormID: link),
            let handle = world.objectHandle(for: linkedKey)
        else { return .none }
        return .object(handle)
    }

    /// The linked reference's FormID, matched by keyword. XLKR stores the keyword
    /// as a load-order-relative FormID, so each tag resolves to a `ReferenceKey`
    /// before the compare. A tag that does not resolve never matches.
    private static func linkedReference(
        in links: [LinkedReference],
        keyword: ReferenceKey?,
        world: any PapyrusWorldBridge
    ) -> FormID? {
        guard let keyword else { return links.first { $0.keyword == nil }?.ref }
        return links.first { link in
            guard let tag = link.keyword else { return false }
            return world.referenceKey(forFormID: tag) == keyword
        }?.ref
    }
}
