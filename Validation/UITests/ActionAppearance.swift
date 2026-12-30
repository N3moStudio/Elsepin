import CoreImage
import UIKit
import XCTest

/// Enabled state alone cannot verify whether a disabled label still looks tappable.
/// Compare the same button region in two screenshots of the same screen.
@MainActor
func assertActionDims(_ frame: CGRect, in window: CGRect, active: XCUIScreenshot, inactive: XCUIScreenshot) throws {
    let context = CIContext()
    func contrast(_ shot: XCUIScreenshot, in frame: CGRect) throws -> Int {
        let image = try XCTUnwrap(CIImage(image: shot.image))
        guard !window.isEmpty, !frame.isEmpty, window.contains(frame) else {
            XCTFail("The action should fit inside the app window")
            return 0
        }
        let scale = image.extent.width / window.width
        let region = CGRect(x: (frame.minX - window.minX) * scale,
                            y: (window.maxY - frame.maxY) * scale,
                            width: frame.width * scale, height: frame.height * scale).integral
        let width = Int(region.width), height = Int(region.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        context.render(image, toBitmap: &pixels, rowBytes: width * 4, bounds: region,
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var low = 255, high = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let level = (Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])) / 3
            low = min(low, level)
            high = max(high, level)
        }
        return high - low
    }
    let on = try contrast(active, in: frame)
    let off = try contrast(inactive, in: frame)
    XCTAssertGreaterThan(off, 20, "A disabled action should remain visible")
    XCTAssertGreaterThan(on - off, 30, "A disabled action should be visibly quieter")
}
