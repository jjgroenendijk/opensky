// The inverse MDCT (modified discrete cosine transform) for one block size.
// `count` coefficients X[k] give 2 * count samples:
//   y[n] = -sum of X[k] * cos(pi / count * (n + 0.5 + count / 2) * (k + 0.5))
// It runs on a complex Fourier transform of count / 2 points.

import Accelerate

/// The working arrays of a transform, kept between blocks so that none is made per block.
nonisolated struct WMATransformBuffers {
    fileprivate var real: [Float] = []
    fileprivate var imaginary: [Float] = []
    fileprivate var turnedReal: [Float] = []
    fileprivate var turnedImaginary: [Float] = []
    /// The result: 2 * count samples at the start.
    fileprivate(set) var samples: [Float]

    init(frameLength: Int) {
        samples = Array(repeating: 0, count: 2 * frameLength)
    }

    fileprivate mutating func fit(_ count: Int) {
        guard real.count != count else { return }
        real = Array(repeating: 0, count: count)
        imaginary = real
        turnedReal = real
        turnedImaginary = real
    }
}

nonisolated struct WMAInverseTransform {
    let count: Int
    private let half: Int
    private let cosines: [Float]
    private let sines: [Float]
    private let fourier: vDSP.DiscreteFourierTransform<Float>

    /// `count` must be a power of two, 32 or more.
    init(count: Int) throws {
        let half = count / 2
        self.count = count
        self.half = half
        let angles = (0 ..< half).map { Double.pi * (Double($0) + 0.125) / Double(count) }
        cosines = angles.map { Float(cos($0)) }
        sines = angles.map { Float(sin($0)) }
        fourier = try vDSP.DiscreteFourierTransform(
            count: half, direction: .forward, transformType: .complexComplex, ofType: Float.self
        )
    }

    /// Writes the samples of `coefficients[0 ..< count]` into `buffers.samples`.
    func transform(_ coefficients: [Float], _ buffers: inout WMATransformBuffers) {
        buffers.fit(half)
        for index in 0 ..< half {
            let even = coefficients[2 * index]
            let odd = coefficients[count - 1 - 2 * index]
            buffers.real[index] = even * cosines[index] + odd * sines[index]
            buffers.imaginary[index] = odd * cosines[index] - even * sines[index]
        }
        fourier.transform(
            inputReal: buffers.real, inputImaginary: buffers.imaginary,
            outputReal: &buffers.turnedReal, outputImaginary: &buffers.turnedImaginary
        )
        unfold(&buffers)
    }

    /// Turns the Fourier result into the cosine sums, and mirrors them into the four
    /// quarters of the samples.
    private func unfold(_ buffers: inout WMATransformBuffers) {
        let quarter = half / 2
        for index in 0 ..< half {
            let real = buffers.turnedReal[index]
            let imaginary = buffers.turnedImaginary[index]
            let low = real * cosines[index] + imaginary * sines[index]
            let high = real * sines[index] - imaginary * cosines[index]
            let lowPlace = 2 * index
            let highPlace = count - 1 - lowPlace
            buffers.samples[count + half - 1 - lowPlace] = low
            buffers.samples[count + half - 1 - highPlace] = high
            if index < quarter {
                buffers.samples[lowPlace + count + half] = low
                buffers.samples[highPlace - half] = -high
            } else {
                buffers.samples[lowPlace - half] = -low
                buffers.samples[highPlace + count + half] = high
            }
        }
    }
}
