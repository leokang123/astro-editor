import AppKit
import XCTest
@testable import AstroPaperEditor

final class ImageCacheTests: XCTestCase {
    func testPreviewDownsamplesLargeImagesWithoutChangingTheFile() throws {
        for width in [128, 2048] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: url) }

            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width / 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            let original = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try original.write(to: url)

            let image = try XCTUnwrap(ImageCache.image(at: url))
            let rep = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            XCTAssertEqual(rep.width, min(width, 960))
            XCTAssertEqual(rep.height, rep.width / 2)
            XCTAssertTrue(ImageCache.image(at: url) === image)
            XCTAssertEqual(try Data(contentsOf: url), original)
        }
    }
}
