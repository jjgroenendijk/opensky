// The room/portal graph of one interior, from its room markers (XRMR, XLRM)
// and portals (XPOD), each a box primitive (XPRM). Pure: references in, graph out.
// Rules: docs/skyrim/rendering/room-visibility.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import simd

nonisolated public enum RoomPortalGraphBuilder: Sendable {
    /// `RoomMarker`, the base of every room; its `XRMR` is optional.
    static let roomMarker = FormID(0x1F)

    /// Nil when the cell has no room with a usable box. `lighting` resolves a room's
    /// `LNAM` lighting template.
    public static func graph(
        references: [PlacedReference],
        lighting: (FormID) -> RenderLighting? = { _ in nil }
    ) -> RoomPortalGraph? {
        var rooms: [OrientedBox] = []
        var markers: [PlacedReferenceDetails.Room] = []
        var formIDs: [UInt32] = []
        var roomIndex: [UInt32: Int32] = [:]
        for ref in references {
            guard
                ref.base == roomMarker,
                let primitive = ref.primitive, primitive.type == .box,
                let box = box(of: ref, primitive)
            else { continue }
            let index = Int32(rooms.count)
            roomIndex[ref.formID.rawValue] = index
            rooms.append(box)
            markers.append(ref.details.room ?? PlacedReferenceDetails.Room())
            formIDs.append(ref.formID.rawValue)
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
        return RoomPortalGraph(
            rooms: rooms,
            portals: portals,
            lights: lights(of: markers, roomIndex: roomIndex, lighting: lighting),
            markers: formIDs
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

    /// A group with no main room keeps the room as its own.
    private static func mainRoom(
        of start: Int,
        _ markers: [PlacedReferenceDetails.Room],
        _ roomIndex: [UInt32: Int32]
    ) -> Int {
        guard !markers[start].isMainRoom else { return start }
        var seen: Set<Int> = [start]
        return linkedMainRoom(of: start, markers, roomIndex, &seen) ?? start
    }

    /// All direct links are checked before the search goes into any of them.
    private static func linkedMainRoom(
        of room: Int,
        _ markers: [PlacedReferenceDetails.Room],
        _ roomIndex: [UInt32: Int32],
        _ seen: inout Set<Int>
    ) -> Int? {
        let links = markers[room].linkedRooms.compactMap { roomIndex[$0.rawValue].map(Int.init) }
        if let main = links.first(where: { markers[$0].isMainRoom }) {
            return main
        }
        for link in links where seen.insert(link).inserted {
            if let main = linkedMainRoom(of: link, markers, roomIndex, &seen) {
                return main
            }
        }
        return nil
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
