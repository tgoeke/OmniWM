import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct DiffCodecTests {
    @Test func roundTripsEveryKindOfChange() throws {
        let a = Synthetic.snapshot(1000, [Synthetic.window(1), Synthetic.window(2), Synthetic.window(3)])
        var b = Synthetic.snapshot(2000, [Synthetic.window(4), Synthetic.window(2), Synthetic.window(1, Rect(x: 5, y: 5, width: 9, height: 9))],
                                   displays: [Synthetic.main], conditions: Conditions(screenLocked: true), unavailable: ["workspaces"])
        b.workspaces = []
        let d = DiffCodec.diff(from: a, to: b)
        #expect(d.base == 1000)
        #expect(d.changedWindows?.map(\.windowId) == [1, 4])
        #expect(d.removedWindows == [3])
        let decoded = try JSONDecoder().decode(SnapshotDiff.self, from: JSONEncoder().encode(d))
        b.windows.sort { $0.windowId < $1.windowId }
        #expect(DiffCodec.apply(decoded, to: a) == b)
    }

    @Test func unchangedStateGivesAnEmptyDiffWhateverTheOrder() {
        let d = DiffCodec.diff(from: Synthetic.snapshot(1, [Synthetic.window(1), Synthetic.window(2)]),
                               to: Synthetic.snapshot(2, [Synthetic.window(2), Synthetic.window(1)]))
        #expect(d.changedWindows == nil && d.removedWindows == nil && d.displays == nil && d.workspaces == nil)
    }
}
