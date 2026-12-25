import CoreGraphics

/// The moves of `parktest fights-back`, judged by where the window is and by what Test Fighter counts.
struct Fight: Equatable, Sendable {
    struct Move: Equatable, Sendable {
        let asked: Duration
        /// Where the window was seen first after it left its place.
        var landed: CGRect?
        var arrived: Duration?
        var returned: Duration?
        /// Test Fighter counted a return, but the window was never seen away from its place.
        var wasTooShort = false
        /// The window did not move in time, and Test Fighter counted nothing. It was refused, or it came later.
        var wasMissed = false
        /// Not certain, because an earlier move was missed and can have arrived now. That holds for every move
        /// after a missed one, because each late one can push the next.
        var mayBeEarlier = false

        var isOver: Bool { returned != nil || wasTooShort || wasMissed }
    }

    let start: Duration
    let mostMoves: Int
    let longest: Duration
    /// What Test Fighter had counted before the first move.
    let countAtStart: Int
    let target: CGPoint
    private(set) var moves: [Move] = []
    /// Where the window was before the latest move.
    private var origin = CGRect.zero
    private var countBefore = 0

    // The end
    var ended: Duration?
    var count = 0
    var final: CGRect?
    /// The display that shows most of the window at the end.
    var finalDisplay: ConnectedDisplay?

    init(start: Duration, mostMoves: Int, longest: Duration, countAtStart: Int, target: CGPoint) {
        self.start = start
        self.mostMoves = mostMoves
        self.longest = longest
        self.countAtStart = countAtStart
        self.target = target
    }

    var end: Duration { start + longest }
    func mayMove(at now: Duration) -> Bool { moves.count < mostMoves && now < end }

    var missed: Int { moves.count(where: \.wasMissed) }
    var arrived: Int { moves.count { $0.arrived != nil || $0.wasTooShort } }
    var returns: Int { moves.count { $0.returned != nil || $0.wasTooShort } }

    /// Call just before each move. The number that Test Fighter prints can arrive a moment after
    /// its window, so the returns that were seen count too.
    mutating func begin(from frame: CGRect, count: Int, at now: Duration) {
        origin = frame
        countBefore = max(count, countAtStart + returns)
        moves.append(Move(asked: now, mayBeEarlier: missed > 0))
    }

    /// Call with each new look at the window. True once it is clear what happened to the move.
    mutating func isOver(at frame: CGRect, count: Int, now: Duration, arriving: Duration) -> Bool {
        guard var move = moves.popLast() else { return true }
        let wasCounted = count > countBefore
        if let landed = move.landed {
            // macOS can change the place of a return too.
            if frame.distance(from: origin) <= 1 || wasCounted && frame.distance(from: landed) > 1 {
                move.returned = now
            }
        } else if frame.distance(from: origin) > 1 {
            move.landed = frame
            move.arrived = now
        } else if wasCounted {
            move.wasTooShort = true
        } else if now - move.asked >= arriving {
            move.wasMissed = true
        }
        moves.append(move)
        return move.isOver
    }
}
