import CoreGraphics
import Foundation
import RawImageCore

/// Cached thumbnails, decoded a few at a time so big folders don't saturate the CPU.
final class ThumbnailLoader: @unchecked Sendable { // NSCache and OperationQueue are thread-safe
    static let shared = ThumbnailLoader()

    private let cache = NSCache<NSString, CGImage>()
    private let queue = OperationQueue()

    private init() {
        cache.countLimit = 1000
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
    }

    func thumbnail(for url: URL) async -> CGImage? {
        await withCheckedContinuation { continuation in
            queue.addOperation { [self] in
                // Include the modification date so edited files refresh.
                let modified = try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
                let key = "\(url.path)|\(modified?.timeIntervalSince1970 ?? 0)" as NSString
                let image = cache.object(forKey: key) ?? ImageLoader.thumbnail(url, maxPixelSize: 240)
                if let image { cache.setObject(image, forKey: key) }
                continuation.resume(returning: image)
            }
        }
    }
}
