import CoreGraphics

/// A window in a log. It has no field for a title.
struct LoggedWindow: Hashable, Sendable {
    /// Tells it from every other window of the run.
    let id: Int
    /// The one that macOS gives it. Nil if it is not known.
    let number: Int?
    let application: String
    let pid: Int32?
}

enum RunRequest: Equatable, Sendable {
    case position(CGPoint)
    case size(CGSize)
}

/// One thing that happened in a run. A click or a key press has nothing but its time.
enum RunEvent: Sendable {
    case said(String)
    /// `from` is its last known place.
    case asked(LoggedWindow, RunRequest, from: CGRect?)
    case answered(LoggedWindow, after: Duration, isAnswered: Bool)
    /// Where macOS shows it. Nil if macOS gives no place.
    case place(LoggedWindow, CGRect?)
    /// What its application says about it, only on a Space in view.
    case reported(LoggedWindow, CGRect, isShown: Bool)
    /// Its application did not say anything about it.
    case notReported(LoggedWindow)
    /// Whether an application answers at all.
    case answers(pid: Int32, Bool)
    case input
    case stopRequested
    /// The change can have happened at any time since `earliest`.
    case displays([ConnectedDisplay], before: [ConnectedDisplay], earliest: Duration)
    /// Which says nothing about whether they changed.
    case displaysNotListed
    /// Every change of the displays until now is known.
    case lookedAtDisplays
    /// For `gather-windows`, which only notices that something changed.
    case displaysDiffer
    case space(earliest: Duration)
    /// Nil if macOS only announced it.
    case sleep(for: Duration?)
    /// Where the window belongs now.
    case wanted(LoggedWindow, CGRect)
    case lookBegan
    case lookEnded(windows: Int)
    case watchEnded
    /// It moved away by itself so often that it is not asked to return any more.
    case gaveUp(LoggedWindow, times: Int)
    case ended(LoggedWindow, WindowEnd)
}

/// How a run leaves a window that it hid.
public enum WindowEnd: Sendable {
    case back, closed
    /// It kept moving itself, and is in view.
    case left
    /// Minimized, hidden or on another Space.
    case notInView
    case notBack
}

/// What only the steps of a run know, and no request shows. Only the log uses it.
public enum RunNote: Sendable {
    /// Which application has the window with this number.
    case known(Int, application: String, pid: Int32)
    /// Where the window with this number belongs now.
    case wanted(Int, CGRect)
    /// One look at all windows, while `parktest` watches for late moves.
    case lookBegan
    case lookEnded(windows: Int)
    case watchEnded
    case gaveUp(Int, times: Int)
    case ended(Int, WindowEnd)
}
