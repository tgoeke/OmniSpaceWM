/// What to do with a window that its application reports. It is decided twice: when all windows are read, and
/// again just before the window is moved.
enum Choice: Equatable, Sendable {
    /// The first three were hidden on purpose, so they are counted and left alone.
    case inHiddenApplication, minimized, fullscreen
    /// A dialog, a panel or a helper window.
    case other
    case leave
    case move(isLost: Bool)

    init(_ window: AppWindow, inHiddenApplication: Bool, displays: [Display], target: Display, all: Bool) {
        let isLost = displays.lose(window.frame)
        self = if window.kind == .other { .other }
            else if inHiddenApplication { .inHiddenApplication }
            else if window.kind == .minimized { .minimized }
            else if window.kind == .fullscreen { .fullscreen }
            else if isLost || all && !window.frame.isInside(target.usable) { .move(isLost: isLost) }
            else { .leave }
    }

    /// Whether the window is in view as far as its kind says, so that its place decides.
    var mayMove: Bool {
        switch self {
        case .leave, .move: true
        case .inHiddenApplication, .minimized, .fullscreen, .other: false
        }
    }
}
