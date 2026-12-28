import AppKit
import Darwin
import Foundation
import Testing

@testable import OmniSpaceParkMac

@Suite struct TerminalTests {
    /// iTerm2 was restarted, and its open sessions belong to its helper.
    @Test func aTerminalThatIsNoParentIsFoundByItsIdentifier() {
        let iTerm = ["__CFBundleIdentifier": "com.example.iterm"]
        func toName(_ found: Int32?, _ environment: [String: String], _ policies: NSApplication.ActivationPolicy...) -> Int32? {
            RunningMac.terminalToName(found, environment: environment) { id in
                id == "com.example.iterm" ? policies.enumerated().map { (Int32($0.offset + 1), $0.element) } : []
            }
        }
        #expect(toName(nil, iTerm, .regular) == 1)
        #expect(toName(nil, iTerm, .accessory, .regular) == 2)
        #expect(toName(77, iTerm, .regular) == 77)
        #expect(toName(nil, iTerm) == nil && toName(nil, iTerm, .accessory, .prohibited) == nil)
        #expect(toName(nil, [:], .regular) == nil)
        #expect(toName(nil, ["__CFBundleIdentifier": "com.example.other"], .regular) == nil)
    }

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
