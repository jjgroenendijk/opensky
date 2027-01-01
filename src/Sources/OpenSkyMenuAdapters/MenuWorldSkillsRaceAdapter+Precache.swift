// The files `Game.PrecacheCharGen` reads early, so the race menu opens without a stall
// (docs/skyrim/scripting/papyrus-spell-natives.md#precachechargen).

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyProgressionInterface
import OpenSkySessionInterface

extension MenuWorldSkillsRaceAdapter {
    /// The disk reads the files in the background. The models of what the player wears are
    /// loaded already, because the player's body shows them.
    func precacheRaceMenu() {
        guard !state.isRaceMenuPrecached, let files = game.menuRecords?.scriptFileSystem else {
            return
        }
        let paths = raceMenuFiles()
        state.isRaceMenuPrecached = !paths.isEmpty
        paths.forEach(files.warmUp)
    }

    func raceMenuFiles() -> [String] {
        guard
            let identity = playerIdentity, let records = game.mapWorld.records,
            let race = records.playableRaces.first(where: { $0.formID == identity.race })
        else { return [] }
        let head = identity.isFemale ? race.details.headData.female : race.details.headData.male
        let meshes = records.chargen.meshPaths(race: race.formID, isFemale: identity.isFemale)
        return meshes.map { path in
            let path = path.replacingOccurrences(of: "/", with: "\\").lowercased()
            return path.hasPrefix("meshes\\") ? path : "meshes\\" + path
        } + head.tintMasks.compactMap(\.texturePath).compactMap(NIFShaderTextureSet.vfsKey(for:))
    }
}
