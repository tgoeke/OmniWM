import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Synchronization

struct Move: Sendable {
    var application: Application
    var window: AppWindow
    var target: CGRect
}

enum Landing: Equatable, Sendable {
    /// Where the window is at the last look, and what was asked for.
    case at(CGRect, asked: CGRect)
    case closed
    /// Not moved, because it no longer needed that just before the move.
    case skipped(Choice)
}

/// Moves windows and records where they really are.
final class Mover: Sendable {
    private struct TooLate: Error {}
    private struct DisplaysChanged: Error {}

    private let mac: any Mac
    private let changes: DisplayChanges
    private let displays: [Display]
    private let target: Display
    private let all: Bool
    private let deadline: Instant
    private let settle: Duration
    private let landings = Mutex<[Int: Landing]>([:])
    private let forbiddenOnes = Mutex<Set<Application>>([])
    /// Those that the terminal may not control any more.
    var forbidden: Set<Application> { forbiddenOnes.withLock { $0 } }

    init(
        mac: any Mac, changes: DisplayChanges, displays: [Display], target: Display, all: Bool, deadline: Instant,
        settle: Duration
    ) {
        self.mac = mac
        self.changes = changes
        self.displays = displays
        self.target = target
        self.all = all
        self.deadline = deadline
        self.settle = settle
    }

    /// A window without a landing could not be checked after its move.
    func run(_ moves: [Move]) -> [Int: Landing] {
        let groups = Dictionary(grouping: moves, by: \.application)
        _ = runTogether(Array(groups.keys), until: deadline) { application in
            do { try self.move(groups[application] ?? [], of: application) } catch {
                guard (error as? NoAnswer)?.isForbidden == true else { return }
                self.forbiddenOnes.withLock { _ = $0.insert(application) }
            }
        }
        return landings.withLock { $0 }
    }

    /// Stops at the first request that gets no answer, because the next one would not get one either.
    private func move(_ moves: [Move], of application: Application) throws {
        // Only once, because a slow application needs the time for its windows.
        let isHidden = try ask { () throws(NoAnswer) in try mac.isHidden(application) }
        var moved: [Move] = []
        for move in moves {
            if let move = try startAgain(move, inHiddenApplication: isHidden) {
                try self.move(move)
                moved.append(move)
            }
        }
        guard !moved.isEmpty else { return }
        // Some applications put their windows back a moment later. So only what is seen after that counts.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        var corrected: [Move] = []
        for move in moved {
            guard let frame = try readBack(move) else {
                note(.closed, for: move)
                continue
            }
            // A window that was put back, or that the owner took elsewhere, is left there. Only a changed size
            // is corrected.
            if !frame.hasSize(of: move.target), frame.hasOrigin(of: move.target) {
                try correct(move, sizeToo: true)
                corrected.append(move)
            } else {
                note(.at(frame, asked: move.target), for: move)
            }
        }
        guard !corrected.isEmpty else { return }
        // The application can undo this too. It is not corrected again.
        Thread.sleep(forTimeInterval: settle.inSeconds)
        for move in corrected {
            note(try readBack(move).map { .at($0, asked: move.target) } ?? .closed, for: move)
        }
    }

    /// Seconds can have passed since the window was read, if another application was slow. Nil if it is
    /// not to be moved any more.
    private func startAgain(_ move: Move, inHiddenApplication isHidden: Bool) throws -> Move? {
        let look = { () throws(NoAnswer) in try self.mac.look(at: move.window.id, inHiddenApplication: isHidden) }
        guard let now = try ask(look) else {
            note(.closed, for: move)
            return nil
        }
        let choice = Choice(now, inHiddenApplication: isHidden, displays: displays, target: target, all: all)
        guard case .move = choice else {
            note(.skipped(choice), for: move)
            return nil
        }
        var move = move
        if !now.frame.hasSize(of: move.window.frame) {
            let area = target.usable
            move.target.size = CGSize(
                width: min(now.frame.width, area.width), height: min(now.frame.height, area.height))
            move.target.origin.x = min(move.target.minX, area.maxX - move.target.width)
            move.target.origin.y = min(move.target.minY, area.maxY - move.target.height)
        }
        move.window = now
        return move
    }

    private func move(_ move: Move) throws {
        try setPosition(move)
        guard let first = try readBack(move), !first.isClose(to: move.target) else { return }
        // Usable at a third place: the owner took it there.
        guard first.hasOrigin(of: move.target) || first.isClose(to: move.window.frame) || !displays.reach(first)
        else { return }
        // The window can change size on its way to a display with another scale, and its
        // position can be refused until it is small enough.
        try correct(move, sizeToo: !first.hasSize(of: move.target))
    }

    private func correct(_ move: Move, sizeToo: Bool) throws {
        if sizeToo {
            try request { () throws(NoAnswer) in try mac.setSize(move.target.size, of: move.window.id) }
        }
        try setPosition(move)
    }

    private func setPosition(_ move: Move) throws {
        try request { () throws(NoAnswer) in try mac.setPosition(move.target.origin, of: move.window.id) }
    }

    /// Without the check, a window could be sent to where a display was before, or get a size for it.
    private func request(_ change: () throws(NoAnswer) -> Void) throws {
        if changes.wereSeen() { throw DisplaysChanged() }
        try ask(change)
    }

    private func readBack(_ move: Move) throws -> CGRect? {
        try ask { () throws(NoAnswer) in try mac.frame(of: move.window.id) }
    }

    private func note(_ landing: Landing, for move: Move) {
        landings.withLock { $0[move.window.id] = landing }
    }

    /// Nothing is asked after the deadline, however late the last answer came.
    private func ask<Value>(_ request: () throws(NoAnswer) -> Value) throws -> Value {
        guard ContinuousClock.now < deadline else { throw TooLate() }
        return try request()
    }
}
