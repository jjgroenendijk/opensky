import Foundation
import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd
import Testing

/// Alduin's Helgen landing: the tower top in the cell's maximum heights blocks every tested
/// clip (docs/skyrim/world/dragon-landing.md#alduins-landing-at-helgen-as-observed).
struct DragonLandingRealDataTests {
    private static let perch = SIMD3<Float>(16643, -81299, 9143)
    private static let alduinRadius: Float = 400

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theHelgenTowerRoofSendsAlduinStraightDown() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let localized = file.isLocalized
        let cell = try #require(Self.exteriorCell(x: 4, y: -20, in: file, localized: localized))
        let heights = try #require(cell.extras.maxHeights)
        // The perch's own square, and the tower top 253 to 508 east and 238 to 621 south.
        #expect(heights.height(column: 2, row: 4) == 9344)
        #expect((0 ... 2).map { heights.height(column: 4, row: $0) } == [9728, 9728, 9728])
        let lookup = { (point: SIMD2<Float>) -> Float? in
            let square = (point - SIMD2(4, -20) * 4096) / 128
            return heights.height(
                column: Int(square.x.rounded(.down)), row: Int(square.y.rounded(.down))
            )
        }
        let towerDefault = DragonLandingClip(
            event: "FlyStopPerchTower", travel: SIMD3(0, 2048, -2048), seconds: 1.333
        )
        let towerVertical = DragonLandingClip(
            event: "FlyStopPerchTowerVertical", travel: SIMD3(0, 0, -2048), seconds: 1.333
        )
        let hastyDefault = DragonLandingClip(
            event: "FlyStopHasty", travel: SIMD3(0, 2048, -2048), seconds: 1.333
        )
        let hastyVertical = DragonLandingClip(
            event: "FlyStopHastyVertical", travel: SIMD3(0, 0, -2048), seconds: 1.333
        )
        let chosen = DragonLandingClearance(radius: Self.alduinRadius, maxHeight: lookup).landing(
            [towerDefault, towerVertical, hastyDefault, hastyVertical],
            at: Self.perch, yaw: NPCYawMath.yaw(fromHeading: 4.72)
        )
        #expect(chosen == hastyVertical)
    }

    private static func exteriorCell(
        x: Int32, y: Int32, in file: ESMFile, localized: Bool
    ) -> Cell? {
        guard let top = file.topGroup(of: "WRLD"), let children = try? top.children() else {
            return nil
        }
        var tamriel: UInt32?
        for child in children {
            switch child {
            case let .record(record) where record.type == "WRLD":
                let world = try? Worldspace(record: record, localized: localized)
                tamriel = world?.editorID == "Tamriel" ? record.formID : nil
            case let .group(group)
                where group.kind == .worldChildren && group.parentFormID == tamriel:
                return findCell(in: group, localized: localized) {
                    $0.grid?.x == x && $0.grid?.y == y
                }
            default:
                break
            }
        }
        return nil
    }

    private static func findCell(
        in group: ESMGroup, localized: Bool, matches: (Cell) -> Bool
    ) -> Cell? {
        guard let children = try? group.children() else { return nil }
        for child in children {
            switch child {
            case let .record(record) where record.type == "CELL":
                if let cell = try? Cell(record: record, localized: localized), matches(cell) {
                    return cell
                }
            case let .group(nested):
                if let found = findCell(in: nested, localized: localized, matches: matches) {
                    return found
                }
            default:
                break
            }
        }
        return nil
    }
}
