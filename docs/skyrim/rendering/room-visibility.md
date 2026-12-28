---
type: Game Behaviour
title: Room visibility
description: Which rooms of an interior the camera sees through its portals, and which room each
  object, actor, and light belongs to.
tags: [rendering, culling, interior, rooms, portals]
---

# Room visibility

An interior can be cut into rooms that are joined by portals. The game draws only the rooms that the
camera sees through a chain of portals. The fields of both markers are on the
[placed references](../formats/placed-references.md#rooms-and-portals) page, and the light of a room
is in its [room lighting](../formats/placed-references.md#room-lighting) section.

## What makes a room

- Every reference to `RoomMarker` with a box is a room. It needs no `XRMR`: without one it has no
  links, so it is its own main room.
- A deleted marker makes no room.
- Two rooms that touch or overlap do not see each other. Only a portal joins them.
- `XLRM` links do not make a room visible either. They only join secondary rooms to a
  [main room](../formats/placed-references.md#room-lighting), and all boxes of that group count as
  one room.

## What makes a portal

A portal is a flat rectangle through the centre of its box. It lies along the box's local X and Z
axes. The half size on Y and the scale of the reference are not used. A portal works in both
directions.

| the two ends of `XPOD` | result |
| --- | --- |
| two different rooms | joins them |
| a room and nothing | joins the room to the outside |
| the same room twice, or nothing twice | ignored |

The outside is the group of all objects that are in no room.

## Where the view starts

The test point is the camera position moved forward by the near-plane distance.

1. If last frame's room still holds the point, the view starts in that room alone.
2. Else it starts in every room that holds the point. The first of them, in the order of the cell's
   list, is remembered for the next frame.
3. If no room holds the point, the view starts outside. It then sees the outside group and the rooms
   behind the portals that lead outside.

Example: two rooms overlap in a doorway. A camera that is loaded there sees both. A camera that
walked in from the first room starts in the first room only, until that room no longer holds the
point.

## How the view goes through a portal

A room's view is a set of planes. Through a portal, the next room gets a new set: one plane through
the eye and each of the rectangle's four edges, and the plane of the portal itself. An edge that is
fully outside the old view adds no plane. When the eye is within 5 units of the portal's plane, the
view is not made narrower.

A room that is reached in more than one way shows what any of those views shows. Each portal is
crossed at most once in a frame. There is no limit on the distance or on the number of portals in a
chain.

## Which room an object is in

`XMBR` on a reference is checked first:

- When it names a room marker, the object is in that room, or in its main room. Its place is not
  tested.
- When it names a multibound marker, the object is hidden together with that marker's box.

Without it, the centre of the model's bounding sphere decides: the object is in the first room that
holds the centre. The portals that the sphere touches can add to that:

| portals touched | the object is drawn |
| --- | --- |
| none | with its room |
| one | with the room on either side |
| two or more | always |

An object in no room is drawn with the outside group, and the same table applies to the portals that
lead outside.

| what | rule |
| --- | --- |
| an actor | the centre of its sphere decides each frame |
| an object moved by physics | always drawn |
| a light | lights only the rooms that its sphere touches |
| an occlusion plane or box | belongs to its room and hides things only in the views through it |
