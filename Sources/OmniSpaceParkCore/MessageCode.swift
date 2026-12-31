/// The number behind each message of a tool. docs/message-codes.md explains them. Never change a number or use it for
/// something else, because people look up what an older version printed. `gather-windows` has 1001 to 1099 for problems
/// and 1101 to 1199 for the rest, and `parktest` has 2001 to 2099 and 2101 to 2199. A message of both has one number of
/// `gather-windows`. `osrec` gets 3001 and up.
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
    case mayHaveMoved = 1020
    case wrongPosition = 1021
    case missionControlIsOpen = 1022

    case nothingLost = 1101
    case allAreThere = 1102
    case wouldMove = 1103
    case moved = 1104
    case mayBeInvisible = 1105

    // parktest does not start
    case lastTestNotFinished = 2001
    case anotherParktest = 2002
    case noLock = 2003
    case managerIsRunning = 2004
    case correctSettings = 2005
    case noGatherWindows = 2006
    case noParkingDisplay = 2007
    case noWindowNumbers = 2008
    case noTestApp = 2009
    case testAppIsRunning = 2010
    case positionNotDeleted = 2011
    case appNotOpen = 2012
    case appNotClear = 2013
    case appHasCopies = 2014
    case noWindowInView = 2015
    case noTerminal = 2016
    case nothingToHide = 2017
    case parkingDisplayExists = 2018
    case noResolution = 2019
    case noMacStart = 2020

    // Why a test stopped
    case notSaved = 2021
    case slept = 2022
    case unsteadyAfterSleep = 2023
    case displaysRearranged = 2024
    case displayMovedDuringInput = 2025
    case putBackFailed = 2026
    case displaysChangedInTest = 2027
    case displaysUnsteady = 2028
    case displaysNotListed = 2029
    case notCreated = 2030
    case notShown = 2031
    case wrongNumbers = 2032
    case notPlaced = 2033
    case mirrored = 2034
    case parkingDisplayLost = 2035
    case testWindowNotOpened = 2036
    case applicationSilent = 2037
    case appWindowNotOpened = 2038
    case windowClosedInTest = 2039
    case notHidden = 2040
    case didNotQuit = 2041
    case didNotReopen = 2042

    // What a test or `restore` left
    case displayNotAsBefore = 2043
    case displayGone = 2044
    case displayAdded = 2045
    case displaysNotCompared = 2046
    case parkingDisplayLeft = 2047
    case notReturned = 2048
    case notReturnedByRestore = 2049
    case notReturnedHidden = 2050
    case notReturnedElsewhere = 2051
    case movedByOwner = 2052
    case windowClosed = 2053
    case windowChanged = 2054
    case testWindowNotReturned = 2055
    case wrongName = 2056
    case testAppStillRuns = 2057
    case notMeasured = 2058
    case changedAtTheEnd = 2059
    case restoreUnsteady = 2060
    case managerOpened = 2061

    // The saved positions
    case savedByAnother = 2062
    case savedNotDeleted = 2063
    case savedNotUpdated = 2064
    case testWindowOpen = 2065
    case savedUnusable = 2066
    case savedByOtherVersion = 2067
    case savedDamaged = 2068
    case savedBeforeRestart = 2069
    case notSetAside = 2070
    case earlierUsable = 2071
    case earlierUnusable = 2072
    case earlierGone = 2073
    case earlierUnknown = 2074
    case parkingDisplayLate = 2075
    case othersMoved = 2076

    case hiddenAndReturned = 2101
    case returned = 2102
    case nothingToRestore = 2103
    case stoppedEarly = 2104
    case leftInView = 2105
    case displayIsBack = 2106
    case gatherHint = 2107
    case fought = 2108
    case reopened = 2109
    case notHiddenKinds = 2110
    case alreadyOutOfReach = 2111

    var isProblem: Bool { rawValue % 1000 < 100 }
    /// Whether a printed line ends with the number of a problem. A line with the name of an application begins with spaces.
    static func isProblem(_ line: String) -> Bool {
        !line.hasPrefix(" ") && allCases.contains { $0.isProblem && line.hasSuffix($0.text) }
    }
    var text: String { "\(isProblem ? "ERR" : "MSG"): \(rawValue)" }
}
