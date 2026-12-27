/// The number behind each message of a tool. docs/message-codes.md explains them. Never change a number or use it for
/// something else, because people look up what an older version printed. `gather-windows` has 1001 to 1099 for problems
/// and 1101 to 1199 for the rest. `parktest` gets 2001 and up, and `osrec` 3001 and up.
public enum MessageCode: Int, CaseIterable, Sendable {
    case noPermission = 1001
    case windowManagerIsRunning = 1002
    case noDisplay = 1003
    case noAnswerFromMacOS = 1004
    case displaysChanged = 1005
    case notFullyVisible = 1006
    case notMoved = 1007
    case notFinished = 1008
    case noAnswer = 1009
    case mayNotControl = 1010
    case notReported = 1011
    case stillOutOfReach = 1012
    case dialog = 1013
    case nowOutOfReach = 1014
    case notChecked = 1015
    case logIsNotComplete = 1016
    case noLog = 1017
    case settingsMistakes = 1018
    case badArguments = 1019

    case nothingLost = 1101
    case allAreThere = 1102
    case wouldMove = 1103
    case moved = 1104

    var isProblem: Bool { rawValue % 1000 < 100 }
    var text: String { "\(isProblem ? "ERR" : "MSG"): \(rawValue)" }
    /// For a line of its own, behind a list.
    var line: String { "  \(text)" }
}
