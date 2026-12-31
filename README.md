<p align="center">
  <strong>English</strong> | <a href="README.fa.md">فارسی (Persian)</a>
</p>

<p align="center">
  <img src="assets/DamDamIcon1024.png" width="128" height="128" alt="DamDam App Icon" />
</p>

<h1 align="center">DamDam (دَمدَم)</h1>

<p align="center">
  <strong>100% Offline, Real-Time Persian &amp; English Voice Dictation for macOS</strong><br/>
  Hold <code>Right Option</code> anywhere, speak naturally, and watch your words appear with a Liquid Glass notch companion.
</p>

<p align="center">
  <a href="https://github.com/guetaquant-byte/DamDam/actions/workflows/ci.yml"><img src="https://github.com/guetaquant-byte/DamDam/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
  <a href="https://github.com/guetaquant-byte/DamDam/releases/latest"><img src="https://img.shields.io/badge/Download-macOS%20DMG-blue?style=for-the-badge&logo=apple" alt="Download DMG" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-black?style=for-the-badge" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Privacy-100%25%20Offline-brightgreen?style=for-the-badge" alt="100% Offline" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT%20(No%20Anthropic)-purple?style=for-the-badge" alt="Custom License (MIT · No Anthropic)" /></a>
</p>

---

## Features

- **Hold-to-Dictate Anywhere:** Hold `Right Option` (configurable to `Left Option` or `Both`) in any macOS app — Notes, Safari, Slack, VS Code, Terminal, Muse, etc.
- **100% Offline & Private:** Powered by [TinyASR](https://github.com/dkaraush/tinyasr) (`libtinyasr.a`) running locally on Apple Silicon. Zero cloud APIs, zero telemetry, zero audio or text stored on disk.
- **Persian + English + Bilingual Auto-Detection:**
  - **Persian (`fa` — Zapformer, ~38 MB):** Fastest, ultra-accurate Persian streaming ASR.
  - **Bilingual (`en-fa` — Zipformer, ~33 MB):** Supports Persian, English, or automatic language detection via `tinylid`.
  - **Fine-Tuned Persian (`persian-lombalo`, ~35 MB):** Fine-tuned on the Neyshekar Persian dataset.
- **Liquid Glass Notch Companion:**
  - Emerges smoothly from behind the MacBook notch.
  - **60/120fps Spring Physics Mascot:** Reacts live to your voice volume (dB), pitch/tone (Hz), and speech rhythm with natural head nods, blinking eyes, expressive eyebrows, and a **5-expression listening mouth**.
  - **Universal Light & Dark Mode Contrast:** Dual-layer frosted halos keep the orb and mascot crisp on both pure black and pure white wallpapers.
- **Two Output Modes:**
  - **Auto-Paste (Default):** Copies and pastes cleanly via `Cmd+V` while preserving your existing clipboard (and skipping password-manager secrets via `org.nspasteboard.TransientType`).
  - **Live Type:** Types Unicode characters directly into the focused field in real time.

---

## Download & Install

### Option 1: Homebrew (Recommended)
```bash
brew install --cask guetaquant-byte/tap/damdam
```
*(Automatically handles Gatekeeper quarantine attributes.)*

### Option 2: Direct `.dmg` Download
1. Download the latest **`DamDam-2.0.0-arm64.dmg`** from [**GitHub Releases**](https://github.com/guetaquant-byte/DamDam/releases/latest).
2. Open the `.dmg` and drag **`DamDam.app`** into **`Applications`**.
3. **Important (Why macOS may show a "malware / could not verify" warning):** DamDam is 100% open-source, offline, and free — it is **not** malware. Modern macOS displays *"Apple could not verify DamDam is free of malware"* for any downloaded app that isn't notarized with a paid Apple Developer ID ($99/year). To open it once:
   - **Terminal (fastest):**
     ```bash
     xattr -cr /Applications/DamDam.app
     ```
   - **Or without Terminal:** Go to **System Settings → Privacy & Security** and click **Open Anyway**.
   - **Or via Homebrew** (above), which handles this automatically.
4. Launch **DamDam** from Applications:
   - On first launch, DamDam automatically downloads the ~38 MB offline Persian model (`fa.tzf`) and `silero_vad.onnx` into `~/Library/Application Support/DamDam/models`.
   - Follow the 2-step welcome guide to grant **Microphone** and **Accessibility** (for Auto-Paste / Live-Type).

---

## Built With & Credits

DamDam is made possible by these open-source projects, models, and native frameworks (full details in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)):

- **[dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)** — Streaming local Rust/C ASR engine (`Apache-2.0`)
- **[TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR)** — Pre-trained `fa.tzf` (Zapformer), `en-fa.tzf` (Zipformer), `tinylid.bin`, and `tinypar.tpar` models
- **[lombalo/persian-lombalo](https://huggingface.co/lombalo/persian-lombalo)** — Fine-tuned Persian ASR model (Neyshekar dataset)
- **[snakers4/silero-vad](https://github.com/snakers4/silero-vad)** — Silero Voice Activity Detection (`MIT`)
- **[rastikerdar/vazirmatn](https://github.com/rastikerdar/vazirmatn)** — Vazirmatn Persian typography (`SIL OFL-1.1`, optional with native macOS fallback)
- **Apple macOS Frameworks** — `Swift`, `SwiftUI`, `AppKit`, `AVFoundation`, `Carbon`, `ApplicationServices`, `QuartzCore`

---

## Architecture

```mermaid
flowchart LR
    Mic["Microphone (AVAudioEngine)"] --> AC["AudioCapture\n16kHz PCM + dB & Pitch"]
    AC --> ASR["TinyASR + Silero VAD\n(100% Local C/Rust)"]
    AC --> Phys["VoicePhysicsModel\n(60/120fps Springs)"]
    Phys --> HUD["DamDamFaceCanvas\n(Liquid Glass Notch HUD)"]
    ASR --> HUD
    ASR --> TI["TextInserter\n(Auto-Paste / Live Type)"]
```

---

## Build from Source

Prerequisites: **macOS 14.0+ (Apple Silicon)**, **Xcode Command Line Tools**, and **Rust / Cargo** (`rustup.rs`).

```bash
git clone https://github.com/guetaquant-byte/DamDam.git
cd DamDam
./build.sh
```

`build.sh` automatically clones and compiles `tinyasr` (`cargo build --release --features c-api`) if needed, compiles the Swift app, signs it with hardened runtime entitlements, installs it to `/Applications/DamDam.app`, and launches it.

To create a distributable `.dmg` and `.sha256`:
```bash
./scripts/make_dmg.sh
```

---

## Documentation & Policies

- [Release History (`CHANGELOG.md`)](CHANGELOG.md)
- [Security & Privacy (`SECURITY.md`)](SECURITY.md)
- [Contributing (`CONTRIBUTING.md`)](CONTRIBUTING.md)
- [Third-Party Notices (`THIRD_PARTY_NOTICES.md`)](THIRD_PARTY_NOTICES.md)
- [Code of Conduct (`CODE_OF_CONDUCT.md`)](CODE_OF_CONDUCT.md)
- [Custom License (`LICENSE`) — MIT + Non-Anthropic Restriction](LICENSE)
