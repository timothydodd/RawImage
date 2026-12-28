# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

RawImage is a cross-platform desktop image viewer built with C# (.NET 10.0) and Avalonia UI. It supports standard image formats plus specialized decoders for Photoshop (.psd) and Xbox texture (.xnb) files.

## Build Commands

```bash
dotnet build                          # Build the project
dotnet build --configuration Release  # Release build
dotnet run                            # Run the application
dotnet publish -c Release             # Publish for distribution
```

## Architecture

**MVVM Pattern** using CommunityToolkit.Mvvm with Avalonia:
- `ViewModels/` - ObservableObject-based view models with `[ObservableProperty]` attributes
- `Views/` - Avalonia XAML views (.axaml) with code-behind
- `Services/` - Static services for image loading, settings persistence, and single-instance management
- `Decoders/` - Custom format decoders (PSD, XNB) that integrate with ImageLoaderService
- `Models/` - Data models for settings, file nodes, and image metadata

**Key Services:**
- `ImageLoaderService` - Async image loading with format detection and custom decoder routing
- `SettingsService` - JSON-based settings in `%APPDATA%\RawImage\`
- `SingleInstanceService` - Mutex + named pipes for single-instance enforcement with IPC

**Main Entry Flow:** `Program.cs` → single-instance check → `App.axaml.cs` → `MainWindow`

## Code Conventions

- Uses unsafe blocks for direct bitmap pixel manipulation (AllowUnsafeBlocks enabled)
- Partial method handlers for property changes: `partial void On<PropertyName>Changed()`
- Platform detection via `OperatingSystem.IsWindows()`, `.IsLinux()`, `.IsMacOS()`
- UI thread marshaling through Avalonia's Dispatcher for cross-thread operations

## Supported Image Formats

Standard: `.jpg`, `.jpeg`, `.png`, `.bmp`, `.gif`, `.webp` (decoded with SkiaSharp, the version Avalonia uses; `ImageExporter` and `GifEncoder` write BMP and GIF, which Skia can't)
Custom decoders: `.psd` (Photoshop), `.xnb` (Xbox XNB texture)

## Releases

- `.github/workflows/release.yml` runs on `v*` tags: AOT-publishes win-x64 (zip), then the `github-release` job
  attaches it to the GitHub release. CI never builds macOS and never publishes to Drydock (public repo: no
  self-hosted runners).
- `Services/DrydockUpdater.cs` (macOS in-app updater) is compiled only with `-p:DrydockUpdates=true`
  (defines `DRYDOCK_UPDATES`), which only the Drydock macOS build sets. Keep all updater code inside `#if DRYDOCK_UPDATES`.

## Mac release (local)

The Mac app on Drydock is the native Swift version in `RawImage-Swift/` (SwiftUI + AppKit; its updater,
`Sources/RawImage/DrydockUpdater.swift`, is compiled only with `-Xswiftc -DDRYDOCK_UPDATES`). Mac builds are always
made on the Mac and published to Drydock by hand (never in CI). Tag first, then:

```bash
RawImage-Swift/scripts/release-mac.sh            # version from the v* tag on HEAD; DRY_RUN=1 builds without publishing
```

It builds a universal `RawImage.app`, signs it with Developer ID (hardened runtime, secure timestamp), notarizes and
staples it with `~/github/drydock/scripts/mac-notarize.sh` (notarytool profile `drydock-notary`), and publishes
`RawImage-<version>-macos-<arm64|x64>.zip` (for the updater and the install script) and `.dmg` installers to the
Drydock project `rawimage`. The app icon master is `RawImage-Swift/Support/AppIcon-1024.png`.

The older Avalonia Mac packaging (`scripts/package-macos.sh`) is no longer published.
