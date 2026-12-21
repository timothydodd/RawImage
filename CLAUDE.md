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

Standard: `.jpg`, `.jpeg`, `.png`, `.bmp`, `.gif`, `.webp`
Custom decoders: `.psd` (Photoshop), `.xnb` (Xbox XNB texture)

## Releases

- `.github/workflows/release.yml` runs on `v*` tags: AOT-publishes win-x64 (zip), then the `github-release` job
  attaches it to the GitHub release. CI never builds macOS and never publishes to Drydock (public repo: no
  self-hosted runners).
- `Services/DrydockUpdater.cs` (macOS in-app updater) is compiled only with `-p:DrydockUpdates=true`
  (defines `DRYDOCK_UPDATES`), which only the Drydock macOS build sets. Keep all updater code inside `#if DRYDOCK_UPDATES`.

## Mac release (local)

Mac builds are always made on the Mac and published to Drydock by hand (never in CI). For each rid:

```bash
scripts/package-macos.sh osx-arm64 <version> -p:DrydockUpdates=true
scripts/package-macos.sh osx-x64 <version> -p:DrydockUpdates=true
```

With `-p:DrydockUpdates=true` the script signs the app with Developer ID (hardened runtime, secure timestamp,
entitlements in `RawImage/RawImage.entitlements`; native libraries first, then the bundle), then notarizes and staples it
with `~/github/drydock/scripts/mac-notarize.sh` (notarytool profile `drydock-notary`). It fails if either is missing.
Without that flag it signs ad hoc (or with `MAC_SIGN_IDENTITY` if set).

Output: `dist/RawImage-<version>-macos-<arm64|x64>.zip` (a `RawImage.app` zipped with `ditto`, used by the updater and the
install script) and, for the Drydock build, `dist/RawImage-<version>-macos-<arm64|x64>.dmg`, a drag-to-Applications installer
made by `~/github/drydock/scripts/mac-dmg.sh` (signed, notarized, stapled). Publish them to Drydock
(creates the version, or adds/replaces files by name; env `DRYDOCK_URL`, `DRYDOCK_TOKEN`):

```bash
~/github/drydock/scripts/publish.sh rawimage <version> --notes-file notes.md dist/RawImage-<version>-macos-*.zip dist/RawImage-<version>-macos-*.dmg
```
