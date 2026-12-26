import CoreGraphics
import Testing
@testable import OmniSpaceRecCore

@Suite struct GeometryTests {
    @Test(arguments: [
        (CGRect(x: 0, y: 0, width: 100, height: 50), Rect(x: 0, y: 1840, width: 100, height: 50)),
        (CGRect(x: 10.5, y: 1870, width: 1, height: 20), Rect(x: 10.5, y: 0, width: 1, height: 20)),
        // Above the main display, and left of and below it.
        (CGRect(x: 0, y: -1890, width: 3360, height: 1890), Rect(x: 0, y: 1890, width: 3360, height: 1890)),
        (CGRect(x: -2160, y: -1890, width: 2160, height: 3840), Rect(x: -2160, y: -60, width: 2160, height: 3840)),
    ])
    func convertsOrigin(cg: CGRect, expected: Rect) {
        #expect(Geometry.fromCoreGraphics(cg, mainDisplayHeight: 1890) == expected)
    }

    @Test func overlapIsZeroUnlessBothDimensionsIntersect() {
        let a = Rect(x: -10, y: -10, width: 20, height: 20)
        #expect(Geometry.overlap(a, Rect(x: 5, y: -20, width: 50, height: 13)) == (5, 3))
        #expect(Geometry.overlap(a, Rect(x: 10, y: -10, width: 5, height: 5)) == (0, 0))
        #expect(Geometry.overlap(a, Rect(x: 0, y: 40, width: 5, height: 5)) == (0, 0))
    }
}
