import CoreGraphics

/// Where a window is, as its application and macOS report it. If the two are apart, the window can be invisible although
/// macOS lists it as in view, and neither place can be trusted.
struct TwoPlaces: Equatable, Sendable {
    var reported: CGRect
    var listed: CGRect

    /// In points. Rounding causes about one.
    private static let largestOffset: CGFloat = 10

    var areApart: Bool { hypot(reported.minX - listed.minX, reported.minY - listed.minY) > Self.largestOffset }

    /// False while the window is being moved, because one place can then be newer than the other. Each source gives the
    /// same numbers for a window that stands still, so even a fraction of a point is a move.
    func areSame(as earlier: TwoPlaces) -> Bool {
        reported.origin == earlier.reported.origin && listed.origin == earlier.listed.origin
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
