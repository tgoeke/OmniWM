import Darwin
import Foundation

struct SkippedLines: Equatable {
    var total = 0
    /// Of these, lines in a version of the recording format that this program does not read.
    var otherFormat = 0
}

/// Streams the previous and current journal files, oldest first, skipping lines it cannot use.
enum JournalReader {
    static let maxLineBytes = 16 * 1024 * 1024
    private static let chunkBytes = 64 * 1024
    /// Timestamps outside this range are treated as corrupt, which also keeps later arithmetic from overflowing.
    private static let plausibleTimes: ClosedRange<Int64> = 0 ... 100_000_000_000_000

    /// Returns the skipped lines. A missing folder or file reads as empty.
    static func forEach(in directory: URL, _ body: (Record) throws -> Void) throws -> SkippedLines {
        var skipped = SkippedLines()
        let decoder = JSONDecoder()
        for file in try openFiles(directory) {
            try forEachLine(file) { line in
                guard let line, let record = try? decoder.decode(Record.self, from: line), isUsable(record) else {
                    skipped.total += 1
                    if let line, isOtherFormat(line, decoder) { skipped.otherFormat += 1 }
                    return
                }
                try body(record)
            }
        }
        return skipped
    }

    /// Opens both files under the lock. After that a rotation only renames them, and the sizes are fixed.
    private static func openFiles(_ directory: URL) throws -> [(file: Journal.Descriptor, size: Int)] {
        guard let dir = try existing({ try Journal.openDirectory(directory, create: false) }) else { return [] }
        let lock = try existing { try Journal.openFile(Journal.lockName, in: dir, flags: O_RDONLY) }
        if let lock { try Journal.lock(lock, LOCK_SH) }
        defer { if let lock { flock(lock.raw, LOCK_UN) } }
        return try [Journal.previousName, Journal.currentName].compactMap { name in
            guard let file = try existing({ try Journal.openFile(name, in: dir, flags: O_RDONLY) }) else { return nil }
            var info = stat()
            guard fstat(file.raw, &info) == 0 else { throw JournalError.system(operation: "stat", code: errno) }
            return (file, Int(info.st_size))
        }
    }

    static func existing<T>(_ open: () throws -> T) throws -> T? {
        do { return try open() } catch JournalError.system(_, ENOENT) { return nil }
    }

    /// Calls `body` with nil for a line that exceeds the size limit.
    private static func forEachLine(_ source: (file: Journal.Descriptor, size: Int), _ body: (Data?) throws -> Void) throws {
        var chunk = [UInt8](repeating: 0, count: chunkBytes)
        var line = Data(), tooLong = false, offset = 0

        func finishLine() throws {
            if tooLong { try body(nil) } else if !line.isEmpty { try body(line) }
            line.removeAll(keepingCapacity: true)
            tooLong = false
        }
        func extend(_ bytes: ArraySlice<UInt8>) {
            if tooLong { return }
            tooLong = line.count + bytes.count > maxLineBytes
            if tooLong { line = Data() } else { line.append(contentsOf: bytes) }
        }

        while offset < source.size {
            let count = pread(source.file.raw, &chunk, min(chunkBytes, source.size - offset), off_t(offset))
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw JournalError.system(operation: "read", code: errno) }
            if count == 0 { break }
            offset += count
            var rest = chunk[..<count]
            while let newline = rest.firstIndex(of: 0x0A) {
                extend(rest[..<newline])
                try finishLine()
                rest = rest[(newline + 1)...]
            }
            extend(rest)
        }
        try finishLine()
    }

    /// Other versions can lack fields that this one needs, so only the version itself is read.
    private static func isOtherFormat(_ line: Data, _ decoder: JSONDecoder) -> Bool {
        schema(of: line, decoder).map { $0 != Record.currentSchema } ?? false
    }

    static func schema(of line: Data, _ decoder: JSONDecoder) -> Int? {
        struct Version: Decodable { var schema: Int }
        return try? decoder.decode(Version.self, from: line).schema
    }

    private static func isUsable(_ r: Record) -> Bool {
        guard r.schema == Record.currentSchema else { return false }
        let times = [r.t, r.firstSeen, r.from, r.to, r.snapshot?.startedAt, r.snapshot?.finishedAt,
                     r.diff?.startedAt, r.diff?.finishedAt]
        guard times.allSatisfy({ $0.map(plausibleTimes.contains) ?? true }) else { return false }
        return switch r.kind {
        case .start, .mark: true
        case .snapshot: r.snapshot != nil
        case .diff: r.diff != nil
        case .anomaly: r.anomaly != nil
        case .gap: r.from != nil && r.to != nil
        }
    }
}
