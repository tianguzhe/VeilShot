@testable import VeilShot
import XCTest

final class MarginTests: XCTestCase {
    func testNotesStayAtTheirTargetWhenThereIsRoom() throws {
        let tops = try XCTUnwrap(MarginLayout.tops(for: [50, 200], row: 30, height: 300))
        XCTAssertEqual(tops, [35, 185])
    }

    func testCrowdedNotesNeitherOverlapNorLeaveTheMargin() throws {
        for targets in [[5, 6, 7, 8], [292, 295, 298, 300], [100, 101, 102, 299]] as [[CGFloat]] {
            let tops = try XCTUnwrap(MarginLayout.tops(for: targets, row: 30, height: 300))
            XCTAssertGreaterThanOrEqual(tops[0], 0)
            XCTAssertLessThanOrEqual(try XCTUnwrap(tops.last) + 30, 300)
            for (above, below) in zip(tops, tops.dropFirst()) { XCTAssertGreaterThanOrEqual(below - above, 30) }
        }
    }

    func testOverfullMarginFallsBackToAList() {
        XCTAssertNil(MarginLayout.tops(for: Array(repeating: 10, count: 11), row: 30, height: 300))
        XCTAssertEqual(MarginLayout.tops(for: [], row: 30, height: 300), [])
    }

    func testImageFrameKeepsAspectRatioAndIsCentered() {
        let frame = MarginLayout.fitted(CGSize(width: 400, height: 100), in: CGRect(x: 20, y: 10, width: 200, height: 200))
        XCTAssertEqual(frame, CGRect(x: 20, y: 85, width: 200, height: 50))
    }
}
