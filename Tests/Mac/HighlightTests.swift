import AppKit
import SwiftUI
@testable import VeilShot
import XCTest

@MainActor
final class HighlightTests: XCTestCase {
    func testPackagedIdentity() throws {
        let name = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String)
        let url = try XCTUnwrap(Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: "icns"))
        let icon = try XCTUnwrap(NSImage(contentsOf: url))
        XCTAssertFalse(icon.representations.isEmpty)
        let app = try XCTUnwrap(Bundle(identifier: "app.veilshot.mac"))
        XCTAssertNotNil(app.url(forResource: "Assets", withExtension: "car"))
    }

    func testWelcomeExampleUsesDetectionAndVerifiedExport() async throws {
        let editor = Editor()
        editor.loadExample(rules: .init(), mode: .secure)
        XCTAssertFalse(editor.canExport)
        let timeout = ContinuousClock.now + .seconds(110)
        while editor.busy, ContinuousClock.now < timeout { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertNil(editor.error)
        XCTAssertTrue(editor.canExport)
        XCTAssertTrue(editor.boxes.contains { $0.kind == .builtin(.phoneCN) })
        XCTAssertTrue(editor.boxes.contains { $0.kind == .builtin(.email) })
        XCTAssertTrue(editor.boxes.contains { $0.kind == .builtin(.tracking) })
        editor.reset()
        XCTAssertNil(editor.preview)
    }

    func testMenuHighlightSpansEachRowWithoutResizing() throws {
        for item in Page.allCases {
            for appearance in [ColorScheme.light, .dark] {
                func draw(_ active: Bool) throws -> NSBitmapImageRep {
                    let content = MenuDestinationLabel(item: item, highlighted: active)
                        .frame(width: 240).background(Color(nsColor: .windowBackgroundColor))
                        .environment(\.colorScheme, appearance)
                    let renderer = ImageRenderer(content: content)
                    return try NSBitmapImageRep(cgImage: XCTUnwrap(renderer.cgImage))
                }
                let initial = try draw(false)
                let hover = try draw(true)
                XCTAssertEqual(initial.pixelsWide, hover.pixelsWide)
                XCTAssertEqual(initial.pixelsHigh, hover.pixelsHigh)
                for x in [5, 120, 235] {
                    let y = initial.pixelsHigh / 2
                    let inactive = try XCTUnwrap(initial.colorAt(x: x, y: y))
                    let active = try XCTUnwrap(hover.colorAt(x: x, y: y))
                    XCTAssertNotEqual(inactive, active)
                }
            }
        }
    }
}
