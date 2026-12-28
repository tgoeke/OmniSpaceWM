public struct GatherOptions: Equatable, Sendable {
    public static let usage = """
        Usage: gather-windows [--all] [--dry-run] [--force]
               gather-windows --version
               gather-windows --help
          --all      move every ordinary window to the main display, not only those out of reach
          --dry-run  list what would move, and move nothing
          --force    run even if OmniSpaceWM or OmniWM is running
          --version  print the version, and do nothing else
          --help     print this text, and do nothing else
        """

    public struct Unknown: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public var all = false
    public var dryRun = false
    public var force = false
    public var version = false
    public var help = false

    public init() {}

    public init(_ arguments: [String]) throws(Unknown) {
        // Whatever else was typed, somebody who asks for help wants no window moved.
        if asksForHelp(arguments) {
            help = true
            return
        }
        for argument in arguments {
            switch argument {
            case "--all": all = true
            case "--dry-run": dryRun = true
            case "--force": force = true
            case "--version": version = true
            default: throw Unknown(description: "Unknown option \(argument).")
            }
        }
    }

    /// How a log calls the run.
    public var logTitle: String {
        "gather-windows" + (all ? " --all" : "") + (dryRun ? " --dry-run" : "") + (force ? " --force" : "")
    }
}

func asksForHelp(_ arguments: [String]) -> Bool { arguments.contains("--help") || arguments.contains("-h") }
