# Contributing to DamDam (دَمدَم)

Thank you for your interest in contributing to DamDam!

## Prerequisites
- macOS 14.0+ on Apple Silicon (`arm64`)
- Xcode Command Line Tools (`xcode-select --install`)
- Rust & Cargo (`https://rustup.rs`) — required only if `tinyasr/target/release/libtinyasr.a` has not been built yet

## Project Structure
```
DamDam/
├── app/                   # Swift / SwiftUI macOS application source
├── assets/                # AppIcon.icns & 1024px icon PNG
├── scripts/               # Packaging scripts (make_dmg.sh)
├── build.sh               # Clones/builds tinyasr if needed, compiles, signs & installs DamDam.app
├── THIRD_PARTY_NOTICES.md # Attributions & licenses
├── CHANGELOG.md           # Full release history
└── README.md / README.fa.md
```

## Building from Source
```bash
git clone https://github.com/guetaquant-byte/DamDam.git
cd DamDam
./build.sh
```
To package a distributable `.dmg` + `.sha256`:
```bash
./scripts/make_dmg.sh
```

## Pull Request Guidelines
- Keep changes focused and well-tested on macOS 14+.
- Never commit personal paths, API keys, or compiled binaries (`build/`, `dist/`, `tinyasr/`).
- Preserve RTL Persian support and universal light/dark mode contrast in UI changes.
