/// The number behind each problem that a tool prints. docs/error-codes.md explains them. Never change a number or use
/// it for something else, because people look up what an older version printed. `gather-windows` has 1001 and up,
/// `parktest` gets 2001 and up, and `osrec` 3001 and up.
public enum ErrorCode: Int, CaseIterable, Sendable {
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

    var text: String { "ERR: \(rawValue)" }
    /// For a line of its own, behind a list.
    var line: String { "  \(text)" }
}
