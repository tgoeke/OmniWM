import CoreGraphics
import Foundation
import OmniparkSettings
import Synchronization

struct Move: Sendable {
    var application: Application
    var window: AppWindow
    var target: CGRect
}

enum Landing: Equatable, Sendable {
    case at(CGRect)
    case closed
}

/// Moves windows and records where they really are.
final class Mover: Sendable {
    private struct TooLate: Error {}

    private let mac: any Mac
    private let target: Display
    private let deadline: Instant
    private let settle: Duration
    private let landings = Mutex<[Int: Landing]>([:])

    init(mac: any Mac, target: Display, deadline: Instant, settle: Duration) {
        self.mac = mac
        self.target = target
        self.deadline = deadline
        self.settle = settle
    }

    /// A window without a landing could not be checked after its move.
    func run(_ moves: [Move]) -> [Int: Landing] {
        let groups = Dictionary(grouping: moves, by: \.application)
        _ = runTogether(Array(groups.keys), until: deadline) { application in
            try? self.move(groups[application] ?? [])
        }
        return landings.withLock { $0 }
    }

    /// Stops at the first request that gets no answer, because the next one would not get one either.
    private func move(_ moves: [Move]) throws {
        for move in moves { try self.move(move) }
        // Some applications put their windows back a moment later.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        for move in moves {
            guard let frame = try readBack(move), !frame.hasSize(of: move.target) else { continue }
            // A window that was put back is left there. Only a changed size is corrected.
            if target.reaches(frame), !frame.isClose(to: move.window.frame) { try correct(move, sizeToo: true) }
        }
    }

    private func move(_ move: Move) throws {
        let id = move.window.id
        try ask { () throws(NoAnswer) in try mac.setPosition(move.target.origin, of: id) }
        guard let first = try readBack(move), !first.isClose(to: move.target) else { return }
        // The window can change size on its way to a display with another scale, and its
        // position can be refused until it is small enough.
        try correct(move, sizeToo: !first.hasSize(of: move.target))
    }

    private func correct(_ move: Move, sizeToo: Bool) throws {
        let id = move.window.id
        if sizeToo {
            try ask { () throws(NoAnswer) in try mac.setSize(move.target.size, of: id) }
        }
        try ask { () throws(NoAnswer) in try mac.setPosition(move.target.origin, of: id) }
        try readBack(move)
    }

    @discardableResult
    private func readBack(_ move: Move) throws -> CGRect? {
        let frame = try ask { () throws(NoAnswer) in try mac.frame(of: move.window.id) }
        landings.withLock { $0[move.window.id] = frame.map(Landing.at) ?? .closed }
        return frame
    }

    /// Nothing is asked after the deadline, however late the last answer came.
    private func ask<Value>(_ request: () throws(NoAnswer) -> Value) throws -> Value {
        guard ContinuousClock.now < deadline else { throw TooLate() }
        return try request()
    }
}
