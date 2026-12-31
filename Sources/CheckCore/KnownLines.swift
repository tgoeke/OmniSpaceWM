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
    /// `*` for a whole one, `!` for one from 1, `+` for one from 2, `~` for the
    /// name of a log, and `{a|b}` for one of several texts.
    private static func pattern(_ template: String, _ name: String) -> NSRegularExpression {
        let counted = name + #" \([0-9]+\)"#
        let text = template.map { character in
            switch character {
            case "@": name
            case "^": "\(name)(?:, \(name))*"
            case "%": "\(counted)(?:, \(counted))*"
            case "#": #"-?[0-9]+(?:\.[0-9]+)?"#
            case "*": "[0-9]+"
            case "!": "[1-9][0-9]*"
            case "+": "(?:[2-9]|[1-9][0-9]+)"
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

    private static let reopen = "{Quit and reopen the application|Run \"parktest restore\" first}."

    private static let gather = [
        // Nothing is wrong
        "{Would move|Moved} {one window|+ windows} to {the main display|the largest visible display}:",
        "  @: !",
        "MSG: {1103|1104}",
        "No windows out of reach on the visible Spaces. {|[Skipped: * minimized, * fullscreen, * hidden] }MSG: 1101",
        "Every standard window is already on {the main display|the largest visible display}. "
            + "{|[Skipped: * minimized, * fullscreen, * hidden] }MSG: 1102",
        "[Skipped: * minimized, * fullscreen, * hidden]",
        // Nothing was done
        "{@|The application that runs this command} needs permission to control other applications. Allow it in System "
            + "Settings > Privacy & Security > {System & App Protection Override|Device Control and Data Access}, then run the "
            + "command again. ERR: 1001",
        "{@|The application that runs this command} needs permission to move the windows of {this application|these applications}:",
        "  @",
        "Add {@|the application that runs this command} in System Settings > Privacy & Security > "
            + "System & App Protection Override, then run the command again.",
        "In System Settings > Privacy & Security > System & App Protection Override, click ⓘ beside "
            + "{@|the application that runs this command}, add {the application and set it|the applications and set them} to Always. "
            + "Then run the command again.",
        "ERR: 1001",
        "{OmniSpaceWM|OmniWM} is running. Quit it first, or use --force. ERR: 1002",
        "Mission Control is open. Close it, then run the command again. ERR: 1022",
        "No visible display was found. ERR: 1003",
        "Nothing was moved.",
        "macOS did not answer. Nothing was moved. ERR: 1004",
        // Something may be left
        "The displays may have changed. Run the command again. ERR: 1005",
        "Moved {one window, but it's not fully visible or has|+ windows, but they're not fully visible or have} the wrong size:",
        "Could not move {one window|+ windows}:",
        "{One window|+ windows} may not have moved in time. Run this again:",
        "ERR: {1006|1007|1008}",
        "{One application did not answer (@)|+ applications did not answer (^)}. ERR: 1009",
        "{No windows out of reach were found, but one application|One application|No windows out of reach were found, but + applications|"
            + "+ applications} could not be checked.",
        "To include {it, add it|them, add them} for {@|your terminal application} in System Settings > Privacy & Security > "
            + "System & App Protection Override and set {it|them} to Always.",
        "ERR: 1010",
        "Could not move {one application window|+ application windows} (@). \(reopen) ERR: 1011",
        "{One application window (@) is|+ application windows (@) are} still out of reach. \(reopen) "
            + "ERR: 1012",
        "Could not move {one application dialog or panel|+ application dialogs or panels} (@). ERR: 1013",
        "{One application window (@) is|+ application windows (@) are} now out of reach. Run the command again. ERR: 1014",
        "{One application window|+ application windows} (@) may have moved. ERR: 1020",
        "{One application window|+ application windows} (@) may {be|have been} invisible. MSG: 1105",
        "{One application window|+ application windows} (@) may still be invisible. "
            + "Click @ in the Dock, then choose Window > Center in the menu bar. ERR: 1021",
        "+ application windows (@, ^) may still be invisible. "
            + "Click each application in the Dock, then choose Window > Center in the menu bar. ERR: 1021",
        "Some windows could not be checked. Run the command again. ERR: 1015",
        "The log of this run is not complete: @/~ ERR: 1016",
        "The log could not be written in @ ERR: 1017",
        "The defaults were used. ERR: 1018",
    ]

    private static let size = "# x # points"
    private static let place = "at (#, #), \(size)"
    private static let display = "\(place), scale {not reported|#x}, {# Hz|refresh rate not reported}{|, mirrored}"
    private static let unseen = "{closed|closed, minimized or hidden, or macOS did not say where it was}"
    private static let step =
        "while {the parking display was {added|placed|removed}|the Mac slept or woke}"
    private static let start = "At the start: \(place), scale #x"

    private static let one = "{One application window|+ application windows}"
    private static let isOrAre = "{it is|they are}"

    /// Those that `parktest apps` can print, and its details, which it prints only if there is no log.
    private static let parktest = [
        // Before and during a test
        "Window positions of an earlier test are still saved. Run \"parktest restore\" first. ERR: 2001",
        "The saved window positions are damaged. Run \"parktest restore\" first. ERR: 2068",
        "Another parktest is running. Wait until it ends. ERR: 2002",
        "It is not known whether another parktest is running, because the lock file could not be opened. ERR: 2003",
        "{OmniSpaceWM|OmniWM} is running. Quit it first. ERR: 2004",
        "gather-windows is missing. Put it in the folder of parktest. ERR: 2006",
        "This version of macOS cannot create the parking display. ERR: 2007",
        "parktest cannot identify windows on this version of macOS. ERR: 2008",
        "The terminal application was not found, so no window was hidden. ERR: 2016",
        "There is no window to hide. ERR: 2017",
        "A parking display is already present (@). Wait until it is gone, then try again. ERR: 2018",
        "macOS did not give the resolution of @. Try again. ERR: 2019",
        "macOS did not say when the Mac started. Run the command again. ERR: 2020",
        "Adding the parking display. The screens may blink.",
        "Hiding {one window|+ windows} for # {second|minute}{|s}. Press Ctrl-C to stop.",
        "macOS moved windows. Returning them (^).",
        "Checking that the windows stay. Do not touch anything yet.",
        "The Mac slept. Waiting for the displays to stabilize.",
        "Stopping. Waiting until every window is back.",
        // Why it stopped
        "The window positions could not be saved, so no window was moved. ERR: 2021",
        "The Mac slept, so the test stopped. ERR: 2022",
        "The displays did not stabilize after the Mac slept, so the test stopped. ERR: 2023",
        "macOS rearranged the displays. Run the test again with --put-back. ERR: 2024",
        "A display was moved during the test so the test stopped. ERR: 2025",
        "A display could not be put back, so the test stopped. ERR: 2026",
        "A display was connected, disconnected or changed, so the test stopped. ERR: 2027",
        "The displays kept changing, so the test stopped. ERR: 2028",
        "macOS did not list the displays, so the test stopped. ERR: 2029",
        "macOS did not create the parking display, so the test stopped. ERR: 2030",
        "The parking display did not appear, so the test stopped. ERR: 2031",
        "macOS gave the parking display wrong numbers, so the test stopped. ERR: 2032",
        "macOS did not put the parking display in its place, so the test stopped. ERR: 2033",
        "macOS mirrored the parking display, so the test stopped. ERR: 2034",
        "The parking display moved or disappeared, so the test stopped. ERR: 2035",
        "@ did not answer, so the test stopped. ERR: 2037",
        // What is left
        "@ is not as before. Correct it in System Settings > Displays. ERR: 2043",
        "@ is no longer connected. Reconnect it, then run \"parktest plan\" to check the displays. ERR: 2044",
        "@ was connected during the test. ERR: 2045",
        "The displays could not be compared (^). Run \"parktest plan\" to check them. ERR: 2046",
        "The parking display is still present. Run \"parktest plan\" to check the displays. ERR: 2047",
        "\(one) did not return (^). Run \"parktest restore\", then \"gather-windows\" if \(isOrAre) still missing. ERR: 2048",
        "\(one) did not return, because \(isOrAre) minimized or hidden (^). Show {it|them}, then run \"parktest restore\". ERR: 2050",
        "\(one) did not return, because \(isOrAre) closed or on another Space (^). Switch to that Space, then run "
            + "\"parktest restore\". ERR: 2051",
        "You may have moved {one application window|+ application windows} (^). Run \"parktest restore\" to return {it|them}. ERR: 2052",
        "{One application window was|+ application windows were} closed (^). ERR: 2053",
        "\(one) moved, changed or could not be measured during the test (^). Run \"parktest log\" to see how. ERR: 2054",
        "The parking display took longer than expected to disappear. ERR: 2075",
        "{A window|Windows} of {another application|+ other applications} moved during the test (^). Check where \(isOrAre) now. ERR: 2076",
        "macOS gave the parking display the wrong name (@). ERR: 2056",
        "The displays changed or the Mac slept at the end. Run \"parktest restore\" to return every window. ERR: 2059",
        "The saved window positions file was changed or could not be checked. Run \"parktest restore\". ERR: 2062",
        "The saved window positions could not be deleted. Delete this file: @ ERR: 2063",
        "The saved window positions could not be updated. The next \"parktest restore\" will return every window again. ERR: 2064",
        "A test window may still be open. Quit its application (@), then run \"parktest restore\". ERR: 2065",
        "The saved window positions cannot be used, because {it is not an ordinary file|it belongs to another account"
            + "|it is larger than # bytes|this account may not open it|macOS gave error #|their folder is a link|something else has the name of their folder"
            + "|a link to their folder leads to nothing|it was moved or deleted just now}. Correct that, then run "
            + "\"parktest restore\": @ ERR: 2066",
        "Another version of parktest saved the window positions. Run \"parktest restore\" with that version. ERR: 2067",
        // Nothing is wrong
        "{One window was|+ windows were} hidden and returned. The displays are as before. MSG: 2101",
        "The test was stopped early. MSG: 2104",
        "{One application window kept moving itself and was|+ application windows kept moving themselves and were} left in view (^). MSG: 2105",
        "{|{One window was|+ windows were} hidden and returned. }@ {moved|changed} and {is back|was put back. Run \"parktest plan\" to check the displays}. MSG: 2106",
        "{One application window stays|+ application windows stay} in view, because \(isOrAre) not ordinary or could not be "
            + "identified (^). MSG: 2110",
        "{One application window is|+ application windows are} already out of reach (^). Run \"gather-windows\" after the test. MSG: 2111",
        // The details
        "Details:",
        "The displays did not become steady within # {second|minute}{|s} after the Mac woke.",
        "The test stopped, because macOS moved a physical display.",
        "Not hidden: %",
        "It moved while the mouse or the keyboard was used, so parktest did not put it back.",
        "macOS put the parking display \(place).",
        "The saved positions are damaged.",
        "The Mac has restarted since the positions were saved.",
        "The file was changed, replaced or moved, or could not be checked, so it was left as it is: @",
        "The file has version #, and this parktest uses version #: @",
        "The place of each window that is not back is still saved.",
        "@ moved its window # back by itself # times, so it was left there. It is in view \(place).",
        "{The Mac slept for # seconds.|macOS announced sleep, but the Mac did not sleep.}",
        "The displays did not become steady within # {second|minute}{|s}.",
        "macOS removed the parking display during sleep. parktest does not create it again.",
        "After that, the windows were here:",
        "  @ from @: {closed, minimized or hidden|\(place), on {no display|OmniSpaceWM Parking|@}}",
        "{The physical displays are|When macOS last listed the physical displays, they were} NOT the same as at the start:",
        "  @: {not connected|was not connected at the start|\(display)}",
        "    At the start: \(display)",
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
        "These windows moved, and parktest did not choose them:",
        "  @, window #: at the start \(place){|, then on the parking display \(place)}, at the end {\(place)|closed|not known}",
        "Parking display: {macOS listed it as {OmniSpaceWM Parking|@, not as OmniSpaceWM Parking}, |macOS gave this program no name "
            + "for it. Look in System Settings > Displays during a test. It has }vendor #, product #, serial #.",
        "The put-back lasts only until parktest ends.",
    ]
}
