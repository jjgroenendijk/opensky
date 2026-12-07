public import OpenSkyCombatInterface
import OpenSkyFormatsESM
public import OpenSkyGameData

extension WorldDataStores: WorldRecordsPort {
    public var locationKeywords: KeywordStore? {
        locationStore?.keywords
    }

    public var leveledScriptEdits: LeveledScriptEdits? {
        NestedReads(owner: self).leveledScriptEdits
    }
}

extension WorldDataStores: CombatRecordsPort {}

extension WorldDataStores {
    /// Values that sit inside another store, read through it.
    nonisolated struct NestedReads {
        let owner: WorldDataStores
    }
}

nonisolated extension WorldDataStores.NestedReads {
    var leveledScriptEdits: LeveledScriptEdits? {
        owner.actorValueBaselines?.leveling.scriptEdits
    }

    var lockpickItem: FormID? {
        owner.rules.lockTrapData.lockpickItem
    }
}
