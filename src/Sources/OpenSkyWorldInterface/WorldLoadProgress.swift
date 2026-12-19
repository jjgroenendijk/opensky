import Foundation
import OpenSkyFormatsCore

/// One step from Play to the game window, in the order the launcher lists them: the
/// world data load, then the session start on the main thread.
nonisolated public enum WorldLoadStage: String, CaseIterable, Sendable {
    case archives
    case assetCache
    case masterFile
    case loadOrder
    case settings
    case magic
    case assetLibraries
    case weatherAndSound
    case items
    case crafting
    case equipment
    case dialogue
    case packages
    case factions
    case actorStats
    case quests
    case idlesAndEffects
    case menusAndMessages
    case navmeshRoutes
    case worldSession
    case renderer
    case gameSystems

    public var title: String {
        switch self {
        case .archives: "Archives"
        case .assetCache: "Asset cache"
        case .masterFile: "Skyrim.esm"
        case .loadOrder: "Load order"
        case .settings: "Game settings"
        case .magic: "Magic and perks"
        case .assetLibraries: "Mesh and texture libraries"
        case .weatherAndSound: "Weather and sound"
        case .items: "Items and inventories"
        case .crafting: "Crafting recipes"
        case .equipment: "Equipment"
        case .dialogue: "Dialogue"
        case .packages: "AI packages"
        case .factions: "Factions and locations"
        case .actorStats: "Actor stats"
        case .quests: "Quests and stories"
        case .idlesAndEffects: "Idles and effects"
        case .menusAndMessages: "Menus and messages"
        case .navmeshRoutes: "Navmesh routes"
        case .worldSession: "World session"
        case .renderer: "Renderer setup"
        case .gameSystems: "Game systems"
        }
    }

    /// A step on the main thread: the launcher cannot redraw until it ends.
    public var runsOnMainThread: Bool {
        self == .renderer || self == .gameSystems
    }
}

nonisolated public struct WorldLoadEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case started
        case finished(Duration)
    }

    public let stage: WorldLoadStage
    public let kind: Kind

    public init(stage: WorldLoadStage, kind: Kind) {
        self.stage = stage
        self.kind = kind
    }
}
