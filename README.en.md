# R1999-for-Mac · R1999 Mac Assistant

**Play *Reverse: 1999* on Apple Silicon Macs — freely resizable letterbox-free 16:9 windows, live-verified 4K+ Retina Metal rendering & 115+ FPS, native mouse & keyboard input, and zero hardcoded offsets.**

The Mac App Store iPad build of *Reverse: 1999* runs locked in a `4:3` window with four-sided black borders in fullscreen. This project provides a native macOS SwiftUI app (**R1999 Mac 助手**), a zero-hardcode dynamic ARM64 signature engine with macOS 27 W^X & TCC workarounds, and clean CLI tooling to turn your own App Store installation into a polished Mac desktop experience via PlayCover.

[中文](README.md) · [日本語](README.ja.md) · [Visual Guide (guide.html)](guide.html)

> **Copyright & Compliance Notice**: This repository contains **zero game executables, IPA packages, `UnityFramework` binaries, or encryption keys**. It is strictly a local compatibility and UX helper for your own legitimate, free Mac App Store installation. Official promotional imagery and UI motifs under `assets/artwork/` are © Bluepoch and are used solely for the non-commercial personal Mac launcher interface.

---

## 1. Quick Start: Native macOS App (R1999 Mac 助手)

### Prerequisites

1. **Hardware & OS**: Apple Silicon Mac (M1–M5), macOS 14.0+ (live-verified on macOS 26.x / 27.x).
2. **Legitimate Game Install**: Install the iPad edition of *Reverse: 1999* from the Mac App Store with your own Apple ID (auto-discovered at `/Applications/1999.app` or localized bundle names).
3. **Xcode Command Line Tools**:
   ```bash
   xcode-select --install
   ```
4. **PlayCover 3.x**: Download from the [PlayCover 3.1.0 release page](https://github.com/PlayCover/PlayCover/releases/tag/3.1.0), drag to `/Applications`, and launch it once until the App Library appears.
   > **macOS Gatekeeper Reminder**: When opening PlayCover for the first time, if macOS blocks it ("developer cannot be verified"), open **System Settings → Privacy & Security**, scroll to the bottom, and click **Open Anyway** to allow it.

### Build & Launch the Native App

```bash
git clone https://github.com/kazunana/R1999-for-Mac.git
cd R1999-for-Mac

# Build and package standalone dist/R1999 Mac 助手.app
./scripts/package-app.sh

# Or build (if needed) and open immediately
./r1999 app
```

The packaged `.app` is ad-hoc signed locally with embedded shell sources and artwork. Follow the built-in **4-Step Wizard**:
1. **Step I — Environment Check**: Verifies Apple Silicon, Xcode CLT, PlayCover, PlayTools, and your App Store game bundle.
2. **Step II — Prepare Local IPA**: Compiles the custom launch shell, runs dynamic ARM64 signature verification, and packages a local import IPA using APFS copy-on-write cloning + `zip -0` (~17s for 3.6 GB with live GB/% progress) — without touching your original App Store app.
3. **Step III — Import into PlayCover**: Drag the generated IPA into PlayCover (remember **System Settings → Privacy & Security → Open Anyway** on first launch), then click Re-scan.
4. **Step IV — Atomic Deploy & Launch**: Atomically swaps in the launch shell, ensures `AKInterface.bundle`, enables **PlayCover Native Mouse & Keyboard Mode**, and creates a `/Applications` Finder shortcut.

---

## 2. Key Features

- **Zero-Hardcode Dynamic ARM64 Scanner**: Scans all executable `__TEXT` sections (`__TEXT,il2cpp` and `__TEXT,__text`) for `ZProj.ScreenAdaption`'s `WHRateThreshold` sequence (exact `w9` + register-agnostic fallback) and decodes the preceding `ADRP + LDR D0` instructions for `DesignWidth`/`DesignHeight`. Verified on CN **v4.0.0 (build 210)** and **v4.1.0 (build 220)** (`threshold=0x5534620`, `design=0x6e6f080`), with UUID fast-path caching.
- **Letterbox-Free 16:9 Windows & Retina 4K+ Rendering**: Raises `WHRateThreshold` (`0.01f → 0.7537f`) so black-bar masks never activate — **zero black bars in freely resizable 16:9 windows and 16:9 external displays**.
  > **Honest Display Boundary**: PlayCover + Unity outputs strictly **16:9** — entering macOS fullscreen on a 16:10 MacBook built-in screen naturally leaves a thin ~5% top/bottom margin without distorting the image (completely eliminating the App Store iPad build's locked 4:3 four-sided black box). Also note that `DesignWidth/DesignHeight` (default `1920×1080`) is only Unity's **UI layout reference ratio**, NOT a 1080p render cap — Retina Metal scales up to **4K+** (`4676×2630` live-verified). Keeping the default **Native 16:9** is recommended.
- **Live-Verified 120Hz Unlock & Built-In Metal Performance HUD**: Actively hooks `CADisplayLink` (`displayLinkWithTarget:selector:`, `setPreferredFrameRateRange:`, `setPreferredFramesPerSecond:`) and injects `MTL_HUD_ENABLED=1` right inside the launch shell (bypassing PlayCover's TCC `Could not write domain` error). **Live-verified on Apple Silicon M5 at `4676×2630` and `115+ FPS` in Metal HUD** (3D/combat feels noticeably smoother, while Live2D illustrations and some UI animations are authored at 30/60fps by the game itself).
- **macOS 27 W^X & Sandbox TCC Compatibility**:
  - **Reversible on-disk `UnityFramework` pre-patching + nested ad-hoc re-signing** during deploy bypasses Apple Silicon / macOS 27 strict W^X (`vm_protect kr=2`).
  - **Bundled `r1999-config.plist`** inside the signed `.app` bundle bypasses macOS 27 sandbox TCC restrictions so Settings changes apply reliably on every launch.
- **PlayCover Native Mouse & Keyboard Mode**: Disables touch keymapping and enables scroll wheel & direct text input, fixing the login screen focus bug (auto-initializes PlayCover's `App Settings/<bundleId>.plist` if missing while preserving existing keys).
- **Hot-Update & Network Fixes**: Swizzles `NSURLSessionConfiguration.backgroundSessionConfigurationWithIdentifier:` to `defaultSessionConfiguration` (fixing the macCatalyst 629 KB `Network is unreachable` hang), plus an optional `forceIPv4` toggle for networks without IPv6 egress.
- **Diagnostics & Safe Trash-Only Uninstall**: Inspect Mach-O layout, UUID, `cryptid`, dynamic offsets, and `shell-last-run.log` in-app; clean up selected shortcuts, caches, configs, or `~/Documents` leftovers safely via `FileManager.trashItem` (reversible).

---

## 3. Architecture Summary

1. **No Decrypted IPA Needed**: In the App Store bundle, only the tiny ~70–90 KB Unity iOS boot stub (`1999`) is FairPlay-encrypted (`cryptid=1`); the ~144 MB `UnityFramework` containing all IL2CPP code is plaintext (`cryptid=0`). Our open-source `shell/entry.s` (with a `.space 0x1200` guardrail protecting `_main` from PlayCover dylib path injection) + `shell/shell.m` replaces only the boot stub.
2. **Bundled Config, On-Disk Pre-Patch & Shell Metal HUD**: During deploy, `R1999Core` applies a reversible signature-verified patch to PlayCover's copy of `UnityFramework` (with nested ad-hoc re-signing), embeds `r1999-config.plist` (including `enableMetalHUD` for `MTL_HUD_ENABLED=1`) inside the signed `.app`, and writes runtime diagnostics to `shell-last-run.log`.
3. **Compatibility**: Verified on CN `com.bluepoch.m.reverse1999` **v4.0.0 (build 210)** and **v4.1.0 (build 220)** on Apple Silicon (live-verified on M5 + macOS 27 at `4676×2630` & `115+ FPS`); Global (`com.bluepoch.m.en.reverse1999.ios`) and JP builds are supported via dynamic scanning (`swift run r1999-cli scan` or `python3 locate_offset.py` to pre-check).

---

## 4. CLI Quick Reference

```bash
./r1999 app                    # Build (if needed) and open R1999 Mac 助手.app
./r1999 scan                   # Auto-discover game & run read-only dynamic scan
./r1999 deploy                 # Build shell, validate signatures, atomically deploy to PlayCover
./r1999 install                # Create /Applications Finder shortcut
./r1999 uninstall              # Remove Finder shortcut only
./r1999 start                  # Launch PlayCover game
./r1999 verify                 # Verify shell, dynamic offsets, PlayTools, and codesign
./r1999 controls native        # Switch to native mouse/keyboard mode (auto-creates plist if missing)
./r1999 controls mapped        # Switch back to PlayCover keymapping mode

# SwiftPM CLI & Python read-only diagnostics
swift run r1999-cli status
swift run r1999-cli scan /Applications/1999.app
python3 extract.py
python3 locate_offset.py
```

---

## 5. Repository Structure

```text
R1999-for-Mac/
├── Package.swift                 # SwiftPM package (R1999Core / r1999-cli / R1999App / R1999CoreTests)
├── Sources/
│   ├── R1999Core/                # Core Swift engine (Mach-O, ARM64 scanner, APFS+zip-0 IPA prep, deploy, config, uninstall)
│   ├── R1999App/                 # Native macOS SwiftUI app ("R1999 Mac 助手")
│   └── r1999-cli/                # Swift CLI executable
├── Tests/R1999CoreTests/         # Unit tests
├── assets/artwork/               # Curated official promotional/UI imagery (© Bluepoch, non-commercial launcher UI only)
├── scripts/package-app.sh        # Release build & .app bundle packager with ad-hoc signing
├── shell/{entry.s,shell.m}       # Custom macCatalyst launch shell
├── r1999 / build.sh / 安装.command
├── locate_offset.py / extract.py / deploy.py / patch_ipa.py / patch_r1999.py
├── guide.html / IPA-SOURCES.md / README*.md
```

---

## 6. Credits & Disclaimer

- **Built & Generated by Gemini × Antigravity**: This entire project — including the custom macCatalyst launch shell, zero-hardcode dynamic scanning engine, native macOS SwiftUI app, and accompanying introduction video — was developed and produced end-to-end with **Gemini × Antigravity**.
- Special thanks to the **PlayCover** open-source community for macCatalyst conversion and `PlayTools`.
- All compilation and signing happen locally on your own Mac. Never distribute modified `.ipa` files or copyrighted game binaries.
