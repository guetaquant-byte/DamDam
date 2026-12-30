# Third-Party Notices & Attributions

DamDam (دَمدَم) is built on top of and downloads the following open-source libraries, models, and assets. We gratefully acknowledge their authors and respective licenses:

| Component | Author / Source | Purpose in DamDam | License |
| :--- | :--- | :--- | :--- |
| **TinyASR** | [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr) | Local Rust/C streaming ASR runtime (`libtinyasr.a`) | Apache-2.0 |
| **TinyASR Models** | [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) | `fa.tzf` (Zapformer), `en-fa.tzf` (Zipformer), `tinylid.bin`, `tinypar.tpar` | See upstream Hugging Face repo |
| **Persian Lombalo** | [lombalo/persian-lombalo](https://huggingface.co/lombalo/persian-lombalo) | Fine-tuned Persian ASR model (Neyshekar dataset) | See upstream Hugging Face repo |
| **Silero VAD** | [snakers4/silero-vad](https://github.com/snakers4/silero-vad) | Voice Activity Detection (`silero_vad.onnx`) | MIT |
| **Vazirmatn Font** | [rastikerdar/vazirmatn](https://github.com/rastikerdar/vazirmatn) | Optional Persian UI typography (falls back to native macOS system font if not installed) | SIL OFL-1.1 |
| **Apple macOS Frameworks** | Apple Inc. | `Swift`, `SwiftUI`, `AppKit`, `AVFoundation`, `Carbon`, `ApplicationServices`, `QuartzCore` | Apple SDK License |

### Design & UX Inspiration
- Hold-to-dictate macOS workflow inspired by minimalist menu-bar dictation tools.
- Liquid Glass notch companion and expressive listening micro-interactions inspired by modern Apple Liquid Glass aesthetics and companion-robot / language-app listening animations.
