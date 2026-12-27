import Darwin

/// Whether somebody sees what is written there. False for a pipe, a file and /dev/null, so also in every test and script
/// that reads the output.
public func areTerminals(_ descriptors: [Int32]) -> Bool { descriptors.allSatisfy { isatty($0) == 1 } }
