import RawImageCore
import SwiftUI

/// Dracula palette.
enum Theme {
    static let background = Color(hex: 0x282A36)
    static let surface = Color(hex: 0x21222C)
    static let inset = Color(hex: 0x1E1F29)
    static let selection = Color(hex: 0x44475A)
    static let foreground = Color(hex: 0xF8F8F2)
    static let comment = Color(hex: 0x6272A4)
    static let purple = Color(hex: 0xBD93F9)
    static let orange = Color(hex: 0xFFB86C)
    static let red = Color(hex: 0xFF5555)
    static let green = Color(hex: 0x50FA7B)
    static let cyan = Color(hex: 0x8BE9FD)
    static let checker = Color(hex: 0x303241)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double(hex >> 16 & 0xFF) / 255,
                  green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    init(_ color: RGBA) {
        self.init(.sRGB, red: Double(color.r) / 255, green: Double(color.g) / 255, blue: Double(color.b) / 255)
    }
}

/// Borderless button that highlights on hover.
struct HoverButtonStyle: ButtonStyle {
    var fill = Color.clear

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, fill: fill)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let fill: Color
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .background(isHovering ? Theme.selection : fill, in: .rect(cornerRadius: 6))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }
    }
}

struct IconButton: View {
    let title: String
    let symbol: String
    var tint = Theme.foreground
    var size: CGFloat = 13
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(tint)
                .frame(width: size + 19, height: size + 13)
        }
        .buttonStyle(HoverButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}
