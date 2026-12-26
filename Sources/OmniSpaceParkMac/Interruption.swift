import Dispatch
import Foundation
import OmniSpaceParkCore

/// For a command that Ctrl-C ends at once. Its log gets a last line first, and then the signal does what it always
/// does, so the shell sees no difference. Keep the result until the program ends.
public func logInterruptions(in log: RunLog) -> [any DispatchSourceSignal] {
    // `nohup` ignores a signal, and that must stay so.
    StopRequest.signals.filter { !isIgnored($0) }.map { number in
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            guard log.interrupt(signal: number) else { return }
            signal(number, SIG_DFL)
            kill(getpid(), number)
        }
        source.resume()
        signal(number) { _ in }
        return source
    }
}

extension RunLog {
    /// The same as `finish`, for the end of the program. After an interruption it does not return: the signal ends the
    /// program as soon as the last line is written, or the time for that is used up.
    public func end(_ result: String, status: Int32) -> String? {
        let problem = finish(result, status: status)
        while wasInterrupted { pause() }
        return problem
    }
}

private func isIgnored(_ number: Int32) -> Bool {
    var action = sigaction()
    guard sigaction(number, nil, &action) == 0 else { return false }
    return unsafeBitCast(action.__sigaction_u.__sa_handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
}
