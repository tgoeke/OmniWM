import CoreGraphics
import Testing
@testable import OmniparkCore

/// The owner's desk, in Core Graphics points.
enum Desk {
    static let pa = CGRect(x: 0, y: 0, width: 3360, height: 1890)
    static let typeC = CGRect(x: 0, y: -1890, width: 3360, height: 1890)
    static let u32 = CGRect(x: -2160, y: -1890, width: 2160, height: 3840)
    static let lg = CGRect(x: 3360, y: -1079, width: 1692, height: 3008)
    static let all = [pa, typeC, u32, lg]
    static let parking = CGRect(x: 5052, y: 1929, width: 1280, height: 800)
    /// The usable areas with a 70-point Dock on the LG's right side, and a window that OmniWM parked beside it.
    static let withSideDock = [pa, typeC, u32, CGRect(x: 3360, y: -1079, width: 1622, height: 3008)]
    static let behindDock = CGRect(x: 4981, y: 0, width: 1600, height: 1000)
}

func parkingRect(for physical: [CGRect]) throws -> CGRect {
    CGRect(origin: try #require(ParkingSpot.origin(physical: physical)), size: CGSize(width: 1280, height: 800))
}

@Suite struct GeometryTests {
    @Test func flipConvertsBothWays() {
        let cocoa = Geometry.flip(Desk.lg, mainDisplayHeight: 1890)
        #expect(cocoa == CGRect(x: 3360, y: -39, width: 1692, height: 3008))
        #expect(Geometry.flip(cocoa, mainDisplayHeight: 1890) == Desk.lg)
        #expect(Geometry.flip(Desk.pa, mainDisplayHeight: 1890) == Desk.pa)
        #expect(Geometry.flip(Desk.typeC, mainDisplayHeight: 1890).minY == 1890)
    }

    @Test func overlapIsZeroWhenOnlyTouching() {
        #expect(Geometry.overlap(Desk.pa, Desk.lg) == .zero)
        #expect(Geometry.overlap(Desk.pa, CGRect(x: 3359, y: 100, width: 800, height: 600)) == CGSize(width: 1, height: 600))
    }

    @Test func closenessUsesTheTolerance() {
        let r = CGRect(x: 10, y: 10, width: 100, height: 100)
        #expect(Geometry.isClose(r, r.offsetBy(dx: 1, dy: -1)))
        #expect(!Geometry.isClose(r, r.offsetBy(dx: 2, dy: 0)))
        #expect(!Geometry.isClose(r, CGRect(x: 10, y: 10, width: 100, height: 103)))
    }
}

@Suite struct ParkingSpotTests {
    @Test func deskUsesTheLGBottomRightCorner() throws {
        #expect(try parkingRect(for: Desk.all) == Desk.parking)
        #expect(ParkingSpot.isIsolated(Desk.parking, from: Desk.all))
    }

    @Test func deskWithoutEachDisplay() throws {
        #expect(ParkingSpot.origin(physical: [Desk.pa, Desk.typeC, Desk.u32]) == CGPoint(x: 3360, y: 1890))
        for index in Desk.all.indices {
            var physical = Desk.all
            physical.remove(at: index)
            #expect(ParkingSpot.isIsolated(try parkingRect(for: physical), from: physical))
        }
    }

    @Test func noDisplaysMeansNoSpot() { #expect(ParkingSpot.origin(physical: []) == nil) }

    /// The parking display and every window that extends right and down from it must clear every display.
    @Test func anyArrangementIsClear() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            var physical = [CGRect(x: 0, y: 0, width: Int.random(in: 800...4000, using: &random), height: Int.random(in: 600...4000, using: &random))]
            for _ in 0..<Int.random(in: 0...5, using: &random) {
                let next = CGRect(x: Int.random(in: -8000...8000, using: &random), y: Int.random(in: -8000...8000, using: &random),
                                  width: Int.random(in: 800...4000, using: &random), height: Int.random(in: 600...4000, using: &random))
                if physical.allSatisfy({ Geometry.overlap($0, next) == .zero }) { physical.append(next) }
            }
            let spot = try parkingRect(for: physical)
            #expect(ParkingSpot.isIsolated(spot, from: physical), "\(physical)")
            let window = CGRect(origin: ParkingSpot.windowOrigin(index: 9, parking: spot), size: CGSize(width: 9000, height: 9000))
            #expect(ParkingSpot.holds(window, parking: spot, physical: physical), "\(physical)")
        }
    }

    @Test func edgeContactIsNotIsolated() {
        #expect(!ParkingSpot.isIsolated(Desk.parking.offsetBy(dx: 0, dy: -1), from: Desk.all))
        #expect(!ParkingSpot.isIsolated(Desk.parking.offsetBy(dx: -1, dy: 0), from: Desk.all))
        #expect(!ParkingSpot.isIsolated(Desk.parking.offsetBy(dx: -1, dy: -1), from: Desk.all))
        #expect(ParkingSpot.isIsolated(Desk.parking.offsetBy(dx: 5, dy: -500), from: Desk.all))
    }

    @Test func holdsRejectsASliver() {
        let parked = CGRect(x: 5068, y: 1977, width: 3360, height: 1890)
        #expect(ParkingSpot.holds(parked, parking: Desk.parking, physical: Desk.all))
        #expect(!ParkingSpot.holds(CGRect(x: 5051, y: 1928, width: 800, height: 600), parking: Desk.parking, physical: Desk.all))
        #expect(!ParkingSpot.holds(CGRect(x: 9000, y: 9000, width: 800, height: 600), parking: Desk.parking, physical: Desk.all))
    }
}

@Suite struct ReachabilityTests {
    private func reachable(_ r: CGRect, parking: CGRect? = nil) -> Bool {
        Reachability.isReachable(r, usable: Desk.all, parking: parking)
    }

    @Test func edgeSliversAreOutOfReach() {
        #expect(!reachable(CGRect(x: 5051, y: 0, width: 1600, height: 1000)))        // LG right edge
        #expect(!reachable(CGRect(x: -2160 - 1599, y: 0, width: 1600, height: 1000))) // U32J59x left edge
        #expect(!reachable(CGRect(x: 5051, y: 1928, width: 1600, height: 1000)))     // corner
        #expect(!reachable(CGRect(x: 5013, y: 0, width: 1600, height: 1000)))        // 39 points
        #expect(reachable(CGRect(x: 5012, y: 0, width: 1600, height: 1000)))         // 40 points
    }

    @Test func ordinaryPlacesAreReachable() {
        #expect(reachable(CGRect(x: 100, y: 100, width: 800, height: 600)))
        #expect(reachable(CGRect(x: 3000, y: -500, width: 800, height: 600)))  // spans displays
        #expect(reachable(CGRect(x: -2000, y: 1900, width: 800, height: 600))) // hangs off the bottom
    }

    @Test func smallAndEmptyWindows() {
        #expect(reachable(CGRect(x: 10, y: 10, width: 20, height: 20)))
        #expect(!reachable(CGRect(x: 5050, y: 10, width: 20, height: 20)))
        #expect(!reachable(CGRect(x: 10, y: 10, width: 0, height: 0)))
    }

    @Test func parkedWindowsAreOutOfReach() {
        let parked = CGRect(x: 5100, y: 2000, width: 800, height: 600)
        #expect(!reachable(parked))
        #expect(!reachable(parked, parking: Desk.parking))
        #expect(!reachable(CGRect(x: 5000, y: 1880, width: 800, height: 600), parking: Desk.parking)) // mostly parked
        #expect(reachable(CGRect(x: 4500, y: 1500, width: 800, height: 600), parking: Desk.parking))  // mostly on the LG
    }
}
