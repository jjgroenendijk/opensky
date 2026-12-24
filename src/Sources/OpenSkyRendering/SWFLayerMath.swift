// The arithmetic of the SWF layer's offscreen pictures: the weights of a blur, the pixels a
// draw covers, and the place each picture gets in the shared texture.

import simd

/// The weights of a box blur that runs `passes` times, from the middle outwards. The box is a
/// whole number of pixels wide. A blur wider than the limit takes its samples further apart.
nonisolated struct SWFBoxKernel: Hashable, Sendable {
    /// The most weights on one side of the middle.
    static let limit = 71

    let half: [Float]
    /// Pixels between two samples.
    let step: Float

    /// Pixels from the middle to the last sample.
    var reach: Float {
        Float(half.count - 1) * step
    }

    init(width: Float, passes: Int) {
        let edge = width.isFinite ? max(0, (width.rounded(.down) - 1) / 2) : 0
        step = max(1, edge * Float(passes) / Float(Self.limit))
        let inner = Int(edge / step)
        let part = edge / step - Float(inner)
        let side = part > 0 ? [part] : []
        let box = side + Array(repeating: Float(1), count: 2 * inner + 1) + side
        var line: [Float] = [1]
        if box.count > 1 {
            for _ in 0 ..< max(1, passes) {
                line = Self.convolved(line, box)
            }
        }
        let kept = Array(line[(line.count / 2)...].prefix(Self.limit + 1))
        let sum = kept[0] + 2 * kept.dropFirst().reduce(0, +)
        half = kept.map { $0 / sum }
    }

    private static func convolved(_ line: [Float], _ box: [Float]) -> [Float] {
        var result = [Float](repeating: 0, count: line.count + box.count - 1)
        for (index, value) in line.enumerated() {
            for (offset, weight) in box.enumerated() {
                result[index + offset] += value * weight
            }
        }
        return result
    }
}

/// A box of pixels.
nonisolated struct SWFPixelBox: Equatable, Sendable {
    var low: SIMD2<Float>
    var high: SIMD2<Float>

    static func around(_ points: some Sequence<SIMD2<Float>>) -> Self? {
        points.reduce(nil) { box, point in
            guard let box else { return Self(low: point, high: point) }
            return Self(low: simd_min(box.low, point), high: simd_max(box.high, point))
        }
    }

    func union(_ other: Self?) -> Self {
        guard let other else { return self }
        return Self(low: simd_min(low, other.low), high: simd_max(high, other.high))
    }

    /// Whole pixels, `margin` larger on each side, and nothing further than `margin` outside
    /// the view. Nil when nothing is left.
    func pixels(margin: Float, view: SIMD2<Float>) -> Self? {
        let limit = SIMD2<Float>(repeating: margin)
        let first = simd_max((low - margin).rounded(.down), -limit.rounded(.up))
        let last = simd_min((high + margin).rounded(.up), (view + limit).rounded(.up))
        guard last.x > first.x, last.y > first.y else { return nil }
        return Self(low: first, high: last)
    }
}

/// Places boxes in rows, from the top left. A full texture places nothing more.
nonisolated struct SWFLayerPacker: Equatable, Sendable {
    let size: SIMD2<Int>
    private(set) var isFull = false
    private var next = SIMD2<Int>.zero
    private var rowHeight = 0

    init(size: SIMD2<Int>) {
        self.size = size
    }

    mutating func place(_ box: SIMD2<Int>) -> SIMD2<Int>? {
        var spot = next
        var height = rowHeight
        if spot.x + box.x > size.x {
            spot = SIMD2(0, spot.y + rowHeight)
            height = 0
        }
        guard box.x <= size.x, spot.y + box.y <= size.y else {
            isFull = true
            return nil
        }
        next = SIMD2(spot.x + box.x, spot.y)
        rowHeight = max(height, box.y)
        return spot
    }
}
