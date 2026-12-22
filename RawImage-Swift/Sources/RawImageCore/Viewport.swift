import CoreGraphics
import Observation

/// Zoom and pan state. Coordinates are in points with a top-left origin; at zoom 1
/// an image pixel covers one point. `pan` offsets the image from the view's center.
@MainActor @Observable
public final class Viewport {
    public static let maxZoom: CGFloat = 100
    private static let minZoom: CGFloat = 0.1

    public private(set) var zoom: CGFloat = 1
    public private(set) var pan: CGPoint = .zero
    public private(set) var imageSize: CGSize = .zero
    public private(set) var viewSize: CGSize = .zero

    public var fitToWindow = true {
        didSet {
            if fitToWindow, !oldValue { fit() }
        }
    }

    /// Set once the user zooms or pans, so resizing doesn't discard their view.
    private var isAdjusted = false

    public init() {}

    public func showImage(size: CGSize) {
        imageSize = size
        fit()
    }

    public func resize(to size: CGSize) {
        viewSize = size
        if fitToWindow, !isAdjusted { fit() }
    }

    /// Centers the image at 100%, or smaller if fitting is on and it would overflow.
    private func fit() {
        isAdjusted = false
        pan = .zero
        zoom = fitToWindow ? fittingZoom : 1
    }

    private var fittingZoom: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0, viewSize.width > 0, viewSize.height > 0 else { return 1 }
        return min(1, viewSize.width / imageSize.width, viewSize.height / imageSize.height)
    }

    public func clamp(_ value: CGFloat) -> CGFloat {
        // Huge images may fit only below the usual minimum.
        min(max(value, min(Self.minZoom, fittingZoom)), Self.maxZoom)
    }

    /// Jumps to an exact zoom level and recenters.
    public func setZoom(_ value: CGFloat) {
        guard value.isFinite else { return }
        isAdjusted = true
        pan = .zero
        zoom = clamp(value)
    }

    /// Zooms while keeping the image point under `anchor` in place.
    public func zoom(to value: CGFloat, anchor: CGPoint) {
        isAdjusted = true
        let newZoom = clamp(value)
        let ratio = newZoom / zoom
        let dx = anchor.x - viewSize.width / 2
        let dy = anchor.y - viewSize.height / 2
        pan = CGPoint(x: dx - (dx - pan.x) * ratio, y: dy - (dy - pan.y) * ratio)
        zoom = newZoom
    }

    public func pan(by delta: CGSize) {
        isAdjusted = true
        pan.x += delta.width
        pan.y += delta.height
    }

    public var imageFrame: CGRect {
        let size = CGSize(width: imageSize.width * zoom, height: imageSize.height * zoom)
        return CGRect(x: (viewSize.width - size.width) / 2 + pan.x,
                      y: (viewSize.height - size.height) / 2 + pan.y,
                      width: size.width, height: size.height)
    }

    /// The image pixel under a view point, or nil outside the image.
    public func pixel(at point: CGPoint) -> (x: Int, y: Int)? {
        let frame = imageFrame
        guard frame.contains(point) else { return nil }
        return (Int((point.x - frame.minX) / zoom), Int((point.y - frame.minY) / zoom))
    }
}
