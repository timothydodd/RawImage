import RawImageCore
import SwiftUI

struct InfoPanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Info").font(.system(size: 14, weight: .semibold))
                Spacer()
                IconButton(title: "Close", symbol: "xmark", tint: Theme.comment, size: 10) {
                    model.showInfoPanel = false
                }
            }
            .padding(.leading, 4)

            ScrollView {
                VStack(spacing: 8) {
                    card { currentColor }
                    card { details }
                    card { history }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(8)
        .background(Theme.surface)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Theme.background, in: .rect(cornerRadius: 8))
    }

    private var currentColor: some View {
        let color = model.inspector.current.color
        return VStack(spacing: 10) {
            swatch(color, cornerRadius: 6).frame(height: 48)
            Text(color.hex)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
            HStack {
                channel("R", color.r, Theme.red)
                channel("G", color.g, Theme.green)
                channel("B", color.b, Theme.cyan)
            }
        }
    }

    private func channel(_ name: String, _ value: UInt8, _ tint: Color) -> some View {
        VStack(spacing: 0) {
            Text("\(value)").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(tint)
            Text(name).font(.system(size: 10)).foregroundStyle(Theme.comment)
        }
        .frame(maxWidth: .infinity)
    }

    private var details: some View {
        let sample = model.inspector.current
        return VStack(alignment: .leading, spacing: 12) {
            detail("Dimensions", "\(model.image?.width ?? 0) x \(model.image?.height ?? 0)",
                   symbol: "display", tint: Theme.purple)
            detail("Cursor Position", "X: \(sample.x), Y: \(sample.y)",
                   symbol: "mappin.circle", tint: Theme.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ title: String, _ value: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 10)).foregroundStyle(Theme.comment)
                Text(value).font(.system(size: 13, weight: .medium).monospacedDigit())
            }
        }
    }

    private var history: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Color History").font(.system(size: 11, weight: .medium))
                Spacer()
                if !model.inspector.history.isEmpty {
                    Button("Clear") { model.inspector.clear() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                }
            }
            if model.inspector.history.isEmpty {
                Text("⌘-click to save color").font(.system(size: 10))
            }
            ForEach(model.inspector.history) { historyRow($0) }
        }
        .foregroundStyle(Theme.comment)
    }

    private func historyRow(_ sample: ColorSample) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                swatch(sample.color, cornerRadius: 4).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(sample.color.hex)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.foreground)
                        .textSelection(.enabled)
                    Text(verbatim: "(\(sample.x), \(sample.y))").font(.system(size: 9))
                }
                Spacer(minLength: 0)
                Button { model.inspector.remove(sample) } label: {
                    Image(systemName: "xmark").font(.system(size: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove")
            }
            HStack(spacing: 8) {
                Text("\(sample.color.r)").foregroundStyle(Theme.red)
                Text("\(sample.color.g)").foregroundStyle(Theme.green)
                Text("\(sample.color.b)").foregroundStyle(Theme.cyan)
            }
            .font(.system(size: 10).monospacedDigit())
        }
        .padding(8)
        .background(Theme.inset, in: .rect(cornerRadius: 6))
    }

    private func swatch(_ color: RGBA, cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color(color))
            .stroke(Theme.selection)
    }
}
