import Darwin
import OmniSpaceParkCore

/// When the Mac and a process started.
enum Starts {
    /// macOS makes a new one at each start. The start time would change with the clock.
    static let mac: String? = {
        var code = [UInt8](repeating: 0, count: 64)
        var size = code.count
        guard sysctlbyname("kern.bootsessionuuid", &code, &size, nil, 0) == 0 else { return nil }
        let text = String(decoding: code.prefix(size).prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }()

    /// In microseconds since 1970, as macOS noted it then. Nil if there is no such process.
    static func process(_ pid: Int32) throws(NoAnswer) -> Int? {
        guard let start = try entry(of: pid)?.p_un.__p_starttime else { return nil }
        return Int(start.tv_sec) * 1_000_000 + Int(start.tv_usec)
    }

    /// False also for one that is ending. Its windows can be gone already, but macOS still knows the process.
    static func isAlive(_ pid: Int32) -> Bool {
        guard let entry = try? entry(of: pid) else { return false }
        return Int32(entry.p_stat) != SZOMB && entry.p_flag & P_WEXIT == 0
    }

    static func alive(_ pids: [Int32]) -> Set<Int32> { Set(pids.filter(isAlive)) }

    /// Nil if there is no such process.
    private static func entry(of pid: Int32) throws(NoAnswer) -> extern_proc? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &process, &size, nil, 0) == 0 else { throw NoAnswer() }
        return size > 0 ? process.kp_proc : nil
    }
}
