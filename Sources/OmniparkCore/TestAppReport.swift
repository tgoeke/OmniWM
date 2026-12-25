import CoreGraphics

/// The answers of the two trials with a test application. They are measurements, not a pass or a failure.
extension AppTrial {
    /// Whether there is an answer to both questions.
    var isMeasured: Bool {
        switch kind {
        case .fighter: fight.map { $0.final != nil && $0.moves.contains { $0.arrived != nil || $0.isOver } } ?? false
        default: reopening?.latest != nil
        }
    }

    func lines(wasCut: Bool) -> [String] {
        switch kind {
        case .fighter: fight?.lines(wasCut: wasCut) ?? ["The fight: not tested"]
        default: reopening?.lines ?? ["The reopening: not tested"]
        }
    }
}

extension Fight {
    fileprivate func lines(wasCut: Bool) -> [String] {
        var lines = ["1. What happened each time the window was moved to the parking display?"]
        lines.append(
            "  parktest: asked for \(moves.count.times("move")), \(arrived) arrived, "
                + "\(missed) did not arrive in time")
        lines.append(
            "  Test Fighter: moved its window back \(returns.times("time")) as measured by parktest, "
                + "\((count - countAtStart).times("time")) by its own count")
        lines += moves.enumerated().map { "  Move \($0.offset + 1): \(text(of: $0.element))" }
        let time = ((ended ?? start) - start).text
        lines.append(
            wasCut ? "  The fight was cut short after \(time)."
                : moves.count >= mostMoves ? "  The fight ended after \(mostMoves.times("move")), in \(time)."
                : "  The fight ended at the time limit, after \(time).")
        if moves.isEmpty { lines.append("  Nothing was measured, because the time was over before the first move.") }
        lines.append("2. Where did the window end?")
        lines.append("  \(final.map { "On \(finalDisplay.placeText), \($0.text)" } ?? "It was closed, or macOS did not say where it was.")")
        return lines
    }

    private func text(of move: Move) -> String {
        if move.wasMissed { return "did not arrive in time. macOS or the application refused it, or it came later" }
        let doubt = move.mayBeEarlier ? ". This can be an earlier move, arriving late" : ""
        if move.wasTooShort { return "undone before parktest could measure it\(doubt)" }
        guard let arrived = move.arrived, let landed = move.landed else {
            return "not seen to arrive before the fight ended"
        }
        let isInPlace = landed.distance(from: CGRect(origin: target, size: landed.size)) <= 1
        let place = isInPlace ? "" : ", but macOS put it \(landed.text)"
        let back = move.returned.map { "moved back \(($0 - arrived).exactText) later" }
            ?? "not moved back before the fight ended"
        return "arrived after \((arrived - move.asked).exactText)\(place), \(back)\(doubt)"
    }
}

extension Reopening {
    fileprivate var lines: [String] {
        let answer = switch quit {
        case .notAsked: "not tested, the trial was stopped first"
        case .notHidden: "not tested, the window could not be hidden"
        case .asked: "not known, the trial was stopped while parktest waited for it to quit"
        case .failed: "no, it did not quit normally"
        case .finished(let time): "yes, after \(time.text)"
        }
        var lines = ["1. Did the application quit while its window was hidden?"]
        lines.append("  \(answer)\(hiddenAt.map { ". Its window was on \($0.text)" } ?? "")")

        lines.append("2. Where did its window open again?")
        guard let first, let latest else { return lines + ["  not measured"] }
        if first.frame.isWithinOnePoint(of: latest.frame) {
            lines.append("  On \(latest.text)")
        } else {
            lines += ["  At first on \(first.text)", "  Then on \(latest.text)"]
        }
        let isSamePlace = hiddenAt.map { latest.frame.isWithinOnePoint(of: $0.frame) } ?? false
        lines.append(
            foundPosition == nil ? "  The application did not say whether it found a saved position."
                : foundPosition == false ? "  The application found no saved position, so macOS had none to use."
                : isSamePlace ? "  This is where it was when the application quit."
                : "  This is NOT where it was when the application quit, although it asked for that place.")
        let view = seenOn.isEmpty
            ? "No part of it was on a physical display"
            : "A part of it could be seen on \(seenOn.sorted().joined(separator: ", "))"
        lines.append("  \(view), measured for \(watched.text).")
        if !wasSeenEarly {
            lines.append("  The time before the application reported its window was NOT measured.")
        }
        return lines
    }
}

extension Reopening.Place {
    fileprivate var text: String { "\(display.placeText), \(frame.text)" }
}

extension ConnectedDisplay? {
    /// Follows the word "on".
    fileprivate var placeText: String {
        guard let self else { return "no display" }
        return self.hasParkingNumbers ? "the parking display" : "the physical display \(self.name)"
    }
}

extension Int {
    func times(_ word: String) -> String { "\(self) \(word)\(self == 1 ? "" : "s")" }
}
