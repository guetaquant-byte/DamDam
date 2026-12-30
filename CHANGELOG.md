# Changelog

All notable changes to **DamDam (دَمدَم)** are documented in this file.

## [2.0.0] — 2026-12-30
### Added
- **Smart Persian ZWNJ (نیم‌فاصله) & Punctuation (`PersianTextNormalizer`):** 100% offline, <0.1ms normalization inserting standard ZWNJ (`می‌روم`, `نمی‌خواهم`, `کتاب‌ها`, `بزرگ‌تر`, `خانه‌ای`), normalizing Arabic `ي/ك` to Persian `ی/ک`, and adding smart commas (`،`) from speech pauses and clause connectors plus `?`/`؟` and `.` at sentence ends, with a toggle in the menu bar.
### Fixed
- **Welcome Guide Mic → Accessibility Transition:** Elevated the Welcome window to `.floating` during onboarding and re-asserted focus after macOS dismisses the Microphone TCC prompt so Step 2 (Accessibility) never gets buried behind other apps.
- **Fresh-Install Default Model:** Defaulted fresh installs to the fastest Persian model (`fa`).

## [1.9.4] — 2026-12-30
### Added
- **Zero-Config First-Run Model Auto-Download:** Fresh `.dmg` installs now automatically download the default Persian speech model (`fa.tzf.gz`, ~38 MB) and `silero_vad.onnx.gz` (plus `tinylid.bin.gz` for `en-fa`) on first launch.
- **Public Open-Source Release & `.dmg` Packaging:** Added `scripts/make_dmg.sh` to build `DamDam-1.9.4-arm64.dmg` with SHA-256 checksum, `INSTALL.txt`, and `/Applications` shortcut.
- **Self-Bootstrapping `build.sh`:** Automatically clones and builds `dkaraush/tinyasr` (`libtinyasr.a`) if not already present.

## [1.9.3] — 2026-12-30
### Added
- **Universal Dark-Mode & Black-Wallpaper Contrast:** Added dual-layer frosted-white halos + luminous cyan/white rims to DamDam's eyebrows, eyes, mouth, and `^ ◡ ^` completion face, plus a subtle outer glass glow so the orb stays crisp on both pure black and pure white backgrounds.
- **Updated Mascot App Icon (`AppIcon.icns`):** Redesigned the macOS app icon to match DamDam's new Liquid Glass mascot (eyes, eyebrows, cheek blush, and friendly smile).

## [1.9.2] — 2026-12-30
### Fixed
- **Menu Bar Popover Sizing:** Fixed `NSPopover` clipping on first click and expanding on second click by using `.fixedSize(horizontal: false, vertical: true)` and `NSHostingController.sizingOptions = [.preferredContentSize]`.

## [1.9.1] — 2026-12-29
### Added
- **5-Expression Listening Mouth:** Smoothly morphs between curious `'o'`, thoughtful side-smirk, warm engaged smile, calm attentive smile, and joyful emerald completion smile.
### Fixed
- Removed duplicate `onLevel` callback that overwrote live pitch state, removed `.drawingGroup()` raster blur for razor-sharp Retina vector rendering, and stabilized `NSVisualEffectView` clipping.

## [1.9.0] — 2026-12-29
### Changed
- **60/120fps Spring Physics Engine (`VoicePhysicsModel`):** Decoupled audio reactivity from `@Published` SwiftUI state into a dedicated semi-implicit Euler spring solver + GPU `Canvas` renderer for zero-stutter animations.

## [1.8.4] — 2026-12-29
### Added
- **Logarithmic dB Loudness & Real-Time Pitch (Tone) Detection:** Replaced linear RMS scaling with `-50 dB` to `-14 dB` mapping and autocorrelation pitch estimation (`95–290 Hz`) in `AudioCapture.swift`.

## [1.8.0 – 1.8.3] — 2026-12-29
### Changed
- **Rebranded to DamDam (دَمدَم):** Migrated project to `~/Documents/DamDam`, updated bundle ID to `local.damdam.dictate`, and introduced the expressive Liquid Glass mascot character.

## [1.7.0 – 1.7.3] — 2026-12-29
### Added
- **Liquid Glass Notch Droplet HUD:** Top-center notch emergence animation with frosted-white RTL/LTR live word chips and Copy button.
- **2-Step Onboarding Guide:** Guided Microphone + Accessibility setup window.
### Fixed
- **Live-Type Self-Cancellation (`v1.7.3`):** Tagged synthetic `CGEvent`s with `eventSourceUserData` so `HotkeyMonitor` ignores DamDam's own keystrokes in `live_type` mode.

## [1.0.0 – 1.6.x] — 2026-12-29
### Added
- Initial native macOS menu-bar dictation app powered by `dkaraush/tinyasr` (`libtinyasr.a`), supporting `fa`, `en-fa`, and `persian-lombalo` offline models, `Right Option` hold-to-talk, Auto-Paste (with Electron/Muse compatibility and password-manager clipboard protection), and Live-Type mode.
