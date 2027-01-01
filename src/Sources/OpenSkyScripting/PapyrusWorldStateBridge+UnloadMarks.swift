// What an actor keeps when its cell unloads
// (docs/skyrim/scripting/condition-functions-unloaded.md#what-the-actor-is).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge {
    /// Stores the marks of every enabled actor in `cell`, which is about to unload.
    func keepMarks(ofActorsIn cell: CellSceneLocation) {
        guard let world else { return }
        let actors = world.attached.actors.removeValue(forKey: cell) ?? []
        for key in actors.sorted() where world.isEnabled(key) {
            guard referenceState(for: key)?.deletion.isDeleted != true else { continue }
            let flags = actorFlags(of: key) ?? []
            let marks = [
                (ScriptedStateName.hadBody, true),
                (ScriptedStateName.essentialMark, flags.contains(.essential)),
                (ScriptedStateName.protectedMark, flags.contains(.protected))
            ]
            let stored = scriptedState(of: key)
            guard marks.contains(where: { (stored.flag($0) == true) != $1 }) else { continue }
            updateScriptedState(of: key) { state in
                for (name, isOn) in marks {
                    state.setFlag(name, isOn ? true : nil)
                }
            }
        }
    }
}
