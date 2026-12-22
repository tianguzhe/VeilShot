import AppKit
import SwiftUI
@testable import VeilShot
import XCTest

@MainActor
final class HighlightTests: XCTestCase {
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
