// The map's two cameras: the world map's frame, the local map's steps, and the marker under
// the view (docs/skyrim/ui/world-map.md).

public import OpenSkyMenusInterface
import OpenSkyWorldInterface
import simd

extension MapMenuCoordinator {
    /// Zoom input: wheel events, or how far a gamepad's triggers are pulled this frame.
    /// Positive zooms in. The world map takes it with its next frame's time.
    public func zoom(steps: Float, gamepad: Bool) {
        guard mode != nil, steps != 0 else { return }
        guard let local = localCamera else {
            viewInput.zoom(by: steps, gamepad: gamepad)
            return
        }
        let speed = gamepad ? LocalMapCamera.gamepadZoomSpeed : LocalMapCamera.mouseZoomSpeed
        var zoomed = local
        zoomed.zoom(by: steps * speed)
        show(zoomed)
    }

    /// The button that turns the world map with the mouse went down or up.
    public func holdTurn(_ held: Bool) {
        viewInput.holdTurn(held && mode == .world)
    }

    /// The right stick for the next frame, as the gamepad reads it.
    public func steer(_ stick: SIMD2<Float>) {
        viewInput.stick = GamepadGameplayInput.look(stick)
    }

    /// The left stick, as the gamepad reads it. True when it moves the world map's cursor.
    public func pushCursor(_ stick: SIMD2<Float>, aspectRatio: Float) -> Bool {
        guard mode == .world, !isCovered else { return false }
        viewInput.pushCursor(GamepadGameplayInput.filtered(stick), aspectRatio: aspectRatio)
        return true
    }

    /// The cursor's new place, -1 to 1 from the middle with y up, when the left stick moved it
    /// in the last frame.
    public var steeredCursor: SIMD2<Float>? {
        viewInput.steeredCursor
    }

    /// Turns the world map by degrees, inside the soft limits.
    public func turn(yaw: Float, pitch: Float) {
        guard var camera else { return }
        camera.turn(yaw: yaw, pitch: pitch)
        show(camera)
    }

    /// Seconds of full pan speed for a drag over the whole width of the view.
    private static let dragSeconds: Float = 1

    /// A finger drags the map: `share` is the part of the view it moved over, x to the right
    /// and y down. The land follows the finger.
    public func drag(by share: SIMD2<Float>) {
        guard !isCovered, !isFadingOut else { return }
        let step = SIMD2(-share.x, share.y / viewInput.aspectRatio)
        if var camera {
            camera.pan(by: step * Self.dragSeconds)
            show(camera)
        } else {
            panLocalMap(by: step)
        }
    }

    /// The cursor over the map. It pans the world map at the screen edge and drags the local
    /// map while the left button is down.
    public func route(_ event: MenuPointerEvent) {
        guard mode != nil else { return }
        switch event.phase {
        case .moved: break
        case .pressed: isDraggingLocalMap = mode == .local
        case .released: isDraggingLocalMap = false
        }
        let place = pointedPlace
        viewInput.moveCursor(to: event.location, in: event.viewSize)
        if place != pointedPlace {
            refreshSelection()
        }
    }

    /// One frame of the world map's camera, in real time.
    public func advanceView(now: Double) {
        let frameTime = Float(max(now - (lastViewFrame ?? now), 0))
        lastViewFrame = now
        guard !isFadingOut, !isCovered else {
            viewInput.pause()
            return
        }
        guard var camera, let world else { return }
        let cursor = viewInput.cursor
        viewInput.apply(to: &camera, frameTime: frameTime, look: world.mapLook)
        if let land = world.mapLandHeight(at: SIMD2(camera.eye.x, camera.eye.y)) {
            camera.follow(land: land, frameTime: frameTime)
        }
        if camera != self.camera {
            show(camera)
        }
        if viewInput.cursor != cursor {
            refreshSelection()
        }
    }

    func pan(_ direction: MenuInputEvent.Direction) {
        viewInput.heldDirections.insert(direction)
        panLocalMap(by: direction.step * 0.1)
    }

    func moveMouse(by delta: SIMD2<Float>) {
        viewInput.moveMouse(by: delta)
        if isDraggingLocalMap {
            panLocalMap(by: SIMD2(delta.x, -delta.y) * 0.002)
        }
    }

    /// `fraction` of the view width, so a pan feels the same at every zoom.
    private func panLocalMap(by fraction: SIMD2<Float>) {
        guard var local = localCamera else { return }
        local.pan(by: fraction * local.width)
        show(local)
    }

    private func show(_ camera: WorldMapCamera) {
        self.camera = camera
        refreshSelection()
        applyView()
    }

    private func show(_ camera: LocalMapCamera) {
        localCamera = camera
        refreshSelection()
        applyView()
    }

    /// The place on the map under the cursor, which starts in the middle of the view.
    var pointedPlace: SIMD2<Float>? {
        let cursor = viewInput.cursor
        if let camera {
            let lens = MapLens(
                fieldOfView: world?.mapFieldOfView ?? 1, aspectRatio: viewInput.aspectRatio
            )
            return camera.place(under: cursor, lens: lens) ?? camera.centre
        }
        return localCamera.map { local in
            let right = SIMD2(local.up.y, -local.up.x)
            let step = right * cursor.x + local.up * cursor.y / viewInput.aspectRatio
            return local.centre + step * local.width / 2
        }
    }

    /// The marker the pointed place stands for, or that place.
    var pointedTarget: PlayerMarkerTarget? {
        guard let place = pointedPlace, let height = camera?.height ?? localCamera?.width else {
            return nil
        }
        return PlayerMarkerRule.target(focus: place, cameraHeight: height, nearest: selected)
    }

    /// The marker nearest the cursor, or a door of the local map, which has no location markers.
    func refreshSelection() {
        guard let world else { return }
        selectedDoor = nearestDoor()
        guard localCamera == nil else {
            selected = nil
            return
        }
        let center = pointedPlace.map { SIMD3($0, 0) } ?? world.playerPosition ?? .zero
        let reach = { (position: SIMD3<Float>) in
            simd_distance_squared(SIMD2(position.x, position.y), SIMD2(center.x, center.y))
        }
        selected = MapMarkerRules.shown(world.mapMarkerSites(), around: center).min {
            reach($0.position) < reach($1.position)
        }
    }

    /// `fMapLocalMarkerSelectionDist`: a limit on the squared distance from the cursor, where x
    /// is a share of the map's width and y a share of its height
    /// (docs/skyrim/ui/local-map.md#door-markers).
    static let doorSelectionLimit: Float = 0.03

    private func nearestDoor() -> LocalMapDoor? {
        guard let local = localCamera, let cursor = pointedPlace else { return nil }
        let right = SIMD2(local.up.y, -local.up.x)
        let reach = { (door: LocalMapDoor) in
            let step = SIMD2(door.position.x, door.position.y) - cursor
            let height = local.width / self.viewInput.aspectRatio
            return simd_length_squared(SIMD2(
                simd_dot(step, right) / local.width, simd_dot(step, local.up) / height
            ))
        }
        return localDoors.min { reach($0) < reach($1) }
            .flatMap { reach($0) < Self.doorSelectionLimit ? $0 : nil }
    }

    /// Finds the doors inside the bounds of the local map that opens.
    func showLocalDoors() {
        guard let world, let camera = localCamera else { return }
        localDoors = world.localMapDoors.filter { door in
            let place = SIMD2(door.position.x, door.position.y)
            return simd_clamp(place, camera.minimum, camera.maximum) == place
        }
    }

    func applyView() {
        guard let world else { return }
        if let camera {
            world.setMapView(eye: camera.eye, lookAt: camera.lookAt, orthographicWidth: nil)
        } else if let local = localCamera {
            // A thousandth behind straight down, so the view's up is the turned north.
            let behind = local.up * (local.eye.z - local.top) / 1000
            world.setMapView(
                eye: local.eye - SIMD3(behind, 0),
                lookAt: SIMD3(local.centre.x, local.centre.y, local.top),
                orthographicWidth: local.width
            )
        } else if let player = world.playerPosition {
            let height = Float(Self.localGrid) * LocalMapFogState.unitSize
            world.setMapView(
                eye: player + SIMD3(0, -1, height), lookAt: player, orthographicWidth: nil
            )
        }
    }
}
