import AppKit
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("fileBrowserWidth") private var browserWidth = 200.0
    @State private var dragStartWidth: Double?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if model.showFileBrowser {
                    FileBrowserView()
                        .frame(width: browserWidth)
                    divider
                }
                viewer
                if model.showInfoPanel {
                    InfoPanelView()
                        .frame(width: 200)
                }
            }
            if !model.isFullScreen {
                BottomBar()
            }
        }
        .disabled(model.showBrowse)
        .overlay {
            if model.showBrowse { BrowseOverlay() }
        }
        .frame(minWidth: 560, minHeight: 360)
        .foregroundStyle(Theme.foreground)
        .tint(Theme.purple)
        .containerBackground(Theme.surface, for: .window)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .preferredColorScheme(.dark)
        .navigationTitle(model.currentURL?.lastPathComponent ?? "RawImage")
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL) else { return false }
            model.open(url)
            return true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in
            model.isFullScreen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in
            model.isFullScreen = false
        }
    }

    private var viewer: some View {
        ImageCanvas(
            model: model,
            image: model.image,
            zoom: model.viewport.zoom,
            pan: model.viewport.pan,
            filterMode: model.filterMode)
            .overlay {
                if model.isLoading {
                    ProgressView().controlSize(.small)
                } else if let error = model.loadError {
                    ContentUnavailableView("Can’t Open Image", systemImage: "photo.badge.exclamationmark",
                                           description: Text(error))
                }
            }
            .frame(minWidth: 100, maxWidth: .infinity, maxHeight: .infinity)
    }

    private var divider: some View {
        Theme.surface
            .frame(width: 4)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(DragGesture(coordinateSpace: .global)
                .onChanged { drag in
                    let start = dragStartWidth ?? browserWidth
                    dragStartWidth = start
                    browserWidth = min(max(start + drag.translation.width, 100), 480)
                }
                .onEnded { _ in dragStartWidth = nil })
    }
}

private struct BottomBar: View {
    @Environment(AppModel.self) private var model
    @State private var showZoomLevels = false

    var body: some View {
        @Bindable var model = model

        HStack(spacing: 4) {
            IconButton(title: "Toggle File Browser", symbol: "folder") { model.showFileBrowser.toggle() }
            IconButton(title: "Toggle Info Panel", symbol: "info.circle") { model.showInfoPanel.toggle() }

            Spacer()

            IconButton(title: "Fit to Window", symbol: "arrow.up.left.and.arrow.down.right",
                       tint: model.viewport.fitToWindow ? Theme.green : Theme.comment) {
                model.viewport.fitToWindow.toggle()
            }

            HStack(spacing: 0) {
                TextField("Zoom", value: Binding(
                    get: { Double(model.viewport.zoom) },
                    set: { model.viewport.setZoom($0) }
                ), format: .number.precision(.fractionLength(2)))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 11).monospacedDigit())
                    .frame(width: 50)
                IconButton(title: "Zoom Levels", symbol: "chevron.up", tint: Theme.comment, size: 9) {
                    showZoomLevels = true
                }
                .popover(isPresented: $showZoomLevels, arrowEdge: .top) {
                    HStack(spacing: 4) {
                        ForEach([1, 2, 4], id: \.self) { level in
                            Button("\(level)x") {
                                model.viewport.setZoom(CGFloat(level))
                                showZoomLevels = false
                            }
                        }
                    }
                    .padding(8)
                }
            }
            .background(Theme.selection.opacity(0.7), in: .rect(cornerRadius: 6))
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(Theme.surface)
    }
}
