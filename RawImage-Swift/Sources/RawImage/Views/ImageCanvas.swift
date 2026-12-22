import AppKit
import RawImageCore
import SwiftUI

/// The zoomable image. `image`, `zoom`, `pan` and `filterMode` are passed as values so
/// SwiftUI re-runs `updateNSView` whenever the model changes them.
struct ImageCanvas: NSViewRepresentable {
    let model: AppModel
    let image: DecodedImage?
    let zoom: CGFloat
    let pan: CGPoint
    let filterMode: FilterMode

    func makeNSView(context: Context) -> CanvasView {
        CanvasView(model: model)
    }

    func updateNSView(_ view: CanvasView, context: Context) {
        view.refresh()
    }
}

final class CanvasView: NSView {
    private let model: AppModel
    private let imageLayer = CALayer()
    private var viewport: Viewport { model.viewport }

    private var dragLocation: CGPoint?
    private var displayLink: CADisplayLink?
    private var zoomTarget: CGFloat?
    private var zoomAnchor = CGPoint.zero

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        layer?.backgroundColor = Self.checkerboard
        layer?.addSublayer(imageLayer)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Otherwise the search field gets the initial focus and swallows the arrow keys.
        window?.initialFirstResponder = self
        if window == nil { stopZoomAnimation() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard newSize != viewport.viewSize else { return }
        viewport.resize(to: newSize)
        refresh()
    }

    func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let image = model.image
        if (imageLayer.contents as AnyObject?) !== image?.cgImage {
            stopZoomAnimation()
            imageLayer.contents = image?.cgImage
            window?.makeFirstResponder(self)
        }
        imageLayer.frame = viewport.imageFrame

        let pixelated = switch model.filterMode {
        case .auto: image?.prefersNearestNeighbor ?? false
        case .high: false
        case .nearest: true
        }
        imageLayer.magnificationFilter = pixelated ? .nearest : .linear
        // Dropping pixels when shrinking looks broken, so only do it when asked to.
        imageLayer.minificationFilter = model.filterMode == .nearest ? .nearest : .trilinear
    }

    private static let checkerboard: CGColor = {
        let tile = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            NSColor(Theme.checker).setFill()
            rect.fill()
            NSColor(Theme.background).setFill()
            NSRect(x: 0, y: 0, width: 8, height: 8).fill()
            NSRect(x: 8, y: 8, width: 8, height: 8).fill()
            return true
        }
        return NSColor(patternImage: tile).cgColor
    }()

    // MARK: Dragging and color picking

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        stopZoomAnimation()
        dragLocation = location(of: event)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = dragLocation else { return }
        let point = location(of: event)
        dragLocation = point
        viewport.pan(by: CGSize(width: point.x - last.x, height: point.y - last.y))
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        guard dragLocation != nil else { return }
        dragLocation = nil
        NSCursor.pop()
        if !event.modifierFlags.isDisjoint(with: [.command, .control]), inspect(event) {
            model.inspector.saveCurrent()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        _ = inspect(event)
    }

    @discardableResult
    private func inspect(_ event: NSEvent) -> Bool {
        guard let (x, y) = viewport.pixel(at: location(of: event)),
              let color = model.image?.pixel(x: x, y: y) else { return false }
        model.inspector.update(color, x: x, y: y)
        return true
    }

    private func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    // MARK: Zooming

    override func scrollWheel(with event: NSEvent) {
        guard model.image != nil else { return }
        let isGesture = event.phase != [] || event.momentumPhase != []
        if isGesture, !event.modifierFlags.contains(.command) {
            // Trackpads and Magic Mouse pan; pinch or ⌘-scroll zooms.
            stopZoomAnimation()
            viewport.pan(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            refresh()
        } else if isGesture {
            zoom(by: exp(event.scrollingDeltaY / 100), event)
        } else if event.scrollingDeltaY != 0 {
            // Mouse wheel: each notch animates toward a 20% larger or smaller zoom.
            let target = zoomTarget ?? viewport.zoom
            let step = viewport.zoom / 5
            zoomTarget = viewport.clamp(event.scrollingDeltaY > 0 ? target + step : target - step)
            zoomAnchor = location(of: event)
            startZoomAnimation()
        }
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, event)
    }

    private func zoom(by factor: CGFloat, _ event: NSEvent) {
        guard model.image != nil else { return }
        stopZoomAnimation()
        viewport.zoom(to: viewport.zoom * factor, anchor: location(of: event))
        refresh()
    }

    private func startZoomAnimation() {
        guard displayLink == nil else { return }
        let link = displayLink(target: self, selector: #selector(stepZoom))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopZoomAnimation() {
        displayLink?.invalidate()
        displayLink = nil
        zoomTarget = nil
    }

    @objc private func stepZoom(_ link: CADisplayLink) {
        guard let target = zoomTarget else { return stopZoomAnimation() }
        let remaining = target - viewport.zoom
        if abs(remaining) < target * 0.001 {
            viewport.zoom(to: target, anchor: zoomAnchor)
            stopZoomAnimation()
        } else {
            // Covers 25% of the distance per 1/60 s, whatever the display's refresh rate.
            let frames = (link.targetTimestamp - link.timestamp) * 60
            viewport.zoom(to: viewport.zoom + remaining * (1 - pow(0.75, frames)), anchor: zoomAnchor)
        }
        refresh()
    }
}
