import CoreGraphics
import Foundation
import RedactCore
import RedactRender
@testable import RedactVision
import XCTest

private actor ResidualScanner {
    var calls = 0
    let residual: RedactionBox
    init(_ residual: RedactionBox) { self.residual = residual }
    func scan(_ image: CGImage) throws -> [RedactionBox] {
        calls += 1
        let first = RedactionBox(CGRect(x: 0, y: 0.72, width: 0.16, height: 0.2), style: .solidBar)
        try MaskVerifier.check(ImageCodec.encode(image), width: image.width, height: image.height, masks: [first], color: .black)
        if calls == 1 { return [residual] }
        var final = residual
        final.style = .solidBar
        try MaskVerifier.check(ImageCodec.encode(image), width: image.width, height: image.height, masks: [final], color: .black)
        return []
    }
}

@MainActor
final class ProtectionTests: XCTestCase {
    private func sample() throws -> CGImage {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 173, height: 301, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0.7, green: 0.3, blue: 0.8, alpha: 0.5)
        ctx.fill(CGRect(x: 0, y: 0, width: 173, height: 301))
        return try XCTUnwrap(ctx.makeImage())
    }

    func testSecondPassSeesRenderedPixelsAndRepairsResidual() async throws {
        let image = try sample()
        let residual = RedactionBox(CGRect(x: 0.71, y: 0, width: 0.29, height: 0.13), kind: .builtin(.password), style: .blur)
        let scanner = ResidualScanner(residual)
        var initial = RedactionBox(CGRect(x: 0, y: 0.72, width: 0.16, height: 0.2), kind: .custom(UUID()), style: .pixelate)
        initial.enabled = false
        let result = try await RedactionPipeline.run(image, mode: .secure, color: .black, edits: [initial]) { try await scanner.scan($0) }
        let calls = await scanner.calls
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(result.repaired, [residual.id])
        XCTAssertTrue(result.masks.allSatisfy { $0.style == .solidBar && $0.enabled })
        XCTAssertTrue(result.masks[0].rect.contains(initial.rect))
        XCTAssertGreaterThan(result.masks[0].rect.width, initial.rect.width)
        XCTAssertNotNil(result.png)
    }

    func testUnresolvedAndFailedRescanBlockExport() async throws {
        let image = try sample()
        do {
            _ = try await RedactionPipeline.run(image, mode: .secure, color: .white, edits: []) { _ in throw ImageError.input }
            XCTFail("Should block")
        } catch ImageError.input {}
        do {
            _ = try await RedactionPipeline.run(image, mode: .secure, color: .white, edits: []) { _ in
                [RedactionBox(.null, style: .blur)]
            }
            XCTFail("Invalid geometry must fail closed")
        } catch ProtectionError.invalidArea {}
        let scan = ShiftingScanner()
        do {
            _ = try await RedactionPipeline.run(image, mode: .secure, color: .navy, edits: []) { _ in await scan.next() }
            XCTFail("Exceeded repair budget")
        } catch ProtectionError.unresolved {}
    }

    func testExtremeUsesIndividualTextLinesOnly() throws {
        let engine = try RuleEngine(RuleSet())
        let short = CGRect(x: 0.12, y: 0.72, width: 0.32, height: 0.06)
        let long = CGRect(x: 0.22, y: 0.52, width: 0.62, height: 0.06)
        let first = try XCTUnwrap(engine.boxes(in: "Email: sample@example.org", line: short).first)
        let second = try XCTUnwrap(engine.boxes(in: "Contact email: another@example.org", line: long).first)
        let face = RedactionBox(CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), kind: .builtin(.face), style: .blur)
        let code = RedactionBox(CGRect(x: 0.6, y: 0.1, width: 0.2, height: 0.2), kind: .builtin(.qrCode), style: .blur)
        let edits = [first, second, face, code]
        let secure = try ProtectionMode.secure.masks(for: edits, width: 1200, height: 800)
        let extreme = try ProtectionMode.extreme.masks(for: edits, width: 1200, height: 800)
        for (index, line) in [short, long].enumerated() {
            let mask = extreme[index].rect
            XCTAssertTrue(mask.contains(line))
            XCTAssertGreaterThan(mask.width, secure[index].rect.width)
            XCTAssertGreaterThan(mask.minX, 0)
            XCTAssertLessThan(mask.maxX, 1)
        }
        XCTAssertLessThan(extreme[0].rect.width, extreme[1].rect.width)
        XCTAssertEqual(extreme[2].rect, secure[2].rect)
        XCTAssertEqual(extreme[3].rect, secure[3].rect)
    }

    func testExtremeAllColorsPNGAndTIFF() async throws {
        let image = try sample()
        let selection = RedactionBox(CGRect(x: 0.123, y: 0.277, width: 0.172, height: 0.65), style: .hideText)
        let secure = try ProtectionMode.secure.masks(for: [selection], width: image.width, height: image.height)
        for color in BarColor.allCases {
            let result = try await RedactionPipeline.run(image, mode: .extreme, color: color, edits: [selection]) { _ in [] }
            let mask = try XCTUnwrap(result.masks.first)
            XCTAssertEqual(mask.rect, secure.first?.rect)
            XCTAssertGreaterThan(mask.rect.minX, 0)
            XCTAssertLessThan(mask.rect.maxX, 1)
            XCTAssertEqual(result.image.width, image.width)
            XCTAssertEqual(result.image.height, image.height)
            let payload = try result.clipboardData()
            for data in [payload.png, payload.tiff] {
                try MaskVerifier.check(data, width: 173, height: 301, masks: result.masks, color: color)
                XCTAssertThrowsError(try MaskVerifier.check(data, width: 173, height: 301, masks: result.masks, color: color == .white ? .black : .white))
            }
        }
    }

    func testSinglePixelLeakFails() throws {
        let target = RedactionBox(.unitRect, style: .solidBar)
        for alpha: CGFloat in [0, 1] {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setBlendMode(.copy)
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
            ctx.setFillColor(gray: 1, alpha: alpha)
            ctx.fill(CGRect(x: 9, y: 0, width: 1, height: 1))
            let bytes = try ImageCodec.encode(XCTUnwrap(ctx.makeImage()))
            XCTAssertThrowsError(try MaskVerifier.check(bytes, width: 10, height: 10, masks: [target], color: .black))
        }
    }

    func testOpaqueStylesVerifyWithOverlapsAndTransparentSource() async throws {
        let image = try sample()
        for color in BarColor.allCases {
            let boxes = [
                RedactionBox(CGRect(x: 0, y: 0.7, width: 0.8, height: 0.3), style: .rounded),
                RedactionBox(CGRect(x: 0.2, y: 0.55, width: 0.8, height: 0.2), style: .marker),
                RedactionBox(CGRect(x: 0.25, y: 0.2, width: 0.2, height: 0.4), style: .rounded),
            ]
            let result = try await RedactionPipeline.run(image, mode: .secure, color: color, edits: boxes) { _ in [] }
            XCTAssertEqual(result.masks.map(\.style), [.rounded, .marker, .rounded])
            _ = try result.clipboardData()
        }
        for mode in [ProtectionMode.secure, .extreme] {
            for style in [MaskStyle.emoji, .hideText, .blur, .pixelate] {
                XCTAssertEqual(mode.resolvedStyle(style), .solidBar)
            }
        }
    }

    func testEmptyAndNormal() async throws {
        let image = try sample()
        var rules = RuleSet()
        rules.enabled = []
        let secure = try await RedactionPipeline.process(image, rules: rules)
        XCTAssertNil(secure.png)
        XCTAssertThrowsError(try secure.clipboardData())
        var edits = MaskStyle.allCases.map { RedactionBox(.unitRect, style: $0) }
        edits[0].enabled = false
        let normal = try await RedactionPipeline.run(image, mode: .normal, color: .black, edits: edits) { _ in throw ImageError.input }
        XCTAssertEqual(normal.masks.map(\.style), MaskStyle.allCases)
        XCTAssertFalse(normal.masks[0].enabled)
        XCTAssertNotNil(normal.png)
    }
}

private actor ShiftingScanner {
    var x: CGFloat = 0
    func next() -> [RedactionBox] {
        defer { x += 0.25 }
        return [RedactionBox(CGRect(x: x, y: 0, width: 0.1, height: 0.1), style: .solidBar)]
    }
}
