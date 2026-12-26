import CoreGraphics
import Testing

@testable import OmniSpaceParkCore

@Suite struct ReachTests {
    @Test(arguments: [
        (rect(3260, 500, 800, 600), true), (rect(3261, 500, 800, 600), false),
        // A small window needs its full width or height in view.
        (rect(3300, 500, 60, 600), true), (rect(3301, 500, 60, 600), false),
        (rect(500, 30, 800, 60), true), (rect(500, 29, 800, 60), false),
        // The area behind the menu bar does not count.
        (rect(500, -470, 800, 600), true), (rect(500, -471, 800, 600), false),
        (rect(9000, 9000, 800, 600), false),
    ])
    func oneDisplay(window: CGRect, isReachable: Bool) {
        #expect([center].reach(window) == isReachable)
    }

    @Test func piecesOnTwoDisplaysAreNotAddedUp() {
        #expect(!desk.reach(rect(3300, 500, 120, 600)))
    }

    /// Such a window is not lost, but `parktest` can still hide it if it is wholly in view.
    @Test func aSmallWindowAcrossTwoDisplaysIsInView() {
        #expect(desk.haveInView(rect(3300, 500, 120, 600)))
        #expect(!desk.haveInView(rect(3300, 0, 120, 600)))
        #expect(![center, parking].haveInView(rect(5200, 2000, 120, 600)))
    }

    @Test func onlyOurParkingDisplayIsInvisible() {
        let window = rect(5200, 2000, 800, 600)
        #expect(![center, parking].reach(window))
        for (vendor, product) in [(ParkingDisplay.vendor, 1), (1, ParkingDisplay.product), (0x756E_6B6E, 0)] {
            var other = parking
            other.vendor = vendor
            other.product = product
            #expect([center, other].reach(window))
        }
        // The top bit of a real 16-bit vendor number is always 0.
        #expect(ParkingDisplay.vendor & 0x8000 != 0)
    }

    @Test func target() {
        var parkingIsMain = parking
        parkingIsMain.isMain = true
        var center = center
        #expect([right, center].target == center)
        center.isMain = false
        #expect([parkingIsMain, right, center].target == center)
        #expect([parkingIsMain].target == nil)
    }

    @Test func convertsFromAppKit() {
        // The usable area of a display above the main one, as macOS gave it on a real desk.
        #expect(rect(0, 1890, 3360, 1860).fromAppKit(mainDisplayHeight: 1890) == rect(0, -1860, 3360, 1860))
    }
}

@Suite struct KindTests {
    @Test(arguments: [
        ("AXStandardWindow", false, false, false, .ordinary),
        ("AXStandardWindow", false, true, false, .fullscreen),
        ("AXDialog", false, false, false, .other),
        ("AXUnknown", false, false, false, .other),
        (nil, false, false, false, .other),
        // macOS can call a window a dialog while it is minimized or its application is hidden.
        ("AXStandardWindow", true, false, false, .minimized),
        ("AXDialog", true, false, false, .minimized),
        ("AXDialog", false, false, true, .ordinary),
        ("AXUnknown", false, false, true, .other),
    ] as [(String?, Bool, Bool, Bool, AppWindow.Kind)])
    func kind(subrole: String?, isMinimized: Bool, isFullscreen: Bool, isHidden: Bool, expected: AppWindow.Kind) {
        #expect(AppWindow.Kind(
            subrole: subrole, isMinimized: isMinimized, isFullscreen: isFullscreen,
            inHiddenApplication: isHidden) == expected)
    }
}

@Suite struct PlacementTests {
    @Test func startsAgainWhenThereIsNoRoom() {
        var placement = Placement(area: rect(0, 30, 1000, 800))
        let size = CGSize(width: 900, height: 740)
        #expect((0..<5).map { _ in placement.place(size).origin } == [
            CGPoint(x: 0, y: 30), CGPoint(x: 30, y: 60), CGPoint(x: 60, y: 90), CGPoint(x: 90, y: 90), CGPoint(x: 0, y: 30),
        ])
    }

    /// The last one has no room for two steps, but for one.
    @Test func keepsTheTitleBarsOfSmallerWindowsInView() {
        var placement = Placement(area: rect(0, 0, 1000, 800))
        let sizes = [CGSize(width: 400, height: 400), CGSize(width: 600, height: 800), CGSize(width: 960, height: 760)]
        #expect(sizes.map { placement.place($0).origin } == [.zero, CGPoint(x: 30, y: 0), CGPoint(x: 30, y: 30)])
    }

    /// Its title bar is in view at the right of the first one in front, and at the left of the second one, but not
    /// beside both.
    @Test func countsEveryWindowInFront() {
        var placement = Placement(area: rect(0, 0, 100, 60))
        #expect(placement.place(CGSize(width: 100, height: 60)) == rect(0, 0, 100, 60))
        #expect(placement.place(CGSize(width: 70, height: 60)) == rect(30, 0, 70, 60))
        #expect(placement.place(CGSize(width: 40, height: 60)) == rect(60, 0, 40, 60))
        #expect(placement.place(CGSize(width: 60, height: 60)) == rect(0, 0, 60, 60))
    }

    /// Only its last few points have room to go lower.
    @Test func usesTheRoomThatIsLeft() {
        var placement = Placement(area: rect(0, 0, 1000, 800))
        for size in [CGSize(width: 400, height: 400), CGSize(width: 600, height: 800), CGSize(width: 960, height: 760)] {
            _ = placement.place(size)
        }
        var other = placement
        #expect(placement.place(CGSize(width: 1000, height: 741)).origin == CGPoint(x: 0, y: 59))
        #expect(other.place(CGSize(width: 1000, height: 743)).origin == CGPoint(x: 0, y: 57))
    }

    /// No place on the diagonal is left for the last one, but one straight below the first.
    @Test func leavesEveryTitleBarAPiece() {
        var placement = Placement(area: rect(0, 0, 1000, 800))
        let sizes = [(940, 400), (1000, 760), (940, 765), (940, 735), (970, 735)]
        let places = sizes.map { placement.place(CGSize(width: $0.0, height: $0.1)) }
        #expect(places[4].origin == CGPoint(x: 0, y: 45), "\(places)")
    }

    /// Each one covers a part of all title bars before it. The time and the memory must not multiply.
    @Test(.timeLimit(.minutes(1)), arguments: [
        CGSize(width: 1000, height: 800), CGSize(width: 1400, height: 1860), CGSize(width: 300, height: 200),
        CGSize(width: 5000, height: 5000),
    ])
    func placesManyWindows(_ size: CGSize) {
        let area = rect(0, 30, 3360, 1860)
        var placement = Placement(area: area)
        for index in 0..<300 {
            // Of slightly different sizes, too.
            let frame = placement.place(CGSize(width: size.width + CGFloat(index % 7) * 45, height: size.height))
            #expect(area.contains(frame))
        }
    }

    @Test func makesALargeWindowJustFit() {
        var placement = Placement(area: rect(0, 30, 1000, 800))
        #expect(placement.place(CGSize(width: 1200, height: 500)) == rect(0, 30, 1000, 500))
        #expect(placement.place(CGSize(width: 400, height: 900)) == rect(30, 30, 400, 800))
    }
}

@Suite struct GatherOptionsTests {
    @Test func readsOptions() throws {
        #expect(try GatherOptions([]) == GatherOptions())
        let options = try GatherOptions(["--force", "--all", "--dry-run"])
        #expect(options.force && options.all && options.dryRun && !options.version)
        #expect(try GatherOptions(["--version"]).version)
    }

    @Test(arguments: ["--no-such-option", "stray", "", "-a", "--All"]) func refuses(argument: String) {
        #expect(throws: GatherOptions.Unknown(description: "unknown option \(argument)")) {
            try GatherOptions(["--all", argument])
        }
    }
}
