import Foundation
import Testing

@testable import OmniSpaceParkMac

@Suite struct NameInSettingsTests {
    /// iTerm2 calls itself so in the menu bar, and its file is iTerm.app.
    @Test func isTheNameOfTheFileAndNotOfTheMenuBar() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
        let contents = folder.appending(path: "iTerm.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let info = ["CFBundleName": "iTerm2", "CFBundleIdentifier": "com.example.iterm", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
        #expect(RunningMac.nameInSettings(atPath: folder.appending(path: "iTerm.app").path) == "iTerm")
        #expect(RunningMac.nameInSettings(atPath: "/nowhere/Notes.app") == "Notes")
    }
}
