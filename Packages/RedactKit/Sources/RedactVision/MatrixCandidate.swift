import CoreGraphics
import RedactCore

/// Conservative fallback for isolated, axis-aligned code-like graphics that
/// Vision could not decode. Does not treat these as verified QR payloads.
enum MatrixCandidate {
    static func find(in image: CGImage, rules: RuleSet) -> [RedactionBox] {
        guard rules.enabled.contains(.qrCode) else { return [] }
        let scale = min(1, 1200.0 / Double(max(image.width, image.height)))
        let w = Int(Double(image.width) * scale), h = Int(Double(image.height) * scale)
        guard min(w, h) >= 64, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let buffer = ctx.data else { return [] }
        defer { withExtendedLifetime(ctx) {} }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = buffer.assumingMemoryBound(to: UInt8.self)
        let stride = ctx.bytesPerRow

        func transitions(start: Int, step: Int, count: Int) -> Int {
            var total = 0
            var previous = Int(pixels[start])
            for index in 1 ..< count {
                let next = Int(pixels[start + index * step])
                if abs(previous - next) > 150 {
                    total += 1
                    if total == 4 { break }
                }
                previous = next
            }
            return total
        }

        // Both axes must contain a continuous band of alternating modules.
        let rows = bands(h) { transitions(start: $0 * stride, step: 1, count: w) >= 4 }
        var output: [RedactionBox] = []
        for y in rows {
            let columns = bands(w) { transitions(start: y.lowerBound * stride + $0, step: stride, count: y.count) >= 4 }
            for x in columns where abs(x.count - y.count) <= max(2, x.count / 40) {
                guard isGrid(pixels, stride, x, y) else { continue }
                let rect = CGRect(x: CGFloat(x.lowerBound) / CGFloat(w), y: CGFloat(y.lowerBound) / CGFloat(h), width: CGFloat(x.count) / CGFloat(w), height: CGFloat(y.count) / CGFloat(h))
                output.append(RedactionBox(rect.flippedUnit.expanded(0.05), kind: .suspectedMatrix, style: rules.style))
            }
        }
        return output
    }

    private static func bands(_ length: Int, active: (Int) -> Bool) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        for i in 0 ... length where i == length || !active(i) {
            if i - start >= 64 { result.append(start ..< i) }
            start = i + 1
        }
        return result
    }

    /// Test QR module counts (21, 25, ...) using uniform cell interiors and
    /// irregular, roughly balanced changes between neighbors. Stripes, text
    /// and regular checkerboards should not trigger this fallback.
    private static func isGrid(_ pixels: UnsafePointer<UInt8>, _ rowBytes: Int, _ x: Range<Int>, _ y: Range<Int>) -> Bool {
        for side in stride(from: 21, through: min(177, min(x.count, y.count) / 3), by: 4) {
            var above = [Bool](repeating: false, count: side)
            var dark = 0, changes = 0, noisy = 0
            let total = side * side
            for row in 0 ..< side {
                var left = false
                let cy = y.lowerBound + (2 * row + 1) * y.count / (2 * side)
                for col in 0 ..< side {
                    let cx = x.lowerBound + (2 * col + 1) * x.count / (2 * side)
                    let pos = cy * rowBytes + cx
                    let value = Int(pixels[pos])
                    let black = value < 128
                    let dx = max(1, x.count / (side * 4)), dy = max(1, y.count / (side * 4)) * rowBytes
                    if (50 ... 205).contains(value) || abs(Int(pixels[pos - dx - dy]) - value) > 32 || abs(Int(pixels[pos + dx + dy]) - value) > 32 { noisy += 1 }
                    if black { dark += 1 }
                    if row > 0, above[col] != black { changes += 1 }
                    if col > 0, left != black { changes += 1 }
                    left = black
                    above[col] = black
                }
                if noisy > total / 25 { break }
            }
            if noisy <= total / 25, (total / 3 ... total * 2 / 3).contains(dark),
               (total * 2 / 3 ... total * 4 / 3).contains(changes) { return true }
        }
        return false
    }
}
