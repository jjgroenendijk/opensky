// The `combatGroups` part of `state social`: who fights whom, and how a group searches.

import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

enum CombatGroupReads {
    static func json(_ group: CombatGroupReadout) -> AgentJSON {
        [
            "id": .number(Double(group.id)),
            "members": keys(group.members),
            "targets": keys(group.targets),
            "search": group.search.map(json) ?? .null,
            "escapes": words(group.escapes)
        ]
    }

    private static func json(_ search: CombatGroupReadout.Search) -> AgentJSON {
        [
            "points": .array(search.points.map {
                ["place": place($0.place), "secondsLeft": .number(Double($0.secondsLeft))]
            }),
            "centre": search.centre.map(place) ?? .null,
            "radius": .number(Double(search.radius)),
            "triangles": .number(Double(search.triangleCount)),
            "seenTriangles": .number(Double(search.seenCount)),
            "doors": keys(search.doors),
            "tasks": words(search.tasks)
        ]
    }

    private static func words(_ words: [ReferenceKey: String]) -> AgentJSON {
        .object(Dictionary(
            uniqueKeysWithValues: words.map { ($0.key.description, .string($0.value)) }
        ))
    }

    private static func keys(_ keys: [ReferenceKey]) -> AgentJSON {
        .array(keys.map { .string($0.description) })
    }

    private static func place(_ point: SIMD3<Float>) -> AgentJSON {
        .array([point.x, point.y, point.z].map { .number(Double($0)) })
    }
}
