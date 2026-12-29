// The `combatGroups` part of `state social`: each group with its search.

@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

@MainActor
struct AgentCombatGroupTests {
    private static let wolf = ReferenceKey.generated(1)
    private static let door = ReferenceKey.generated(9)

    private static func fields(_ json: AgentJSON?) -> [String: AgentJSON] {
        guard case let .object(fields)? = json else { return [:] }
        return fields
    }

    @Test func aGroupThatFightsHasNoSearch() {
        var group = CombatGroupReadout(id: 4, members: [Self.wolf], targets: [.player])
        group.escapes = [Self.wolf: "hide"]
        let row = Self.fields(CombatGroupReads.json(group))
        #expect(row["id"] == .number(4))
        #expect(row["members"] == .array([.string(Self.wolf.description)]))
        #expect(row["targets"] == .array([.string(ReferenceKey.player.description)]))
        #expect(row["escapes"] == .object([Self.wolf.description: .string("hide")]))
        #expect(row["search"] == .null)
    }

    @Test func aSearchShowsItsPointsItsAreaAndEachTask() {
        var search = CombatGroupReadout.Search()
        #expect(Self.fields(Self.row(search))["centre"] == .null)
        search.points = [.init(place: SIMD3(1, 2, 3), secondsLeft: 40)]
        search.centre = SIMD3(4, 5, 6)
        search.radius = 1024
        search.triangleCount = 12
        search.seenCount = 5
        search.doors = [Self.door]
        search.tasks = [Self.wolf: "stroll"]
        let row = Self.fields(Self.row(search))
        #expect(row["points"] == .array([.object([
            "place": .array([.number(1), .number(2), .number(3)]), "secondsLeft": .number(40)
        ])]))
        #expect(row["centre"] == .array([.number(4), .number(5), .number(6)]))
        #expect(row["radius"] == .number(1024))
        #expect(row["triangles"] == .number(12))
        #expect(row["seenTriangles"] == .number(5))
        #expect(row["doors"] == .array([.string(Self.door.description)]))
        #expect(row["tasks"] == .object([Self.wolf.description: .string("stroll")]))
    }

    private static func row(_ search: CombatGroupReadout.Search) -> AgentJSON? {
        var group = CombatGroupReadout(id: 1, members: [wolf], targets: [])
        group.search = search
        return fields(CombatGroupReads.json(group))["search"]
    }
}
