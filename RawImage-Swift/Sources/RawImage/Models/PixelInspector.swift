import Foundation
import Observation
import RawImageCore

struct ColorSample: Identifiable {
    let id = UUID()
    let color: RGBA
    let x: Int
    let y: Int
}

/// The pixel under the cursor, and colors the user saved.
@MainActor @Observable
final class PixelInspector {
    private static let historyLimit = 10

    private(set) var current = ColorSample(color: RGBA(0, 0, 0), x: 0, y: 0)
    private(set) var history: [ColorSample] = []

    func update(_ color: RGBA, x: Int, y: Int) {
        current = ColorSample(color: color, x: x, y: y)
    }

    func saveCurrent() {
        let sample = ColorSample(color: current.color, x: current.x, y: current.y)
        history = Array(([sample] + history).prefix(Self.historyLimit))
    }

    func remove(_ sample: ColorSample) {
        history.removeAll { $0.id == sample.id }
    }

    func clear() {
        history = []
    }
}
