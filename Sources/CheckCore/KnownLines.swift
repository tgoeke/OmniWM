import Foundation

/// What `gather-windows`, `parktest` and their logs are known to print. A faulty tool could print the title of a
/// window, so no other line is ever repeated. Written again here, and not taken from the tools.
struct KnownLines {
    private let lines: Set<String>
    private let patterns: [NSRegularExpression]

    /// `names` come from macOS, and `lines` are accepted as they are.
    init(names: Set<String>, lines: [String]) {
        self.lines = Set(lines)
        let name = names.isEmpty
            ? "(?!)" : "(?:\(names.sorted().map(NSRegularExpression.escapedPattern).joined(separator: "|")))"
        patterns = (Self.gather + Self.parktest).map { Self.pattern($0, name) }
    }

    func contains(_ line: String) -> Bool {
        let whole = NSRange(line.startIndex..., in: line)
        return lines.contains(line) || patterns.contains { $0.firstMatch(in: line, range: whole) != nil }
    }

    /// `@` stands for a name, `^` for a list of names, `%` for one with a count after each name, `#` for a number,
    /// `~` for the name of a log, and `{a|b}` for one of several texts.
    private static func pattern(_ template: String, _ name: String) -> NSRegularExpression {
        let counted = name + #" \([0-9]+\)"#
        let text = template.map { character in
            switch character {
            case "@": name
            case "^": "\(name)(?:, \(name))*"
            case "%": "\(counted)(?:, \(counted))*"
            case "#": #"-?[0-9]+(?:\.[0-9]+)?"#
            case "~": #"[0-9]{8}T[0-9]{6}\.[0-9]{3}Z-(?:parktest|gather-windows)-[0-9]+\.log"#
            case "{": "(?:"
            case "}": ")"
            case "|": "|"
            default: NSRegularExpression.escapedPattern(for: String(character))
            }
        }.joined()
        // The templates are fixed, and every name is escaped.
        return try! NSRegularExpression(pattern: "\\A(?:\(text))\\z")
    }

    private static let gather = [
        "The displays changed during this run, or macOS did not answer. Run this again, because what follows may be out of date.",
        "{Would move|Moved} # window{|s} to {the main display|the largest visible display}"
            + "{|, but not wholly into view, or with the wrong size}:",
        "  @: #",
        "Could not move # window{|s}:",
        "Could not finish with # window{|s} in time. {It|They} may have moved, or may still move:",
        "@ did not answer, so its windows could not be checked.",
        "{@|The application that runs this command} may not control @, so its windows could not be checked.",
        "@ does not report # window{|s} out of reach, so this command cannot move {it|them}. Quit @ and open it again.",
        "@ has # more window{|s} out of reach. {It may be a sheet, which follows its window. If it does"
            + "|They may be sheets, which follow their windows. If they do} not come back with the others, quit @ and "
            + "open it again.",
        "@ has # {dialog or panel|dialogs or panels} out of reach. This command does not move dialogs or panels.",
        "@ has # window{|s} that went out of reach during this run. Run this again.",
        "macOS gave no complete window list, so some windows that applications do not report could not be checked.",
        "No window is out of reach.",
        "Skipped: # minimized, # fullscreen, # in hidden applications.",
        "Only the Spaces in view were checked. For a window on another Space, switch to it and run this again.",
        "{@|The application that runs this command} needs permission to control other applications.",
        "Allow it in System Settings > Privacy & Security > System & App Protection Override, then run the command again. "
            + "Before macOS 27.3, the list is called Device Control and Data Access.",
        "{OmniSpaceWM|OmniWM} is running, and it would move the windows again.",
        "Quit {OmniSpaceWM|OmniWM} first, or use --force.",
        "No visible display was found.",
        "Nothing was moved.",
        "macOS did not answer. Nothing was moved.",
        "The log of this run is not complete: @/~",
        "There is no log of this run, because it could not be written in @",
    ]

    private static let size = "# x # points"
    private static let place = "at (#, #), \(size)"
    private static let display = "\(place), scale {not reported|#x}, {# Hz|refresh rate not reported}{|, mirrored}"
    private static let unseen = "{closed|closed, minimized or hidden, or macOS did not say where it was}"
    private static let step =
        "while {the parking display was {added|placed|removed}|the Mac slept or woke}"
    private static let start = "At the start: \(place), scale #x"

    private static let parktest = [
        // Before and during a test
        "{Another parktest is running. Wait until it has ended.|The lock file that keeps two tests apart could not be opened.}",
        "An earlier test ended before every window was back. Run parktest restore first.",
        "The saved positions cannot be used, because {it is not an ordinary file|it belongs to another account"
            + "|it is larger than # bytes|this account may not open it|macOS gave error #|their folder is a link|something else has the name of their folder"
            + "|a link to their folder leads to nothing|it was moved or deleted just now}.",
        "{The saved positions are damaged.|The Mac has restarted since the positions were saved, so they fit no open window.} "
            + "Run parktest restore first.",
        "macOS did not say when it started, so the saved windows cannot be told apart from others.",
        "A test window of the last test may still be open, so its place is still saved. If it does not close by itself, quit "
            + "its application. Then run parktest restore again.",
        "The file with the saved positions was changed, replaced or moved meanwhile, so it was left as it is: @",
        "The saved positions have version #, and this parktest uses version #.",
        "parktest leaves the file as it is: @",
        "Run parktest restore again once that is corrected.",
        "The version of parktest that wrote it can still use it, unless the Mac has restarted since.",
        "No test can start before the file is restored or moved to another folder.",
        "OmniSpaceWM is running, and it would move the windows. Quit OmniSpaceWM first.",
        "OmniWM is running, and it would move the windows. Quit OmniWM first.",
        "gather-windows was not found beside parktest. It is needed if a window does not return.",
        "This version of macOS does not give the numbers of windows (_AXUIElementGetWindow).",
        "There is no place for the parking display, because macOS listed no display.",
        "macOS did not give the resolution of @, so it could not be compared. Try again.",
        "@, \(place), already has the numbers of the parking display.",
        "The application that runs this command was not found, so its windows could not be left out.",
        "macOS gave no window list.",
        "@ did not answer.",
        "No ordinary window is in view.",
        "No window was moved and no display was created.",
        "Not hidden, because {they are not ordinary windows or could not be identified"
            + "|no display shows a usable piece of them. gather-windows can bring them back}: %.",
        "Adding the parking display. The screens may blink.",
        "Hiding # window{|s} for # {second|minute}{|s}. Press Ctrl-C to stop.",
        "macOS moved windows because of the parking display. Returning them again: ^.",
        "@ moved its window # back by itself # times, so it was left there. It is in view \(place).",
        "Watching for windows that macOS moves late. Do not touch anything yet.",
        "Stopping. The windows return or close first, and then the parking display is removed.",
        // Sleep
        "The Mac slept, or is about to. Nothing is moved until the displays are steady.",
        "{The Mac slept for # seconds.|macOS announced sleep, but the Mac did not sleep.}",
        "The displays did not become steady within # {second|minute}{|s}.",
        "macOS removed the parking display during sleep. parktest does not create it again.",
        "After that, the windows were here:",
        "  @ from @: {closed, minimized or hidden|\(place), on {no display|OmniSpaceWM Parking|@}}",
        // Why it stopped
        "The positions of the windows could not be saved, so no window was moved.",
        "The Mac slept, so the test stopped.",
        "The displays did not become steady within # {second|minute}{|s} after the Mac woke, so the test stopped.",
        "The test was stopped early.",
        "macOS moved a physical display because of the parking display, so the test stopped.",
        "A physical display moved while the mouse or the keyboard was used. You may have moved it yourself, so it was not "
            + "put back and the test stopped.",
        "A physical display could not be returned to its place, so the test stopped.",
        "A physical display was connected, disconnected or changed, so the test stopped.",
        "The displays kept changing, so the test stopped.",
        "macOS did not list the displays any more, so the test stopped.",
        "macOS did not create the parking display.",
        "The parking display was created, but macOS did not list it.",
        "macOS gave the parking display other numbers, so the test stopped.",
        "macOS refused to place the parking display.",
        "macOS put the parking display somewhere else, \(place), so the test stopped.",
        "macOS made the parking display a mirror, so the test stopped.",
        "The parking display moved or disappeared, so the test stopped.",
        "@ did not answer, so the test stopped.",
        "The window of @ {was closed|could not be hidden}, so the test stopped.",
        // The result
        "The physical displays are NOT the same as at the start:",
        "  @: {not connected|was not connected at the start|\(display)}",
        "    At the start: \(display)",
        "{This may be a result of the parking display. C|parktest did not undo this. If you did not make the change "
            + "yourself, c}orrect the display settings in System Settings > Displays before you run anything else.",
        "{Once every display is where it was, you can run the test again with"
            + "|Every display went back when the parking display was removed. To continue anyway, use} --put-back: "
            + "parktest then returns a display that macOS moves to exactly where it was.",
        "Every display is back where it was.",
        "macOS did not describe every display at the end, so this comparison is incomplete: ^. Run parktest plan now to check.",
        "Not every window returned to its place: ^. Look for it, or run @",
        "The saved positions could not be deleted. Delete this file: @",
        "The saved positions could not be updated, so parktest restore would return every window again.",
        "The displays changed or the Mac slept at the end, so the place of every window is still saved. Run parktest "
            + "restore to try again.",
        "The place of each window that is not back is still saved. Run parktest restore to try again.",
        "The parking display is still there. macOS should remove it when parktest ends, and a physical display can still "
            + "move then. Run parktest plan now to check the displays.",
        "1. Did the windows stay where they were put?",
        "  @ from @: {not tested|not measured|it was \(unseen)|{yes|no}, {within 1 point of|up to # points from} its place"
            + "{|, its size changed from \(size) to \(size)}, {no part on a physical display|a part of it was on ^}, "
            + "measured for # seconds{|, {then|and for a time} it was \(unseen)}}",
        "2. Did the windows return to their place, at the right size?",
        "  @ from @: {no, it is minimized, or its application is hidden. \(start)"
            + "|no, {it is \(place)|it is out of reach}. The application does not report it, so it is on another Space, "
            + "or closed but kept. \(start)"
            + "|no, {it is \(place)|it is not known where it is}. The application did not answer. \(start)"
            + "|no, macOS did not say where it is. \(start)"
            + "|not certain, {|it is \(place)}, but {its application did not answer the request to return it, so it can "
            + "still move|macOS did not confirm that a display shows it there}. \(start)"
            + "|no, {|it is \(place)}. It was back, and was then moved during a click or a key press. \(start)"
            + "|no, {|it is \(place)}. It moved away by itself # time{|s} after it was back. \(start)"
            + "|no, {it is \(place)|it was closed}. \(start)"
            + "|yes, \(place){|, but its display changed, so this can be another place on that display}. \(start)"
            + "|its display changed, so it is now \(place). Its original place is not saved any more. \(start)"
            + "|not tested}{|. On the way back, its size was \(size)}",
        "3. Did the physical displays stay where they were?",
        "  @: yes{|, while the parking display was there}",
        "  @: no, {moved by # across and # down|changed to \(display)|not listed by macOS} "
            + "{while parktest was changing no display|\(step)}{| and again \(step)}, for # seconds, "
            + "{and it has not gone back|then it was put back|then it went back by itself}",
        "All physical displays are the same as at the start: position, resolution and refresh rate.",
        "Parking display: {macOS listed it as {OmniSpaceWM Parking|@, not as OmniSpaceWM Parking}, |macOS gave this program no name "
            + "for it. Look in System Settings > Displays during a test. It has }vendor #, product #, serial #.",
        "The put-back lasts only until parktest ends. Run parktest plan now to check the displays.",
    ]
}
