import Dispatch
import Foundation
import OmniparkCore

/// For a command that Ctrl-C ends at once. Its log gets a last line first, and then the signal does what it always
/// does, so the shell sees no difference. Keep the result until the program ends.
public func logInterruptions(in log: RunLog) -> [any DispatchSourceSignal] {
    // `nohup` ignores a signal, and that must stay so.
    StopRequest.signals.filter { !isIgnored($0) }.map { number in
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            log.interrupt(signal: number)
            signal(number, SIG_DFL)
            kill(getpid(), number)
        }
        source.resume()
        signal(number) { _ in }
        return source
    }
}

private func isIgnored(_ number: Int32) -> Bool {
    var action = sigaction()
    guard sigaction(number, nil, &action) == 0 else { return false }
    return unsafeBitCast(action.__sigaction_u.__sa_handler, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
}
