# RawImage for macOS

Native Swift version of RawImage (SwiftUI + AppKit, no dependencies). Requires macOS 15 and Xcode 16 or later.

```bash
swift run RawImage [path]   # run from source
swift test                  # decoder, export and viewport tests
./scripts/build-app.sh      # build dist/RawImage.app
```

- `Sources/RawImageCore`: PSD and XNB decoders, image loading and export, zoom/pan math. No UI.
- `Sources/RawImage`: the app. `Models/` holds observable state, `Views/` the interface.

Opens JPEG, PNG, BMP, GIF (first frame), WebP, PSD and uncompressed XNA 4.0 XNB textures.
Exports PNG, JPEG, BMP and GIF; macOS has no WebP encoder.

| Input | Action |
| --- | --- |
| ← / → | Previous / next image |
| Mouse wheel, pinch, ⌘-scroll | Zoom at the cursor |
| Drag, two-finger scroll | Pan |
| ⌘-click | Save the color under the cursor |
| ⌘O / ⌘E / ⇧⌘R | Browse / export / show in Finder |
| ⌘0, ⌘1, ⌘2, ⌘4 | Toggle fit to window, zoom 1x, 2x, 4x |
| ⌘B / ⌘I | Toggle file browser / info panel |
