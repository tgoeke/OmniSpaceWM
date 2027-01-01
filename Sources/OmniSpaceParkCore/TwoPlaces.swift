import CoreGraphics

/// Where a window is, as its application and macOS report it. If the two are apart, the window can be invisible although
/// macOS lists it as in view, and neither place can be trusted.
struct TwoPlaces: Equatable, Sendable {
    var reported: CGRect
    var listed: CGRect

    /// In points. Rounding causes about one.
    private static let largestOffset: CGFloat = 10
    /// Between two windows, if each of them is that far off.
    static let largestBarOffset = 2 * largestOffset

    var areApart: Bool { hypot(reported.minX - listed.minX, reported.minY - listed.minY) > Self.largestOffset }

    private static func areClose(_ one: CGFloat, _ other: CGFloat) -> Bool { abs(one - other) <= largestOffset }

    /// Whether they differ by a few points at most, also in width and height.
    var agree: Bool { !areApart && Self.areClose(reported.width, listed.width) && Self.areClose(reported.height, listed.height) }

    /// That of macOS, and that of the application too if they differ only by that.
    var forMacOS: [CGRect] { agree ? [listed, reported] : [listed] }

    /// Whether the window is out of reach with this size, at both places. `other` is the size from the other source. A few points more or less
    /// decide nothing, so a width or height that is close to that of the other source counts too.
    func lose(_ size: CGSize, besides other: CGSize, _ isLost: (CGRect) -> Bool) -> Bool {
        let widths = Self.areClose(size.width, other.width) ? [size.width, other.width] : [size.width]
        let heights = Self.areClose(size.height, other.height) ? [size.height, other.height] : [size.height]
        return [reported.origin, listed.origin].allSatisfy { origin in
            widths.allSatisfy { width in heights.allSatisfy { isLost(CGRect(x: origin.x, y: origin.y, width: width, height: $0)) } }
        }
    }

    /// For a window that only macOS has in reach. Whether that is enough, because its application has it there too, but for a few points.
    func agreeInReach(on displays: [Display]) -> Bool {
        !areApart && displays.reach(listed) && !lose(reported.size, besides: listed.size) { displays.lose($0) }
    }

    /// Whether the window is as wrong as before, even if it has moved.
    func isAsFarApart(as earlier: TwoPlaces) -> Bool {
        func offset(_ places: TwoPlaces) -> CGVector {
            CGVector(dx: places.reported.minX - places.listed.minX, dy: places.reported.minY - places.listed.minY)
        }
        let (now, then) = (offset(self), offset(earlier))
        return hypot(now.dx - then.dx, now.dy - then.dy) <= Self.largestOffset
    }

    /// False while the window is being moved, because one place can then be newer than the other. Each source gives the
    /// same numbers for a window that stands still, so even a fraction of a point is a move.
    func areSame(as earlier: TwoPlaces) -> Bool {
        reported.origin == earlier.reported.origin && listed.origin == earlier.listed.origin
    }
}

/// What one look at a window says, from what its application and macOS answered. Every step that compares two places
/// decides from this.
enum Look: Sendable {
    /// Its two places agree. The second one is that of macOS.
    case agrees(AppWindow, listed: CGRect)
    case apart(AppWindow, TwoPlaces)
    /// Minimized, or of another kind that is not to be compared.
    case notOrdinary(AppWindow)
    /// On another Space, or behind another tab. The place that its application reports means nothing then.
    case notInView
    /// As its application says, or because that has quit.
    case closed
    /// Only its application said where it is.
    case notCompared(AppWindow)
    /// There was no time to ask its application. Nil if there was none for a look at all.
    case notAsked(Listing?)
    /// From its application. macOS can still have said where the window is.
    case noAnswer(isForbidden: Bool, Listing)

    init(_ window: AppWindow, _ listing: Listing) {
        self = switch listing {
        case _ where window.kind != .ordinary: .notOrdinary(window)
        case .notInView: .notInView
        case .notKnown: .notCompared(window)
        case .at(let place):
            TwoPlaces(reported: window.frame, listed: place).areApart
                ? .apart(window, TwoPlaces(reported: window.frame, listed: place)) : .agrees(window, listed: place)
        }
    }
}

/// A window whose two places are apart.
struct MisplacedWindow: Sendable {
    var application: Application
    var id: Int
    /// In the list of macOS.
    var number: Int
    var places: TwoPlaces
}
