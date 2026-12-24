<div align="center">

# YOIN

**Offline & Hybrid Hi-Fi Music Player for Windows & Android**

*9 tactile hardware themes • Live audio-reactive FFT • 10-band MPV DSP Sound Lab • Floating Mini-Deck • Zero ads*

[![Latest Release](https://img.shields.io/github/v/release/PATROKLOS731/Yoin?style=for-the-badge&color=FF5500&label=Release)](https://github.com/PATROKLOS731/Yoin/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Windows%20x64%20%7C%20Android%20ARM64-1D212B?style=for-the-badge)](https://github.com/PATROKLOS731/Yoin/releases/latest)
[![Flutter](https://img.shields.io/badge/Built%20With-Flutter%20%2B%20MediaKit-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)

[**Download Latest Release**](https://github.com/PATROKLOS731/Yoin/releases/latest) • [**Report a Bug**](https://github.com/PATROKLOS731/Yoin/issues)

</div>

---

## Downloads

Grab the latest prebuilt binaries from [**GitHub Releases**](https://github.com/PATROKLOS731/Yoin/releases/latest):

| Platform | File | Install |
| :--- | :--- | :--- |
| **Windows Installer (x64)** | `Yoin-v1.2.0-Setup-x64.exe` | Recommended — Start Menu, Desktop shortcut, audio file associations & uninstaller |
| **Windows Portable (x64)** | `Yoin-v1.2.0-windows-x64.zip` | Extract anywhere and run `yoin.exe` |
| **Android (ARM64)** | `Yoin-v1.2.0-arm64.apk` | Sideload APK directly on device |

---

## 9 Bespoke Tactile Themes (Windows & Android)

Every theme transforms the workspace chrome, typography, waveform scrubber, Sound Lab faceplate, and **Full-Player hardware instrument** across both desktop and mobile:

| Theme | Aesthetic | Full-Player Instrument |
| :--- | :--- | :--- |
| **HI-FI** | Brushed Studio Rack & corner screws | 3-zone green/amber/orange LED spectrum rack |
| **LUX** | Liquid Chameleon Glass | Album-art adaptive ambient glow & fluid ribbon |
| **MONO** | Pure `#000000` Swiss OLED | `1px` wireframe index ledger & razor barcode meter |
| **CYBER** | Beveled Neon Cyberdeck | Dual cyan/magenta spectrum with peak-hold caps |
| **WARM** | 1970s Walnut & Brass Lounge | Spinning LP platter, pivoting tonearm & dual L/R analog VU needles |
| **CRT** | Green Phosphor Terminal | Scanline bezel & live dual-channel time-domain oscilloscope |
| **SYNTH** | Outrun Horizon Grid | Sliced retro sunset & twin vertical neon EQ towers |
| **GOLD** | 24K Obsidian Atelier | Top-down gallery spotlight & triple liquid gold ribbon |
| **BLOOD** | Crimson Noir HUD | Tactical corner reticles & bass-driven seismic heartbeat wave |

---

## Key Features

### Live Audio-Reactive FFT Engine
* **Windows:** Custom header-only C++17 **WASAPI Loopback** engine running a 1024-point Hann-windowed FFT (64 log-spaced bands, 64-pt oscilloscope waveform, stereo L/R VU RMS, and bass/mid/treble energy).
* **Android:** Native `Visualizer` stream bridged into the same unified FFT pipeline powering all 9 portrait instruments and Sound Lab curves.

### Hardware Rack Sound Lab (Desktop & Mobile)
* **10-Band Parametric EQ (`31 Hz` – `16 kHz`):** Glowing vertical LED faders with scroll-wheel fine-tuning, double-click reset, and a draggable response spline overlaid on the live FFT analyzer.
* **Master & FX Console:** Rotary controls for **Bass Boost**, **L/R Balance**, **Speed**, and **Pitch**, 6 audiophile presets (`Flat`, `Bass Boost`, `Vocal`, `Late Night`, `Punchy`, `Warm Vinyl`), FX modes (`Slowed + Reverb`, `8D Spatial`, `Nightcore`), **Loudness Normalization**, **Silence Trimming**, **Mono Sum**, and instant **A/B Bypass**.

### Native Windows Desktop Experience
* **Frameless Win32 Shell & Floating Mini-Deck:** Theme-matched titlebar with native Snap/resize, plus a 1-click **Always-on-Top Floating Mini-Deck** (`412×96px`) with live micro-FFT, favorite toggle, rotary volume knob, and razor scrubber.
* **Direct File Launch & Drag-and-Drop:** Single-instance `WM_COPYDATA` + `WM_DROPFILES` support — double-click or drag any `.mp3`, `.flac`, `.wav`, `.m4a`, `.aac`, `.ogg`, `.opus`, or music folder directly onto Yoin to play and auto-queue siblings.
* **Windows System Integration:** Native **SMTC** lock-screen/volume-flyout card with album art, hardware media keys, taskbar preview controls + progress fill, and configurable minimize-to-tray playback.

### Offline Library & Built-In Updates
* **Fast Local Scanning:** Custom folder/subfolder library, custom album/track ordering, folder profiles, synced `.lrc` lyrics with tap-to-seek and live offset editor, and an integrated **Stage | Lyrics | Up Next** switcher.
* **In-App Update Check:** Built-in GitHub Releases checker in **Settings** with 1-tap download links on both Windows and Android.

---

## Build From Source

```bash
git clone https://github.com/PATROKLOS731/Yoin.git
cd Yoin
flutter pub get

# Windows x64 Release + Installer
flutter build windows --release
ISCC.exe installer\yoin_setup.iss

# Android ARM64 Release
flutter build apk --release --target-platform android-arm64
```

---

<div align="center">
Made in India 🇮🇳
</div>