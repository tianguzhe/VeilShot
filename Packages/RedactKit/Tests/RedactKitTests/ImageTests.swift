import CoreImage
import ImageIO
import RedactCore
import RedactRender
@testable import RedactVision
import XCTest

final class ImageTests: XCTestCase {
    private func sample() throws -> CGImage {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 40, y: 40, width: 20, height: 20))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func channel(_ image: CGImage, _ x: Int, _ y: Int) throws -> UInt8 {
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        ctx.draw(crop, in: .unitRect)
        return try XCTUnwrap(ctx.data).load(as: UInt8.self)
    }

    func testFlipAndDisabled() throws {
        let image = try sample()
        var box = RedactionBox(CGRect(x: 0, y: 0.75, width: 0.2, height: 0.25), style: .solidBar)
        let output = try Renderer.render(image, boxes: [box])
        XCTAssertEqual(try channel(output, 10, 10), 0)
        XCTAssertEqual(try channel(output, 10, 90), 255)
        XCTAssertEqual(try channel(image, 10, 10), 255)
        box.enabled = false
        XCTAssertEqual(try channel(Renderer.render(image, boxes: [box]), 10, 10), 255)
    }

    func testStylesAndPNG() throws {
        let image = try sample()
        for style in MaskStyle.allCases {
            let output = try Renderer.render(image, boxes: [RedactionBox(.unitRect, style: style)])
            let data = try ImageCodec.encode(output)
            XCTAssertEqual(try ImageCodec.decode(data).width, 100)
            XCTAssertEqual(try ImageCodec.decode(data, maxEdge: 50).height, 50)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            // ImageIO synthesizes color space and dimensions when reading PNGs.
            XCTAssertNil(props?[kCGImagePropertyGPSDictionary])
            var offset = 8
            while offset + 12 <= data.count {
                let length = data[offset ..< offset + 4].reduce(0) { $0 * 256 + Int($1) }
                XCTAssertNotEqual(String(decoding: data[offset + 4 ..< offset + 8], as: UTF8.self), "eXIf")
                offset += 12 + length
            }
            if style == .hideText { XCTAssertEqual(try channel(output, 50, 50), 255) }
            if style == .blur { XCTAssertGreaterThan(try channel(output, 50, 50), 0) }
            if style == .pixelate { XCTAssertGreaterThan(try channel(output, 40, 40), 0) }
        }
        XCTAssertThrowsError(try ImageCodec.decode(Data([1, 2, 3])))
    }

    func testVisualRules() throws {
        let rect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        var config = RuleSet()
        let face = try XCTUnwrap(Detector.faceBox(rect, rules: config))
        XCTAssertEqual(face.rect.width, 0.65, accuracy: 0.001)
        XCTAssertEqual(face.kind, .builtin(.face))
        config.enabled.remove(.face)
        XCTAssertNil(Detector.faceBox(rect, rules: config))
        for qr in [true, false] {
            let rule: BuiltInRule = qr ? .qrCode : .barcode
            let box = try XCTUnwrap(Detector.codeBox(rect, qr: qr, rules: config))
            XCTAssertEqual(box.rect.height, 0.55, accuracy: 0.001)
            XCTAssertEqual(box.kind, .builtin(rule))
            config.enabled.remove(rule)
            XCTAssertNil(Detector.codeBox(rect, qr: qr, rules: config))
        }
    }

    func testDecorationsPreserveAdjacentColumns() throws {
        let image = try sample()
        let region = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        for style in [MaskStyle.rounded, .emoji] {
            let output = try Renderer.render(image, boxes: [RedactionBox(region, style: style)])
            for y in 0 ..< 100 {
                XCTAssertEqual(try channel(output, 24, y), 255)
                XCTAssertEqual(try channel(output, 75, y), 255)
            }
            XCTAssertLessThan(try channel(output, 50, 24), 255)
            if style == .emoji {
                let visible = try (30 ..< 70).contains { try channel(output, $0, 50) > 0 }
                XCTAssertTrue(visible)
            }
        }
    }

    /// White 400 x 120 page with a mask at x 100...300, y 40...80 and optional black neighbors.
    private func markerPage(_ neighbors: [CGRect]) throws -> (source: CGImage, output: CGImage) {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 120))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(neighbors)
        let source = try XCTUnwrap(ctx.makeImage())
        let box = RedactionBox(CGRect(x: 0.25, y: 1.0 / 3, width: 0.5, height: 1.0 / 3), style: .marker)
        let output = try Renderer.render(source, boxes: [box], color: .coral)
        try MaskVerifier.check(ImageCodec.encode(output), width: 400, height: 120, masks: [box], color: .coral)
        return (source, output)
    }

    func testMarkerReadsAsAStrokeWhereTheBackgroundIsBlank() throws {
        let output = try markerPage([]).output
        func ends(_ y: Int) throws -> (Int, Int) {
            let painted = try (0 ..< 400).filter { try channel(output, $0, y) < 250 }
            return try (XCTUnwrap(painted.first), XCTUnwrap(painted.last))
        }
        let rows = try [44, 52, 60, 68, 76].map(ends)
        XCTAssertTrue(rows.contains { $0.0 < 94 })
        XCTAssertTrue(rows.contains { $0.1 > 306 })
        // A bar has the same ends on every row. A stroke does not.
        XCTAssertGreaterThan(Set(rows.map(\.0)).count, 2)
        XCTAssertGreaterThan(Set(rows.map(\.1)).count, 2)
    }

    func testMarkerNeverPaintsOverNeighboringContent() throws {
        // Drawing coordinates start at the bottom, but this layout is vertically symmetric.
        let neighbors = [CGRect(x: 60, y: 45, width: 32, height: 30), CGRect(x: 304, y: 45, width: 40, height: 30),
                         CGRect(x: 120, y: 86, width: 150, height: 14), CGRect(x: 120, y: 20, width: 150, height: 14)]
        let page = try markerPage(neighbors)
        for area in neighbors {
            for x in stride(from: Int(area.minX), to: Int(area.maxX), by: 3) {
                for y in stride(from: Int(area.minY), to: Int(area.maxY), by: 3) {
                    XCTAssertEqual(try channel(page.output, x, y), try channel(page.source, x, y))
                }
            }
        }
    }

    func testHideTextFallsBackToOpaqueColorOnMixedBackground() throws {
        let image = try sample()
        let rect = CGRect(x: 0.3, y: 0.45, width: 0.2, height: 0.1)
        let output = try Renderer.render(image, boxes: [RedactionBox(rect, style: .hideText)], color: .mint)
        try MaskVerifier.check(ImageCodec.encode(output), width: 100, height: 100, masks: [RedactionBox(rect, style: .solidBar)], color: .mint)
    }
}

@MainActor
extension ImageTests {
    func testVisionCodes() async throws {
        var config = RuleSet()
        config.enabled = [.barcode, .qrCode]
        for (name, rule) in [("CIQRCodeGenerator", BuiltInRule.qrCode), ("CICode128BarcodeGenerator", .barcode)] {
            let filter = try XCTUnwrap(CIFilter(name: name))
            filter.setValue(Data("12345678".utf8), forKey: "inputMessage")
            let code = try XCTUnwrap(filter.outputImage)
            let scale: CGFloat = rule == .qrCode ? 12 : 5
            let target = code.transformed(by: .init(scaleX: scale, y: scale))
            let frame = target.extent.insetBy(dx: -50, dy: -50)
            let padded = target.composited(over: CIImage(color: .white).cropped(to: frame))
            let image = try XCTUnwrap(CIContext().createCGImage(padded, from: frame))
            let boxes = try await Detector.detect(image, rules: config, compact: true)
            XCTAssertTrue(boxes.contains { $0.kind == .builtin(rule) }, name)
        }
        let blank = try await Detector.detect(sample(), rules: config)
        XCTAssertTrue(blank.isEmpty)
    }
}

extension ImageTests {
    func testUndecodedMatrixAndCheckerboard() throws {
        func fixture(checker: Bool) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 260, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 260))
            context.setFillColor(gray: 0, alpha: 1)
            var seed: UInt32 = 17
            for row in 0 ..< 21 {
                for col in 0 ..< 21 {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    if checker ? (row + col).isMultiple(of: 2) : seed > UInt32.max / 2 {
                        context.fill(CGRect(x: 20 + col * 8, y: 75 + row * 8, width: 8, height: 8))
                    }
                }
            }
            return try XCTUnwrap(context.makeImage())
        }
        var rules = RuleSet()
        let sample = try fixture(checker: false)
        let boxes = MatrixCandidate.find(in: sample, rules: rules)
        XCTAssertEqual(boxes.count, 1)
        let box = try XCTUnwrap(boxes.first)
        XCTAssertEqual(box.kind, .suspectedMatrix)
        XCTAssertTrue(box.rect.applying(.init(scaleX: 300, y: 260)).contains(CGRect(x: 20, y: 75, width: 168, height: 168)))
        XCTAssertTrue(try MatrixCandidate.find(in: fixture(checker: true), rules: rules).isEmpty)
        rules.enabled.remove(.qrCode)
        XCTAssertTrue(MatrixCandidate.find(in: sample, rules: rules).isEmpty)
    }
}
