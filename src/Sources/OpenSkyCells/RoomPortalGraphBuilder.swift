// The room/portal graph of one interior, from its room markers (XRMR, XLRM)
// and portals (XPOD), each a box primitive (XPRM). Pure: references in, graph out.
// Roles and sources: docs/formats/placed-references.md#rooms-and-portals.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import simd

nonisolated public enum RoomPortalGraphBuilder: Sendable {
    /// Nil when the cell has no room with a usable box. `lighting` resolves a room's
    /// `LNAM` lighting template.
    public static func graph(
        references: [PlacedReference],
        lighting: (FormID) -> RenderLighting? = { _ in nil }
    ) -> RoomPortalGraph? {
        var rooms: [OrientedBox] = []
        var markers: [PlacedReferenceDetails.Room] = []
        var roomIndex: [UInt32: Int32] = [:]
        var linkedRooms: [(Int32, [FormID])] = []
        for ref in references {
            guard
                let room = ref.details.room,
                let primitive = ref.primitive, primitive.type == .box,
                let box = box(of: ref, primitive)
            else { continue }
            let index = Int32(rooms.count)
            roomIndex[ref.formID.rawValue] = index
            rooms.append(box)
            markers.append(room)
            linkedRooms.append((index, room.linkedRooms))
        }
        guard !rooms.isEmpty else { return nil }
        var portals: [RoomPortalGraph.Portal] = []
        for ref in references {
            guard
                let primitive = ref.primitive, primitive.type == .portalBox,
                let box = box(of: ref, primitive)
            else { continue }
            for entry in ref.details.portals {
                guard
                    let origin = entry.origin.flatMap({ roomIndex[$0.rawValue] }),
                    let destination = entry.destination.flatMap({ roomIndex[$0.rawValue] })
                else { continue }
                portals.append(RoomPortalGraph.Portal(box: box, rooms: SIMD2(origin, destination)))
            }
        }
        let links = linkedRooms.flatMap { index, linked in
            linked.compactMap { roomIndex[$0.rawValue].map { SIMD2(index, $0) } }
        }
        return RoomPortalGraph(
            rooms: rooms,
            portals: portals,
            links: links,
            lights: lights(of: markers, roomIndex: roomIndex, lighting: lighting)
        )
    }

    /// A secondary room shows its main room's values, and gives its `LNAM` to a main
    /// room that has none; its `INAM` is ignored.
    static func lights(
        of markers: [PlacedReferenceDetails.Room],
        roomIndex: [UInt32: Int32],
        lighting: (FormID) -> RenderLighting?
    ) -> [RoomLight] {
        let mains = markers.indices.map { mainRoom(of: $0, markers, roomIndex) }
        var templates = markers.map { $0.isMainRoom ? $0.lightingTemplate : nil }
        for (index, marker) in markers.enumerated() where !marker.isMainRoom {
            if templates[mains[index]] == nil {
                templates[mains[index]] = marker.lightingTemplate
            }
        }
        return mains.map { main in
            RoomLight(
                mainRoom: main,
                lighting: templates[main].flatMap(lighting),
                imageSpace: markers[main].imageSpace
            )
        }
    }

    /// Depth first through the links, skipping rooms already seen; a group with no
    /// main room keeps the room as its own.
    private static func mainRoom(
        of start: Int,
        _ markers: [PlacedReferenceDetails.Room],
        _ roomIndex: [UInt32: Int32]
    ) -> Int {
        var seen: Set<Int> = [start]
        var stack = [start]
        while let room = stack.popLast() {
            if markers[room].isMainRoom {
                return room
            }
            let next = markers[room].linkedRooms.compactMap { roomIndex[$0.rawValue].map(Int.init) }
            for linked in next.reversed() where seen.insert(linked).inserted {
                stack.append(linked)
            }
        }
        return start
    }

    private static func box(
        of ref: PlacedReference,
        _ primitive: PlacedReference.Primitive
    ) -> OrientedBox? {
        OrientedBox(
            transform: MatrixMath.placement(
                position: ref.placement.position,
                rotation: ref.placement.rotation,
                scale: ref.scale
            ),
            halfExtents: primitive.halfExtents
        )
    }
}
