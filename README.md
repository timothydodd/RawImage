# RawImage
## Releases

Push a version tag (`git tag v1.2.0 && git push origin v1.2.0`). The Release workflow builds
`RawImage-<version>-windows-x64.zip` and `RawImage-<version>-macos-<arm64|x64>.zip` (a zipped `RawImage.app`)
and publishes them to Drydock (https://registry.dodd.rocks/p/rawimage). Only that macOS build checks Drydock for
updates at launch; local and other builds don't contain the updater.

Build the Mac app locally with `scripts/package-macos.sh osx-arm64 1.2.0` (add `-p:DrydockUpdates=true` for the updater).
