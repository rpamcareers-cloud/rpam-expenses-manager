# Update Download Size Optimization

## What Was Optimized in This Branch (`updownloadsize`)
Previously, every update downloaded a **fat universal APK** (~55–65 MB) bundling native binaries for 3 CPU architectures (`arm64-v8a`, `armeabi-v7a`, `x86_64`), all ~80 Google/Firebase language packs, Dart debug symbols, and a 2.03 MB raw logo PNG.

Now:
1. **Per-ABI Split APKs (`--split-per-abi`)**: CI builds 3 compact APKs (`app-arm64-v8a-release.apk`, `app-armeabi-v7a-release.apk`, `app-x86_64-release.apk`), cutting download size by **~60–65%**.
2. **Automatic Device-ABI Selection**: `main.dart` inspects `Abi.current()` at runtime and downloads **only** the matching compact APK for the user's phone, showing the exact MB size in the update dialog.
3. **Dart Symbol Stripping**: `--obfuscate --split-debug-info=build/debug-info` strips debug symbol tables from `libapp.so`.
4. **Locale Stripping**: `resConfigs "en", "hi"` removes unused third-party translation resources.
5. **Logo Optimization**: `app_logo.png` resized from `1254x1254` (2.03 MB) to crisp `512x512` (467 KB), saving ~1.5 MB per APK and speeding up PDF generation.

---

## Going Even Smaller (True Delta / < 2 MB Patch-Only Updates)
Android's PackageManager requires a complete signed `.apk` when sideloading from GitHub Releases. If you want **true incremental delta patches** (only downloading changed Dart code, ~200 KB–2 MB) instead of an APK download:

- **Option 1 — Google Play Store (Zero Code Changes):** Upload the `app-release.aab` already built by GitHub Actions to Google Play (Internal / Closed / Production track). Play Store automatically computes binary diffs and delivers tiny delta updates.
- **Option 2 — Shorebird Code Push (For Direct/Sideloaded APKs):** Integrate [Shorebird](https://shorebird.dev/) (`shorebird release android` + `shorebird patch android`) to push silent Dart-only OTA patches without downloading a new APK.
