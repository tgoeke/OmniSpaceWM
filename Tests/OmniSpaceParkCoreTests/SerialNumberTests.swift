import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore
@testable import OmniSpaceParkMac

/// macOS remembers the windows of a display with the same numbers, so no serial number is used twice.
@MainActor
@Suite final class SerialNumberTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
    private lazy var folder = SavedFolder(path: root.path + "/ospark")

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit {
        chmod(root.path + "/ospark", 0o700)
        try? FileManager.default.removeItem(at: root)
    }

    private func run(_ change: (FakeParkingMac) -> Void = { _ in }) throws -> (mac: FakeParkingMac, report: ParkingReport) {
        let mac = FakeParkingMac()
        mac.folder = folder
        change(mac)
        return (mac, try #require(ParkingTest(.testWindows(putBack: false), on: mac, settings: Settings())).run())
    }

    private var savedText: String? { try? String(contentsOfFile: folder.serialFile, encoding: .utf8) }

    @Test func eachRunUsesTheNextNumber() throws {
        let first = try run()
        let serial = try #require(first.mac.serials.first)
        #expect(first.report.status == 0 && first.report.logText.contains("serial \(serial)."))
        #expect(ParkingDisplay.serials.contains(serial) && savedText == "\(serial)\n")
        let second = try run()
        #expect(second.report.status == 0 && second.mac.serials == [serial + 1] && savedText == "\(serial + 1)\n")
    }

    /// Before the display is created, so that it is used up even if the Mac crashes then.
    @Test func savesTheNumberFirst() throws {
        var saved: String?
        let (mac, _) = try run { mac in mac.onCreate = { [self] in saved = savedText } }
        #expect(saved == "\(mac.serials[0])\n")
        #expect(try run { $0.createdDisplay = nil }.mac.serials == [mac.serials[0] + 1])
        #expect(try run().mac.serials == [mac.serials[0] + 2])
    }

    /// The disk can be slow.
    @Test func createsNoDisplayIfTheUserStopsMeanwhile() throws {
        let (mac, report) = try run { mac in mac.onSerial = { mac.stopWasRequested = true } }
        #expect(mac.serials.count == 1 && !mac.actions.contains(.create), "\(report.logText)")
        #expect(report.lines == ["The test was stopped early. MSG: 2104"])
    }

    /// The lock comes first, so two runs that start at once cannot get the same number.
    @Test func aRunWithoutTheLockTakesNoNumber() throws {
        #expect(try run { $0.lockResult = .busy }.mac.serials.isEmpty && savedText == nil)
    }

    @Test(arguments: ["", "damaged", "20311", "20312", "0", "-5", "4294967295", "99999999999"])
    func aDamagedFileHoldsUpNothing(_ text: String) throws {
        _ = folder.nextSerial(besides: [])
        try text.write(toFile: folder.serialFile, atomically: false, encoding: .utf8)
        let (mac, report) = try run()
        #expect(report.status == 0 && ParkingDisplay.serials.contains(mac.serials[0]) && savedText == "\(mac.serials[0])\n")
    }

    /// The next run would read the same old number again.
    @Test func aNumberThatCannotBeSavedIsAtRandom() throws {
        let first = folder.nextSerial(besides: [])
        #expect(chflags(folder.serialFile, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(folder.serialFile, 0) }
        let (mac, report) = try run()
        #expect(report.status == 0 && mac.serials[0] != first + 1)
        let others = (1...20).map { _ in folder.nextSerial(besides: []) }
        #expect(Set(others).count == 20 && others.allSatisfy(ParkingDisplay.serials.contains) && !others.contains(first + 1))
        #expect(savedText == "\(first)\n")
        #expect(ParkingDisplay.serials.contains(SavedFolder(path: "/no/such/folder/at/all").nextSerial(besides: [])))
    }

    @Test func skipsTheNumbersOfConnectedDisplays() {
        let first = ParkingDisplay.serials.lowerBound
        #expect(ParkingDisplay.serial(after: first, besides: [first + 1, first + 2]) == first + 3)
        #expect(ParkingDisplay.serial(after: ParkingDisplay.serials.upperBound, besides: [first]) == first + 1)
        #expect(!ParkingDisplay.serials.contains(20311) && !ParkingDisplay.serials.contains(20312))
    }

    /// Saved positions, also those that were set aside, are other files.
    @Test func theNumberIsNoSavedPosition() throws {
        _ = folder.nextSerial(besides: [])
        #expect(try folder.read() == nil && folder.setAsideFiles().isEmpty && !folder.mayBeOfUse(macStart: "start"))
    }

    /// `gather-windows` compares only the other two numbers.
    @Test(arguments: [20311, 1, 0x1000_0000, 0x7FFF_FFFF] as [UInt32])
    func theDisplayIsRecognizedWithAnySerialNumber(_ serial: UInt32) {
        let parking = display(
            99, "Any", rect(5052, 1929, 1920, 3900), vendor: ParkingDisplay.vendor, product: ParkingDisplay.product, serial: serial)
        let mac = FakeParkingMac(displays: deskDisplays + [parking])
        #expect(mac.displays.physical == deskDisplays)
        let displays = mac.usableDisplays(mac.displays)
        #expect(displays.last?.isParking == true && !displays.reach(rect(5100, 2000, 800, 600)))
    }
}
