import AppKit
@testable import VeilShot
import XCTest

@MainActor
final class MonitorTests: XCTestCase {
    func testClipboard() async throws {
        let board = NSPasteboard.withUniqueName()
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { board.releaseGlobally(); defaults.removePersistentDomain(forName: suite) }
        let monitor = Monitor(board: board, defaults: defaults)
        monitor.enabled = true
        let prefs = Preferences()
        var rules = prefs.rules
        rules.custom = []
        rules.enabled = [.email]
        let image = NSImage(size: NSSize(width: 660, height: 170), flipped: false) { bounds in
            NSColor.white.setFill()
            bounds.fill()
            ("test@example.com" as NSString).draw(at: NSPoint(x: 30, y: 52), withAttributes: [.font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black])
            return true
        }
        let data = try XCTUnwrap(image.tiffRepresentation)
        func post() {
            board.clearContents()
            board.setData(data, forType: .tiff)
            monitor.tick(rules)
        }
        func waitForMonitor() async throws {
            let deadline = ContinuousClock.now + .seconds(100)
            while monitor.processing, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertFalse(monitor.processing)
        }
        post()
        try await waitForMonitor()
        XCTAssertTrue(monitor.canUndo)
        XCTAssertNotNil(board.data(forType: .png))
        XCTAssertNotNil(board.data(forType: .tiff))
        let masked = monitor.read()
        let count = board.changeCount
        monitor.tick(rules)
        XCTAssertEqual(count, board.changeCount)
        XCTAssertFalse(monitor.processing)
        monitor.undo()
        XCTAssertNotEqual(masked, monitor.read())
        XCTAssertFalse(monitor.canUndo)
        post()
        board.clearContents()
        board.setString("new", forType: .string)
        try await waitForMonitor()
        XCTAssertEqual(board.string(forType: .string), "new")
        rules.enabled = [.ipv4]
        post()
        let old = board.changeCount
        try await waitForMonitor()
        XCTAssertEqual(board.changeCount, old)
        monitor.enabled = false
        post()
        XCTAssertFalse(monitor.processing)
    }
}

extension MonitorTests {
    func testManualEditingAt1080p() async throws {
        let editor = Editor()
        var rules = Preferences().rules
        rules.custom = []
        rules.enabled = [.email, .face, .qrCode, .barcode]
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1920, pixelsHigh: 1080, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1920, height: 1080).fill()
        ("Email: test@example.com" as NSString).draw(at: NSPoint(x: 100, y: 850), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 42, weight: .regular), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        func waitUntilReady() async throws {
            let deadline = ContinuousClock.now + .seconds(100)
            while editor.busy, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertNil(editor.error)
            XCTAssertEqual(editor.output?.width, 1920)
            XCTAssertEqual(editor.output?.height, 1080)
        }
        for _ in 0 ..< 4 {
            let start = ContinuousClock.now
            editor.load(data, rules: rules, mode: .normal)
            try await waitUntilReady()
            print("1080p preview:", start.duration(to: .now))
            XCTAssertEqual(editor.count, 1)
        }
        let detected = try XCTUnwrap(editor.boxes.first)
        XCTAssertGreaterThan(detected.rect.minY, 0.7)
        editor.add(CGRect(x: 0.2, y: 0.3, width: 0.2, height: 0.1))
        try await waitUntilReady()
        XCTAssertEqual(editor.count, 2)
        editor.hovered = detected.id
        let previous = try XCTUnwrap(editor.preview)
        for _ in 0 ..< 5 {
            editor.toggle(detected.id)
            XCTAssertTrue(editor.preview === previous)
            XCTAssertTrue(editor.busy)
            XCTAssertFalse(editor.loading)
            XCTAssertNil(editor.output)
            XCTAssertNil(editor.png)
            XCTAssertFalse(editor.canExport)
            XCTAssertEqual(editor.boxes.first?.id, detected.id)
            XCTAssertEqual(editor.hovered, detected.id)
        }
        try await waitUntilReady()
        XCTAssertEqual(editor.count, 1)
        editor.changeStyle(.pixelate)
        try await waitUntilReady()
        XCTAssertEqual(editor.boxes.last?.style, .pixelate)
        editor.setMode(.secure)
        XCTAssertNil(editor.png)
        try await waitUntilReady()
        XCTAssertTrue(editor.canExport)
        XCTAssertEqual(editor.count, 2)
        XCTAssertTrue(editor.boxes.allSatisfy { $0.style == .solidBar && $0.enabled })
        editor.toggle(detected.id)
        editor.changeStyle(.blur)
        XCTAssertEqual(editor.count, 2)
        XCTAssertTrue(editor.boxes.allSatisfy { $0.style == .solidBar })
        let previousSecure = try XCTUnwrap(editor.preview)
        editor.changeStyle(.rounded)
        editor.changeColor(.mint)
        XCTAssertTrue(editor.preview === previousSecure)
        XCTAssertFalse(editor.canExport)
        try await waitUntilReady()
        XCTAssertTrue(editor.boxes.allSatisfy { $0.style == .rounded })
        XCTAssertEqual(editor.color, .mint)
        XCTAssertTrue(editor.canExport)
        let manual = try XCTUnwrap(editor.boxes.first { $0.kind == .manual })
        editor.setMode(.extreme)
        try await waitUntilReady()
        XCTAssertEqual(editor.boxes.first { $0.id == manual.id }?.rect, manual.rect)
        let line = try XCTUnwrap(editor.boxes.first { $0.id == detected.id })
        XCTAssertFalse(detected.textLine.isEmpty)
        XCTAssertTrue(line.rect.contains(detected.textLine))
        XCTAssertTrue(line.rect.contains(detected.rect))
        XCTAssertLessThan(line.rect.width, 0.5)
        editor.setMode(.normal)
        try await waitUntilReady()
        XCTAssertEqual(editor.boxes.first?.rect, detected.rect)
        editor.toggle(detected.id)
        editor.reset()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(editor.hovered)
        XCTAssertNil(editor.preview)
        XCTAssertNil(editor.png)
        XCTAssertNil(editor.source)
        XCTAssertNil(editor.output)
        XCTAssertTrue(editor.boxes.isEmpty)
    }
}
