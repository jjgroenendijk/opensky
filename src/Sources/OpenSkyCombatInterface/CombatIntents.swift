/// One frame of archery intent. Filled beside `MeleeIntent` from the same
/// drained camera input, because it is the same button: with a bow equipped the
/// attack press draws instead of swinging.
nonisolated public struct ArcheryIntent: Equatable, Sendable {
    /// Attack button held. A level, not an edge — a bow is drawn for as long as
    /// it is held, which is what the draw-time damage curve measures.
    public var drawing = false
    /// Whether a bow is what is equipped. False routes the same button to
    /// melee and leaves this runtime idle.
    public var hasBowEquipped = false
    /// Seconds since the previous frame, for the hold clock.
    public var deltaTime: Float = 0
    /// Block key held, a level: with Eagle Eye it zooms while aiming.
    public var zooming = false
    /// Whether the bow is out. A press while it is away only draws it.
    public var weaponDrawn = true

    public static let still = ArcheryIntent()

    public init(
        drawing: Bool = false, hasBowEquipped: Bool = false, deltaTime: Float = 0,
        zooming: Bool = false, weaponDrawn: Bool = true
    ) {
        self.drawing = drawing
        self.hasBowEquipped = hasBowEquipped
        self.deltaTime = deltaTime
        self.zooming = zooming
        self.weaponDrawn = weaponDrawn
    }
}

/// One frame of melee intent, filled from the drained camera input beside
/// `LocomotionIntent` and held across the fixed steps that frame drives.
nonisolated public struct MeleeIntent: Equatable, Sendable {
    /// One attack press, consumed by the first step that can act on it.
    public var attack = false
    /// Block key held. A level, not an edge, exactly like sprint.
    public var block = false
    /// One draw/sheath press, consumed the same way as an attack.
    public var toggleWeaponDrawn = false
    /// Attack button held, a level: a long hold turns the swing into a power attack.
    public var attackHeld = false
    /// The left attack button held, a level. Only set while the left hand attacks, with a
    /// weapon or a fist; then the block button attacks instead of blocking.
    public var leftAttackHeld = false
    /// The button of a hand that casts is held, a level. It neither swings nor blocks, but
    /// a press still draws.
    public var castHeld = false
    /// Seconds since the previous frame, for the hold clock.
    public var deltaTime: Float = 0
    /// Movement axes, which pick the power attack's direction.
    public var moveForward: Float = 0
    public var moveRight: Float = 0

    public static let still = MeleeIntent()

    public init(
        attack: Bool = false,
        block: Bool = false,
        toggleWeaponDrawn: Bool = false,
        attackHeld: Bool = false,
        deltaTime: Float = 0,
        moveForward: Float = 0,
        moveRight: Float = 0,
        leftAttackHeld: Bool = false
    ) {
        self.leftAttackHeld = leftAttackHeld
        self.attack = attack
        self.block = block
        self.toggleWeaponDrawn = toggleWeaponDrawn
        self.attackHeld = attackHeld
        self.deltaTime = deltaTime
        self.moveForward = moveForward
        self.moveRight = moveRight
    }
}
