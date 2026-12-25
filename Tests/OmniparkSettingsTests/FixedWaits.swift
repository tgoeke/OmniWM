import Foundation

/// Finds waits and timeouts with a number in the code instead of a setting. It looks for the ways to
/// write one, not for known lines, so new code is found too.
enum FixedWaits {
    /// Gives each line that has one.
    static func find(in source: String) -> [String] {
        let code = Array(withoutCommentsAndTexts(source))
        let text = String(code)
        var found: Set<Int> = []

        // A length of time. "x / .seconds(1)" only changes the unit.
        for call in calls(in: text, code, named: #"\.(nano|micro|milli)?seconds|\.minutes|\.hours|\.days|\binSeconds:"#)
        where call.hasNumber && !String(code[..<call.start]).trimmed.hasSuffix("/") {
            found.insert(call.start)
        }
        // A call that waits, or that takes a time.
        for call in calls(in: text, code, named: waiting + #"|\b(\w*([pP]ause|[sS]ettle)\w*|add(ing)?TimeInterval|TimeInterval)"#)
        where call.hasNumber { found.insert(call.start) }
        for call in calls(in: text, code, named: #"\b\w+"#)
        where matches(call.arguments, #"(?i)\b\w*(timeout|deadline|delay|within|until|interval|pause|seconds|limit)\w*\s*:[^,:]*"# + number) != [] {
            found.insert(call.start)
        }
        // The same in Objective-C, such as "[NSThread sleepForTimeInterval:0.5]", but not "case .afterSleep:".
        for start in matches(text, #"(?<!\.)\b\w*([sS]leep|[wW]ait|[tT]imeout|TimeInterval|[dD]elay)\w*\s*:\s*[^,:\]\n]*"# + number) {
            found.insert(start)
        }
        // A number with the name or the type of a time.
        let names = #"(?i)\b\w*(seconds|pause|timeout|limit|delay|wait|interval|deadline|duration|longest|hold|time|elapsed)\w*"#
        for start in matches(text, names + #"\s*(:\s*[\w.?]+\s*)?=\s*[-(]*"# + number) { found.insert(start) }
        for start in matches(text, #":\s*(TimeInterval|Duration|useconds_t)\??\s*=\s*[^\n]*"# + number) { found.insert(start) }
        // Any other number with a name could be passed to a wait, here or in another file. So the name must
        // say that it is something else.
        for value in [
            // Also in a list, which can have a type such as "[Double]", "[String: Double]" or "Array<Double>".
            #"\s*(:\s*(\[[^=\n]*\]|\w+<[^=\n]*>|[\w.])[\w.?]*\s*)?=\s*([^\n;{=]*\?\s*)?([-(]|\[([\s\w."]+[,:]\s*)*)*"#,
            // A property or a function that only gives a number.
            #"\s*(\([^{}]*\)\s*(->\s*)?|:\s*)[\w.?]+\s*\{\s*(return\s+)?[-(]*"#,
        ] {
            for start in matches(text, #"(?<!\bcase )(?<!:)(?<!: )\b(?!\w*"# + otherNumbers + #")[a-zA-Z_]\w*(\[[^\]\n]*\])?"# + value + number) {
                found.insert(start)
            }
        }
        for start in matches(text, #"\b(let|var)\s*\([^)=]*\)\s*=\s*[-(]*"# + number) { found.insert(start) }
        // A moment, or a comparison with a length of time.
        for start in matches(text, #"(\bDate\(\)|\b[nN]ow(\(\))?|\bawake|Time\w*\(\)|\b[uU]ptime\w*)\s*\+=?\s*[-(]*"# + number) {
            found.insert(start)
        }
        for start in matches(text, names + #"(\([^()\n]*\))?\s*[<>]=?\s*[-(]*"# + number) { found.insert(start) }
        for start in loopsWithAFixedEnd(text, code) { found.insert(start) }

        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        let numbers = Set(found.map { start in code[..<start].count { $0 == "\n" } })
        return numbers.sorted().map { String(lines[$0]).trimmed }
    }

    /// A fixed number of tries with a pause between them, in any kind of loop.
    private static func loopsWithAFixedEnd(_ text: String, _ code: [Character]) -> [Int] {
        // "for", "while" and "repeat", and a closure that runs for each number of a range.
        let loop = #"\b(for|while|repeat)\b|(\d|\))\s*\.\.[.<]|\bstride\s*\(|\brepeatElement\s*\("#
        return matches(text, loop).filter { start in
            guard let open = openingBrace(of: code, from: start) else { return false }
            let close = end(of: code, from: open)
            let body = String(code[open..<close])
            guard matches(body, waiting + #"\s*[({]"#) != [] else { return false }
            let header = String(code[start..<open])
            // The condition of "repeat" comes last.
            let isRepeat = header.trimmed == "repeat"
            let condition = isRepeat ? String(code[close...].prefix { $0 != "\n" && $0 != "}" }) : header
            return matches(condition, number) != []
                || matches(body, #"\b(if|guard|where|while)\b[^{}\n]*[<>=]=?\s*"# + number) != []
        }
    }

    /// The brace after a loop's condition. Nil if the statement ends before one comes.
    private static func openingBrace(of code: [Character], from start: Int) -> Int? {
        var depth = 0
        for index in start..<code.count {
            switch code[index] {
            case "{" where depth <= 0: return index
            case "(", "[", "{": depth += 1
            case ")", "]", "}": depth -= 1
            case ";" where depth <= 0: return nil
            case "\n" where depth <= 0:
                // A chain, a list of conditions or the brace can go on in the next line.
                let next = code[index...].first { !$0.isWhitespace }
                let last = code[start..<index].last { !$0.isWhitespace }
                guard next == "." || next == "{" || last == "," || last == "&" || last == "|" else { return nil }
            default: break
            }
        }
        return nil
    }

    /// Whether it makes settings of its own, or takes a default. Only the file, or the tool that started
    /// a program, may give them.
    static func makesSettings(_ source: String) -> Bool {
        let own = #"\bSettings\s*(\.\s*init\b|\()|\bSettings\??\s*=\s*\.\s*init\b|\bLimits\s*\(\s*\.\s*init\b"#
        return matches(String(withoutCommentsAndTexts(source)), own + #"|\w+Limits\s*\(\s*\.\s*init\b|\.\s*definition\b"#) != []
    }

    /// Whether anything in it waits at all.
    static func waits(_ source: String) -> Bool {
        matches(String(withoutCommentsAndTexts(source)), waiting + #"\s*\("#) != []
    }

    private static let waiting =
        #"\b(\w*([sS]leep|[wW]ait|[tT]imer|[tT]imeout|[aA]fter|[dD]elay|dispatch_after)\w*|\w*RunInMode|poll|alarm|select|nextEvent|schedule|run(?=\(until))"#
    /// Zero is no wait. "$0", "x1" and the "1" of "pair.1" are no numbers.
    private static let number = #"(?<![\w$])(?<![\w)\]}?!>]\.)(?!0+(\.0+)?(?!\w|\.\d))\d"#
    /// What a name must have in it if its number has nothing to do with time.
    private static let otherNumbers =
        #"([bB]ytes|[sS]ize|[wW]idth|[hH]eight|[oO]ffset|[pP]iece|[rR]ounding|[aA]lpha|[pP]osition|[vV]ersion|[vV]endor|[pP]roduct|[sS]erial|[sS]tatus|[rR]efusals|[lL]ogs|freezeRange|countRange|windowRange|applicationCount|mostRuns)"#

    private struct Call {
        let start: Int
        /// Without closures, which can do other things.
        let arguments: String
        var hasNumber: Bool { matches(arguments, number) != [] }
    }

    private static func calls(in text: String, _ code: [Character], named name: String) -> [Call] {
        matches(text, "(\(name))\\s*\\(").compactMap { start in
            guard let open = code[start...].firstIndex(of: "(") else { return nil }
            var depth = 0
            let arguments = code[open..<end(of: code, from: open)].filter { character in
                if character == "{" { depth += 1 }
                defer { if character == "}" { depth -= 1 } }
                return depth == 0
            }
            return Call(start: start, arguments: String(arguments))
        }
    }

    /// The position after the bracket that closes the one at `open`.
    private static func end(of code: [Character], from open: Int) -> Int {
        var depth = 0
        for index in open..<code.count {
            if "({[".contains(code[index]) { depth += 1 }
            if ")}]".contains(code[index]) { depth -= 1 }
            if depth == 0 { return index + 1 }
        }
        return code.count
    }

    /// The start of each match, counted in characters.
    private static func matches(_ text: String, _ pattern: String) -> [Int] {
        // The code is ASCII after the texts and comments are gone, so every way to count agrees.
        let expression = try! NSRegularExpression(pattern: pattern)
        return expression.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map(\.range.location)
    }

    /// Keeps the line breaks, and the code that a text inserts with `\(...)`.
    static func withoutCommentsAndTexts(_ source: String) -> String {
        var rest = Array(source)[...]
        var code = ""
        func keep(_ character: Character) { code.append(character.isASCII ? character : "?") }
        func skip(_ count: Int) {
            for character in rest.prefix(count) where character == "\n" { code.append(character) }
            rest = rest.dropFirst(count)
        }
        func skipComment() -> Bool {
            if rest.starts(with: "//") {
                skip(rest.firstIndex(of: "\n").map { $0 - rest.startIndex } ?? rest.count)
            } else if rest.starts(with: "/*") {
                while !rest.isEmpty, !rest.starts(with: "*/") { skip(1) }
                skip(2)
            } else {
                return false
            }
            return true
        }
        func startsText() -> Bool { rest.drop { $0 == "#" }.first == "\"" }
        func skipText() {
            // A raw text, such as #"a \#(b)"#, has the same number of "#" at each end and after a backslash.
            let raw = String(rest.prefix { $0 == "#" })
            skip(raw.count)
            // In a raw text on one line, such as #""""#, three quotes do not start a text of several lines.
            let isLong = rest.starts(with: "\"\"\"") && (raw.isEmpty || rest.dropFirst(3).first == "\n")
            let mark = String(repeating: "\"", count: isLong ? 3 : 1) + raw
            let escape = "\\" + raw
            skip(isLong ? 3 : 1)
            while !rest.isEmpty, !rest.starts(with: mark) {
                guard rest.starts(with: escape + "(") else {
                    skip(rest.starts(with: escape) ? escape.count + 1 : 1)
                    continue
                }
                rest = rest.dropFirst(escape.count)
                var depth = 0
                repeat {
                    if skipComment() { continue }
                    if startsText() { skipText(); continue }
                    if rest.first == "(" { depth += 1 }
                    if rest.first == ")" { depth -= 1 }
                    if let first = rest.popFirst() { keep(first) }
                } while !rest.isEmpty && depth > 0
            }
            skip(mark.count)
            code += "\"\""
        }
        while let first = rest.first {
            if skipComment() { continue }
            if startsText() {
                skipText()
            } else {
                keep(first)
                rest = rest.dropFirst()
            }
        }
        return code
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
