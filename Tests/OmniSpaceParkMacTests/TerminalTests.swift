import Darwin
import Foundation
import Testing

@testable import OmniSpaceParkMac

@Suite struct TerminalTests {
    /// Then `gather-windows` never opens the list of the permission.
    @Test func outputThatIsReadByAProgramIsNoTerminal() throws {
        var (main, terminal): (Int32, Int32) = (-1, -1)
        try #require(openpty(&main, &terminal, nil, nil, nil) == 0)
        defer { for descriptor in [main, terminal] { close(descriptor) } }
        #expect(areTerminals([terminal, terminal]))
        let pipe = Pipe()
        let nowhere = open("/dev/null", O_WRONLY)
        let path = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())").path
        let file = open(path, O_WRONLY | O_CREAT, 0o600)
        defer {
            for descriptor in [nowhere, file] { close(descriptor) }
            unlink(path)
        }
        for descriptor in [pipe.fileHandleForWriting.fileDescriptor, nowhere, file, -1] {
            #expect(!areTerminals([descriptor, terminal]) && !areTerminals([terminal, descriptor]) && !areTerminals([descriptor, descriptor]))
        }
    }
}
