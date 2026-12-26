import ApplicationServices
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization
import Testing

@testable import OmniSpaceParkMac

/// The terminal may control only some applications. macOS can say so for a whole request, or in place of each value.
@Suite struct ForbiddenTests {
    enum Form: CaseIterable { case wholeRequest, eachValue }
    enum Moment: CaseIterable { case list, lookBeforeMoving, askingIfHidden, moving, lookAfterMoving }

    @Test(arguments: Form.allCases, ["--dry-run", "--all"])
    func aWindowThatMayNotBeReadIsNotTakenForClosed(form: Form, option: String) throws {
        let report = try gather([option], on: ForbiddingMac(form, at: .list))
        #expect(report.status == 1)
        #expect(report.lines.first == "Terminal may not control Notes, so its windows could not be checked.", "\(report.text)")
        #expect(!report.text.contains("No window is out of reach") && !report.text.contains("Every window"))
    }

    /// Somebody takes the permission back during the run.
    @Test(arguments: Form.allCases, Moment.allCases)
    func aDenialWhileMovingIsNotTakenForATimeout(form: Form, moment: Moment) throws {
        let report = try gather([], on: ForbiddingMac(form, at: moment))
        #expect(report.status == 1)
        #expect(report.lines.first == "Terminal may not control Notes, so its windows could not be checked.", "\(report.text)")
        #expect(!report.text.contains("in time") && !report.text.contains("Could not move"))
    }

    /// The permission can go between reading a window and its number. The log passes the refusal on.
    @Test func aRefusedNumberIsNotTakenForAMissingOne() throws {
        for isLogged in [false, true] {
            let mac = ForbiddingMac(.wholeRequest, at: .list, onlyNumbers: .apiDisabled, isInView: true)
            let report = try gather(["--dry-run"], on: isLogged ? logged(mac) : mac)
            #expect(report.status == 1)
            #expect(report.lines.first == "Terminal may not control Notes, so its windows could not be checked.", "\(report.text)")
        }
    }

    @Test(arguments: [AXError.cannotComplete, .attributeUnsupported, .failure])
    func aMissingNumberDoesNotStopARescue(error: AXError) throws {
        let report = try gather([], on: logged(ForbiddingMac(.wholeRequest, at: .list, onlyNumbers: error)))
        #expect(report.status == 0 && report.lines.contains("  Notes: 1"), "\(report.text)")
    }

    @Test func otherAnswersKeepTheirMeaning() throws {
        #expect(try RunningMac.values(nil, .invalidUIElement, count: 2) == nil)
        #expect(try RunningMac.values([error(.invalidUIElement), error(.invalidUIElement)], .success, count: 2) == nil)
        #expect(try RunningMac.values([error(.noValue), error(.attributeUnsupported)], .success, count: 2)?.count == 2)
        for (result, values) in [(AXError.cannotComplete, nil), (.success, [error(.cannotComplete)])] {
            let thrown = #expect(throws: NoAnswer.self) { try RunningMac.values(values, result, count: 1) }
            #expect(thrown?.isForbidden == false)
        }
        try RunningMac.confirmAnswer(.success)
        // A window may refuse a size.
        try RunningMac.confirmAnswer(.illegalArgument)
    }

    private func logged(_ mac: ForbiddingMac) -> LoggedMac {
        struct NoLog: LogWriter {
            func write(_ text: String) {}
            func catchUp() {}
            func close() -> String? { nil }
        }
        return LoggedMac(mac, log: RunLog("test", pid: 1, to: NoLog(), start: Date()), start: .now) { nil }
    }

    private func gather(_ arguments: [String], on mac: any Mac) throws -> Report {
        var limits = Limits(Settings())
        limits.request = .milliseconds(100)
        return Gather(try GatherOptions(arguments), limits: limits, start: .now).run(on: mac)
    }
}

private func error(_ error: AXError) -> AnyObject {
    var error = error
    return AXValueCreate(.axError, &error)!
}

/// One lost window of Notes. Its answers go through the decoder of `RunningMac`, which macOS is not asked for.
private final class ForbiddingMac: Mac {
    private let form: ForbiddenTests.Form
    private let moment: ForbiddenTests.Moment
    /// Then only the question for a number gets this answer.
    private let numbers: AXError?
    private let place: Mutex<CGRect>

    init(
        _ form: ForbiddenTests.Form, at moment: ForbiddenTests.Moment, onlyNumbers numbers: AXError? = nil,
        isInView: Bool = false
    ) {
        (self.form, self.moment, self.numbers) = (form, moment, numbers)
        place = Mutex(CGRect(x: isInView ? 100 : 5000, y: isInView ? 100 : 5000, width: 400, height: 300))
    }

    let isTrusted = true
    let terminalName: String? = "Terminal"
    let applications = [Application(pid: 1, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)]
    let displays = [
        Display(
            vendor: 1, product: 1, isMain: true, frame: CGRect(x: 0, y: 0, width: 2000, height: 1000),
            usable: CGRect(x: 0, y: 30, width: 2000, height: 970))
    ]

    private func read(at moment: ForbiddenTests.Moment) throws(NoAnswer) -> AppWindow? {
        var frame = place.withLock { $0 }
        var values: [AnyObject]? = [
            kAXStandardWindowSubrole as CFString, kCFBooleanFalse, kCFBooleanFalse, AXValueCreate(.cgPoint, &frame.origin)!,
            AXValueCreate(.cgSize, &frame.size)!,
        ]
        var result = AXError.success
        if numbers == nil, moment == self.moment {
            switch form {
            case .wholeRequest: (values, result) = (nil, .apiDisabled)
            case .eachValue: values = Array(repeating: error(.apiDisabled), count: 5)
            }
        }
        let answer = try RunningMac.values(values, result, count: 5)
        return try RunningMac.window(answer, inHiddenApplication: false).map { AppWindow(id: 0, kind: $0.kind, frame: $0.frame) }
    }

    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        guard let window = try read(at: .list) else { return [] }
        return [window]
    }
    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? { try read(at: .lookBeforeMoving) }
    func frame(of window: Int) throws(NoAnswer) -> CGRect? { try read(at: .lookAfterMoving)?.frame }
    func isHidden(_ application: Application) throws(NoAnswer) -> Bool {
        try RunningMac.confirmAnswer(moment == .askingIfHidden ? .apiDisabled : .success)
        return false
    }
    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        try RunningMac.confirmAnswer(moment == .moving ? .apiDisabled : .success)
        place.withLock { $0.origin = position }
    }
    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) { place.withLock { $0.size = size } }

    func isRunning(_ application: Application) -> Bool { true }
    func number(of window: Int) throws(NoAnswer) -> Int? {
        try RunningMac.numberUnlessForbidden { () throws(NoAnswer) in try windowNumber(7, numbers ?? .success) }
    }
    func listedWindows() -> [ListedWindow]? { [] }
    func offScreenWindows() -> [OffScreenWindow]? { [] }
    func displaysHaveChanged() -> Bool { false }
}
