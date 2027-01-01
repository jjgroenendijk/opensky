// The inverse MDCT (modified discrete cosine transform) for one block size.
// `count` coefficients X[k] give 2 * count samples:
//   y[n] = -sum of X[k] * cos(pi / count * (n + 0.5 + count / 2) * (k + 0.5))
// It runs on a complex FFT of count / 2 points.

import Foundation

nonisolated struct WMAInverseTransform: Sendable {
    let count: Int
    private let half: Int
    private let twiddleCos: [Float]
    private let twiddleSin: [Float]
    private let rootCos: [Float]
    private let rootSin: [Float]
    private let reversed: [Int]

    /// `count` must be a power of two, 4 or more.
    init(count: Int) {
        let half = count / 2
        self.count = count
        self.half = half
        let twiddles = (0 ..< half).map { 2 * Double.pi * (Double($0) + 0.125) / Double(2 * count) }
        twiddleCos = twiddles.map { Float(cos($0)) }
        twiddleSin = twiddles.map { Float(sin($0)) }
        let roots = (0 ..< half / 2).map { 2 * Double.pi * Double($0) / Double(half) }
        rootCos = roots.map { Float(cos($0)) }
        rootSin = roots.map { Float(sin($0)) }
        let bits = half.trailingZeroBitCount
        reversed = (0 ..< half).map { index in
            (0 ..< bits).reduce(0) { $0 | (index >> $1 & 1) << (bits - 1 - $1) }
        }
    }
}

nonisolated extension WMAInverseTransform {
    /// Writes the 2 * count samples for `coefficients[0 ..< count]` into `output`.
    func transform(_ coefficients: [Float], into output: inout [Float]) {
        var real = [Float](repeating: 0, count: half)
        var imaginary = real
        for index in 0 ..< half {
            let even = coefficients[2 * index]
            let odd = coefficients[count - 1 - 2 * index]
            let target = reversed[index]
            real[target] = even * twiddleCos[index] + odd * twiddleSin[index]
            imaginary[target] = odd * twiddleCos[index] - even * twiddleSin[index]
        }
        transformFourier(&real, &imaginary)
        unfold(real, imaginary, into: &output)
    }

    /// Turns the FFT result into the cosine sums, and mirrors them into the four
    /// quarters of the output.
    private func unfold(_ real: [Float], _ imaginary: [Float], into output: inout [Float]) {
        for index in 0 ..< half {
            let low = real[index] * twiddleCos[index] + imaginary[index] * twiddleSin[index]
            let high = real[index] * twiddleSin[index] - imaginary[index] * twiddleCos[index]
            place(low, at: 2 * index, in: &output)
            place(high, at: count - 1 - 2 * index, in: &output)
        }
    }

    @inline(__always)
    private func place(_ value: Float, at index: Int, in output: inout [Float]) {
        output[count + half - 1 - index] = value
        if index >= half {
            output[index - half] = -value
        } else {
            output[index + count + half] = value
        }
    }

    private func transformFourier(_ real: inout [Float], _ imaginary: inout [Float]) {
        var span = 1
        while span < half {
            let step = half / (2 * span)
            for start in stride(from: 0, to: half, by: 2 * span) {
                for offset in 0 ..< span {
                    let cosine = rootCos[offset * step]
                    let sine = rootSin[offset * step]
                    let low = start + offset
                    let high = low + span
                    let turnedReal = real[high] * cosine + imaginary[high] * sine
                    let turnedImaginary = imaginary[high] * cosine - real[high] * sine
                    real[high] = real[low] - turnedReal
                    imaginary[high] = imaginary[low] - turnedImaginary
                    real[low] += turnedReal
                    imaginary[low] += turnedImaginary
                }
            }
            span *= 2
        }
    }
}
