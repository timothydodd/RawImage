# RawImage
## Releases

Push a version tag (`git tag v1.2.0 && git push origin v1.2.0`). The Release workflow builds
`RawImage-<version>-windows-x64.zip` and publishes it as a GitHub release. Drydock (https://registry.dodd.rocks/p/rawimage) gets only the Mac build.

The Mac app is built and published locally, not in CI: `scripts/package-macos.sh <osx-arm64|osx-x64> 1.2.0 -p:DrydockUpdates=true`
makes `dist/RawImage-<version>-macos-<arm64|x64>.zip` (a zipped `RawImage.app`) and a `.dmg` installer next to it, then
`~/github/drydock/scripts/publish.sh rawimage 1.2.0 --notes-file notes.md dist/RawImage-1.2.0-macos-*.zip dist/RawImage-1.2.0-macos-*.dmg` adds them
to the release. Only that Drydock macOS build checks Drydock for updates at launch; builds without
`-p:DrydockUpdates=true` don't contain the updater.
