import CoreGraphics

/// How our own parking display is recognized. Real vendor numbers come from three letters
/// packed into 15 bits, so a 16-bit number with the top bit set belongs to no real vendor.
public enum ParkingDisplay {
    public static let vendor: UInt32 = 0xD0B7
    public static let product: UInt32 = 0x6F70
    /// macOS remembers the windows of a display by all three numbers, and moves them there when it is added again. So
    /// each run needs a serial number that no earlier one had. Earlier versions always used 20311.
    static let serials: ClosedRange<UInt32> = 0x1000_0000...0x7FFF_FFFF
    /// For people. Tools compare the numbers.
    public static let name = "OmniSpaceWM Parking"
    /// macOS shortens a window that is higher than the usable area of its display, so this is higher than any
    /// display of the owner. A window that is wider keeps its width.
    public static let size = CGSize(width: 1920, height: 3900)

    /// The next one, or one at random if the last one is not known. There are so many that it will be a new one.
    public static func serial(after last: UInt32?, besides connected: Set<UInt32>) -> UInt32 {
        func next(_ serial: UInt32) -> UInt32 { serial < serials.upperBound ? serial + 1 : serials.lowerBound }
        var serial = last.flatMap { serials.contains($0) ? next($0) : nil } ?? .random(in: serials)
        while connected.contains(serial) { serial = next(serial) }
        return serial
    }
}

/// Every rectangle is in points, measured down from the top left corner of the main display.
public struct Display: Equatable, Sendable {
    public var vendor: UInt32
    public var product: UInt32
    public var isMain: Bool
    public var frame: CGRect
    /// The frame without the menu bar and the Dock.
    public var usable: CGRect

    public init(vendor: UInt32, product: UInt32, isMain: Bool, frame: CGRect, usable: CGRect) {
        self.vendor = vendor
        self.product = product
        self.isMain = isMain
        self.frame = frame
        self.usable = usable
    }

    public var isParking: Bool { vendor == ParkingDisplay.vendor && product == ParkingDisplay.product }

    /// Whether this display shows a piece of the window that is large enough to use.
    public func reaches(_ window: CGRect) -> Bool {
        let piece = window.intersection(usable)
        guard !isParking, !piece.isNull else { return false }
        let rounding = 0.01
        return piece.width + rounding >= min(Reach.smallestPiece, window.width)
            && piece.height + rounding >= min(Reach.smallestPiece, window.height)
    }
}

public enum Reach {
    /// A visible piece must be this wide and this high, in points.
    public static let smallestPiece: CGFloat = 100
    /// A window can only be a bar of a fullscreen window up to this height, in points. Those of Chrome are up to 115 high.
    static let largestBarHeight: CGFloat = 200
}

extension [Display] {
    public func reach(_ window: CGRect) -> Bool { contains { $0.reaches(window) } }

    /// The only place that decides whether a window is out of reach. One that its application does not call ordinary, such
    /// as a bar, can belong under the menu bar or the Dock.
    func lose(_ window: CGRect, isOrdinary: Bool = true) -> Bool {
        !reach(window) && (isOrdinary || !contains { !$0.isParking && window.isInside($0.frame) })
    }

    /// Whether it has the place and shape of a menu bar: in the top left corner of a display, no higher than the menu bar there, and as
    /// wide as a display. After a change, macOS can still have one with the width of another display. No ordinary window is like that.
    func areMenuBar(_ window: CGRect) -> Bool {
        contains { display in
            let corner = CGRect(origin: display.frame.origin, size: window.size)
            return !display.isParking && window.isClose(to: corner) && window.maxY <= display.usable.minY + 1
                && contains { abs($0.frame.width - window.width) <= 2 }
        }
    }

    /// Whether it is a title bar or toolbar of this fullscreen window: hidden past the top edge of its display, and as wide as the
    /// window. A dialog is narrower. `slack`: how many points more it may be off.
    func hide(_ bar: CGRect, of fullscreen: CGRect, slack: CGFloat = 0) -> Bool {
        bar.height <= Reach.largestBarHeight + slack && contains {
            !$0.isParking && fullscreen.isInside($0.frame, slack: slack) && bar.minY < $0.frame.minY && bar.maxY >= $0.frame.minY - 1 - slack
                && bar.spans(fullscreen, slack: slack)
        }
    }

    /// The same by both sources, each with its own places, because a lost panel must not pass as a toolbar. It has to be exact for one of them.
    /// The other one can be a few points off, or have the bar where it is in view.
    func hide(_ bar: TwoPlaces, of fullscreen: TwoPlaces) -> Bool {
        let places = [(bar.reported, fullscreen.reported), (bar.listed, fullscreen.listed)]
        return places.contains { hide($0, of: $1) }
            && places.allSatisfy { hide($0, of: $1, slack: TwoPlaces.largestBarOffset) || $0.isAcross($1, slack: TwoPlaces.largestBarOffset) }
    }

    /// Also true for a small window that lies across two displays, with less than a usable piece on each.
    func haveInView(_ window: CGRect) -> Bool { reach(window) || filter { !$0.isParking }.showAll(of: window) }

    /// Where windows go: the main display, or the largest visible one if the main one is for parking.
    public var target: Display? {
        let visible = filter { !$0.isParking }
        return visible.first(where: \.isMain)
            ?? visible.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
}

extension CGRect {
    /// Converts from AppKit, which measures up from the bottom of the main display.
    public func fromAppKit(mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: mainDisplayHeight - maxY, width: width, height: height)
    }

    func isClose(to other: CGRect) -> Bool {
        hasOrigin(of: other) && hasSize(of: other)
    }

    func hasOrigin(of other: CGRect) -> Bool {
        abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2
    }

    func hasSize(of other: CGRect) -> Bool {
        abs(width - other.width) <= 2 && abs(height - other.height) <= 2
    }

    /// Whether it is a title bar or toolbar of this fullscreen window, as `[Display].hide` says, but in view at its top edge.
    func isBarInView(of fullscreen: CGRect) -> Bool {
        height <= Reach.largestBarHeight && spans(fullscreen) && !hasSize(of: fullscreen) && isInside(fullscreen)
            && minY <= fullscreen.minY + Reach.largestBarHeight
    }

    fileprivate func spans(_ other: CGRect, slack: CGFloat = 0) -> Bool {
        abs(minX - other.minX) <= 2 + slack && abs(width - other.width) <= 2 + slack
    }

    /// Within it, from side to side.
    fileprivate func isAcross(_ other: CGRect, slack: CGFloat) -> Bool {
        spans(other, slack: slack) && minY >= other.minY - 1 - slack && maxY <= other.maxY + 1 + slack
    }

    /// Wholly on the usable area at the size that was asked for. Some applications round a size, for example
    /// a terminal to whole characters.
    func fits(_ target: CGRect, in usable: CGRect) -> Bool {
        let sizeRounding: CGFloat = 20
        return isInside(usable)
            && abs(width - target.width) <= sizeRounding && abs(height - target.height) <= sizeRounding
    }

    func isInside(_ other: CGRect, slack: CGFloat = 0) -> Bool { other.insetBy(dx: -1 - slack, dy: -1 - slack).contains(self) }
}
