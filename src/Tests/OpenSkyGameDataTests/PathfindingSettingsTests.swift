// The `[Pathfinding]` switch for velocity obstacles. Rules: docs/skyrim/ai/velocity-obstacles.md.

import Foundation
@testable import OpenSkyGameData
import Testing

struct PathfindingSettingsTests {
    @Test func theINICanTurnVelocityObstaclesOff() {
        func settings(_ text: String) -> PathfindingSettings {
            PathfindingSettings(ini: INISettings(sources: [INISettingsSource(
                name: "Skyrim.ini", file: INIFile(data: Data(text.utf8))
            )]))
        }
        #expect(PathfindingSettings().usesVelocityObstacles)
        #expect(settings("[Display]\nx=1").usesVelocityObstacles)
        #expect(!settings("[Pathfinding]\nbUseVelocityObstacles=0").usesVelocityObstacles)
        #expect(settings("[Pathfinding]\nbUseVelocityObstacles=1").usesVelocityObstacles)
    }
}
