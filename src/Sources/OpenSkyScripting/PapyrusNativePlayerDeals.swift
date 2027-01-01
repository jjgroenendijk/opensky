// The natives of the bribed and intimidated marks.
// See docs/skyrim/dialogue/speech-checks.md#the-mark.

import Foundation
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusNativeFunctions.ScriptStateNatives {
    static func registerPlayerDeals(_ registry: inout PapyrusNativeRegistry) {
        for deal in PlayerDeal.allCases {
            let name = deal.rawValue.capitalized
            scriptState("Actor", "Set\(name)", into: &registry) { call, bridge, key in
                let isSet = boolean(call, at: 0, default: true)
                let clock = bridge.natives.session.clockSource?()
                bridge.updateScriptedState(of: key) {
                    $0.setDeal(isSet ? deal : nil, on: clock)
                }
                return .returned(.none)
            }
            scriptState("Actor", "Is\(name)", into: &registry) { _, bridge, key in
                let clock = bridge.natives.session.clockSource?()
                return .returned(.boolean(
                    bridge.scriptedState(of: key).deal(on: clock) == deal
                ))
            }
        }
    }
}
