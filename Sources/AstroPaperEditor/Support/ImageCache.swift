import AppKit
import Foundation
import ImageIO

enum ImageCache {
    static func image(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = cacheKey(for: url)
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }

        guard let image = thumbnail(at: url) ?? NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    private static func thumbnail(at url: URL) -> NSImage? {
        // The largest consumer is the 320-point inspector with a fill crop.
        let limit = 960
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) > limit else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: thumbnail, size: .zero)
    }

    private static func cacheKey(for url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        return [
            url.standardizedFileURL.path,
            String(values?.contentModificationDate?.timeIntervalSince1970 ?? 0),
            String(values?.fileSize ?? 0),
        ].joined(separator: "|")
    }

    private static let cache = NSCache<NSString, NSImage>()
}
