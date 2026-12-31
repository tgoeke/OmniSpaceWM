// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class OmniSpaceBrandMarkTests: XCTestCase {
    func testStatusSymbolHasOneColorAndShowsTheTiles() throws {
        for pixels in [18, 36] {
            let bitmap = try render(OmniWMBrandMark.statusItemImage(pointSize: 18), width: pixels, height: pixels)
            for y in 0 ..< pixels {
                for x in 0 ..< pixels {
                    let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
                    guard color.alphaComponent > 0.05 else { continue }
                    XCTAssertEqual(color.redComponent, 0, accuracy: 0.01)
                    XCTAssertEqual(color.greenComponent, 0, accuracy: 0.01)
                    XCTAssertEqual(color.blueComponent, 0, accuracy: 0.01)
                }
            }
            XCTAssertGreaterThan(try alpha(bitmap, x: 5, y: 8), 0.95)
            XCTAssertGreaterThan(try alpha(bitmap, x: 10, y: 4), 0.95)
            XCTAssertGreaterThan(try alpha(bitmap, x: 10, y: 10), 0.95)
            XCTAssertLessThan(try alpha(bitmap, x: 7.5, y: 5), 0.05)
            XCTAssertLessThan(try alpha(bitmap, x: 10, y: 7.5), 0.05)
            XCTAssertLessThan(try alpha(bitmap, x: 0.5, y: 0.5), 0.05)
        }
    }

    func testLaunchLockupShowsTheMarkInColorAndTheNameInWhite() throws {
        let image = OmniWMBrandMark.launchLockupImage
        let height = Int(image.size.height)
        let bitmap = try render(image, width: Int(image.size.width), height: height)
        let tile = try XCTUnwrap(bitmap.colorAt(x: height * 35 / 100, y: height * 30 / 100))
        XCTAssertGreaterThan(tile.alphaComponent, 0.9)
        XCTAssertGreaterThan(tile.blueComponent, tile.redComponent + 0.3)
        var letters = 0
        for y in 0 ..< height {
            for x in height ..< bitmap.pixelsWide {
                let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y))
                guard color.alphaComponent > 0.95 else { continue }
                letters += 1
                XCTAssertGreaterThan(min(color.redComponent, color.greenComponent, color.blueComponent), 0.95)
            }
        }
        XCTAssertGreaterThan(letters, 1000)
    }

    private func alpha(_ bitmap: NSBitmapImageRep, x: Double, y: Double) throws -> CGFloat {
        let scale = Double(bitmap.pixelsWide) / 18
        return try XCTUnwrap(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))).alphaComponent
    }

    private func render(_ image: NSImage, width: Int, height: Int) throws -> NSBitmapImageRep {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        return bitmap
    }
}
