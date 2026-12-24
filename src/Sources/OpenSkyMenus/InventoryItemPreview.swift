// The item preview's state: which model shows, and how the player turned and zoomed it.
// See docs/skyrim/ui/item-preview.md.

import OpenSkyFormatsCore
import OpenSkyGameData
public import simd

/// Which model the preview shows and how the player has turned it. Pure, so tests drive it.
nonisolated public struct InventoryItemPreview: Equatable, Sendable {
    /// How many models the menu keeps, each with its turn.
    static let keptModels = 7
    /// The zoom runs from 0 to 1 and back at this speed.
    static let zoomPerSecond: Float = 1.5
    static let unturned = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    private struct KeptTurn: Equatable {
        let path: String
        var turn: simd_quatf
    }

    public private(set) var modelPath: String?
    /// The player's turns of the shown model, about axes fixed to the view.
    public var turn: simd_quatf {
        kept.last { $0.path == modelPath }?.turn ?? Self.unturned
    }

    /// 0 at rest, 1 fully zoomed in.
    public private(set) var zoom: Float = 0
    /// The button is held on the item; the movie starts and stops this.
    public var isHeld = false
    private var kept: [KeptTurn] = []
    private var zoomGoal: Float?
    private var canTurn = true
    private var lastTick: Double?
    /// Mouse counts down the screen since the last frame.
    private var pendingTilt: Float = 0
    private var stick = SIMD2<Float>.zero
    private var turns = 0

    public init() {}

    /// Shows `path`, a ground model under `meshes\`. One of the last models comes back with
    /// its turn. A light item, such as a torch, does not turn.
    public mutating func show(_ path: String?, isLight: Bool = false) {
        canTurn = !isLight
        let normalized = path.flatMap(Self.meshPath)
        guard normalized != modelPath else { return }
        modelPath = normalized
        pendingTilt = 0
        guard let normalized, !kept.contains(where: { $0.path == normalized }) else { return }
        kept.append(KeptTurn(path: normalized, turn: Self.unturned))
        kept = kept.suffix(Self.keptModels)
    }

    // MARK: - Turning

    /// A mouse move while the item is held, in counts to the right and down. The near side
    /// follows. The tilt waits for `tick`, because it depends on the frame's time.
    /// See docs/skyrim/ui/item-preview.md#turning.
    public mutating func drag(right: Float, down: Float, lookSetting: Double) {
        guard isHeld, canTurn, modelPath != nil else { return }
        rotate(right * Self.sensitivity(lookSetting: lookSetting), about: SIMD3(0, 0, 1))
        pendingTilt += down
        turns += 1
    }

    /// How many turns the item made since the last call: one for each mouse move and stick
    /// input. The movie hears of each.
    public mutating func takeTurns() -> Int {
        defer { turns = 0 }
        return turns
    }

    /// The stick this frame; positive y is up. It turns the item without a held button.
    public mutating func tilt(stick: SIMD2<Float>) {
        self.stick = stick
    }

    /// Turns the item by the stick and the up and down moves of the frame that ends at `now`,
    /// and moves the zoom on.
    public mutating func tick(now: Double, lookSetting: Double, invertsTilt: Bool) {
        let frame = Float(max(0, now - (lastTick ?? now)))
        lastTick = now
        runZoom(frame: frame)
        turnByStick(frame: frame)
        guard pendingTilt != 0 else { return }
        let angle = pendingTilt * 50 * frame * Self.sensitivity(lookSetting: lookSetting) * 0.85
        // The camera looks along -Y, so a positive turn about X takes the near side up.
        rotate(invertsTilt ? angle : -angle, about: SIMD3(1, 0, 0))
        pendingTilt = 0
    }

    /// 3 radians a second at full stick, about the axis of the larger input only.
    private mutating func turnByStick(frame: Float) {
        defer { stick = .zero }
        guard canTurn, modelPath != nil, stick != .zero else { return }
        turns += 1
        if abs(stick.x) >= abs(stick.y) {
            rotate(stick.x * 3 * frame, about: SIMD3(0, 0, 1))
        } else {
            rotate(stick.y * 3 * frame, about: SIMD3(1, 0, 0))
        }
    }

    private mutating func rotate(_ angle: Float, about axis: SIMD3<Float>) {
        guard let index = kept.lastIndex(where: { $0.path == modelPath }) else { return }
        kept[index].turn = (simd_quatf(angle: angle, axis: axis) * kept[index].turn).normalized
    }

    /// Radians a mouse count: the game's mouse sensitivity, 0.0125 in the middle of the
    /// look sensitivity slider.
    static func sensitivity(lookSetting: Double) -> Float {
        Float(lookSetting * 2 * PlayerSettingsCatalog.mouseSensitivityAtMiddle)
    }

    // MARK: - Zoom

    public var isZooming: Bool {
        zoomGoal != nil
    }

    /// Fully zoomed in and at rest, where Cancel zooms out.
    public var isZoomedIn: Bool {
        zoom == 1 && !isZooming
    }

    /// Runs the zoom all the way in, or all the way out. False when the press is refused:
    /// while the zoom moves, without a model, and for a light item.
    /// See docs/skyrim/ui/item-preview.md#zoom.
    public mutating func switchZoom() -> Bool {
        guard !isZooming, canTurn, modelPath != nil else { return false }
        zoomGoal = zoom == 0 ? 1 : 0
        return true
    }

    /// One step of the wheel: up zooms in only from 0, and down zooms out only from 1.
    public mutating func zoom(wheelStep step: Int) -> Bool {
        guard step > 0 ? zoom == 0 : step < 0 && zoom == 1 else { return false }
        return switchZoom()
    }

    private mutating func runZoom(frame: Float) {
        guard let goal = zoomGoal else { return }
        let step = Self.zoomPerSecond * frame
        zoom = goal > zoom ? min(goal, zoom + step) : max(goal, zoom - step)
        if zoom == goal {
            zoomGoal = nil
        }
    }

    /// An item record's MODL path is relative to `meshes\`.
    public static func meshPath(_ path: String) -> String? {
        guard
            let normalized = attempt({ try VirtualFileSystem.normalize(path) }),
            !normalized.isEmpty
        else {
            return nil
        }
        return normalized.hasPrefix("meshes\\") ? normalized : "meshes\\" + normalized
    }
}
