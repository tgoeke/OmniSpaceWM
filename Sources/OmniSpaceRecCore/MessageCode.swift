/// The number behind each message. docs/message-codes.md explains them. Never change a number or use it for something else,
/// because people look up what an older version printed. Problems have 3001 to 3099, and other results 3101 to 3199.
enum MessageCode: Int, CaseIterable, Sendable {
    case notEnoughData = 3001
    case layoutProblems = 3002
    case recorderNotRunning = 3003
    case recorderNotRunningForeignItem = 3004
    case nothingRecorded = 3005
    case appDoesNotAnswer = 3006
    case appRefuses = 3007
    case appAnswerUnusable = 3008
    case appDoesNotFit = 3009
    case lastRecordingIncomplete = 3010
    case markIncomplete = 3011
    case recordingNotWritten = 3012
    case alreadyRecording = 3013
    case onlyOmniSpaceWM = 3014
    case unsafeLogFolder = 3015
    case sharedLogFolder = 3016
    case oldLogFolder = 3017
    case oldRecordings = 3018
    case logFolderBusy = 3019
    case recordingsError = 3020
    case foreignLoginItem = 3021
    case foreignJob = 3022
    case notExecutable = 3023
    case loginItemNotWritten = 3024
    case loginItemNotRemoved = 3025
    case recorderNotStarted = 3026
    case recorderNotStopped = 3027
    case recorderNotChecked = 3028
    case oldRecorderInstalled = 3029
    case oldLoginItemChanged = 3030
    case oldRecorderRunning = 3031
    case oldRecorderNotChecked = 3032
    case variablesIgnored = 3033
    case ownPathUnknown = 3034
    case unexpectedError = 3035
    case recorderNotRunningWithItem = 3036
    case ownFolderNotUsed = 3037
    case checkNotAnswered = 3038
    case connectionInterrupted = 3039
    case linesUnreadable = 3040
    case wrongUsage = 3041
    case cliNotStarted = 3042

    case recordingWithoutApp = 3101
    case noLayoutProblems = 3102
    case recording = 3103
    case marked = 3104
    case installed = 3105
    case uninstalled = 3106
    case wasNotInstalled = 3107

    var isProblem: Bool { rawValue % 1000 < 100 }
    var text: String { "\(isProblem ? "ERR" : "MSG"): \(rawValue)" }
}
