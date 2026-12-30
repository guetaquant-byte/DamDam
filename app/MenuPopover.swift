import AppKit
import AVFoundation
import ApplicationServices
import Foundation
import SwiftUI

final class MenuBarState: ObservableObject {
    @Published var statusLabel: String = "آماده"
    @Published var isRecording: Bool = false
    @Published var isModelLoaded: Bool = false
    @Published var selectedModel: TinyModelKind = .fa
    @Published var enFaLang: EnFaLanguageMode = .auto
    @Published var installedModels: Set<TinyModelKind> = [.fa, .enFa]
    @Published var downloadingModel: TinyModelKind? = nil
    @Published var hotkey: HotkeyChoice = .rightOption
    @Published var liveTypeEnabled: Bool = false
    @Published var smartPersianEnabled: Bool = true
    @Published var soundEnabled: Bool = true
    @Published var micOK: Bool = false
    @Published var axOK: Bool = false
    @Published var lastDictation: String = ""

    func refreshPermissions() {
        micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        axOK = AXIsProcessTrusted()
    }
}

struct MenuBarPopoverView: View {
    @ObservedObject var state: MenuBarState
    var onSelectModel: (TinyModelKind) -> Void
    var onDownloadModel: (TinyModelKind) -> Void
    var onSelectEnFaLang: (EnFaLanguageMode) -> Void
    var onSelectHotkey: (HotkeyChoice) -> Void
    var onToggleLiveType: (Bool) -> Void
    var onToggleSmartPersian: (Bool) -> Void
    var onToggleSound: (Bool) -> Void
    var onOpenMic: () -> Void
    var onOpenAX: () -> Void
    var onCopyLast: () -> Void
    var onOpenGuide: () -> Void
    var onQuit: () -> Void

    static let width: CGFloat = 304

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(spacing: 10) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 30, height: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("دَمدَم · DamDam")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.primary)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(state.statusLabel)
                            .font(fa("Vazirmatn-Regular", 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("۱۰۰٪ محلی")
                    .font(fa("Vazirmatn-Medium", 10))
                    .foregroundStyle(Color.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.14), in: Capsule())
            }

            Divider().opacity(0.45)

            // Models list (ALL models visible, with Download button for uninstalled ones!)
            VStack(alignment: .leading, spacing: 6) {
                Text("مدل‌های گفتار")
                    .font(fa("Vazirmatn-SemiBold", 11))
                    .foregroundStyle(.secondary)

                modelRow(kind: .fa, title: "فارسی", subtitle: "سریع‌ترین · \u{2066}Zapformer · 38 MB\u{2069}")
                modelRow(kind: .enFa, title: "فارسی و انگلیسی", subtitle: "دوزبانه · \u{2066}Zipformer · 33 MB\u{2069}")

                if state.selectedModel == .enFa && state.installedModels.contains(.enFa) {
                    HStack(spacing: 5) {
                        langChip("خودکار", selected: state.enFaLang == .auto) { onSelectEnFaLang(.auto) }
                        langChip("فارسی", selected: state.enFaLang == .fa) { onSelectEnFaLang(.fa) }
                        langChip("انگلیسی", selected: state.enFaLang == .en) { onSelectEnFaLang(.en) }
                    }
                    .padding(.leading, 10)
                }

                modelRow(kind: .lombalo, title: "فارسی فاین‌تیون (\u{2066}Lombalo\u{2069})", subtitle: "دیتاست \u{2066}Neyshekar · 35 MB\u{2069}")
            }

            Divider().opacity(0.45)

            // Hotkey selector
            VStack(alignment: .leading, spacing: 6) {
                Text("کلید نگه‌داشتن")
                    .font(fa("Vazirmatn-SemiBold", 11))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    langChip("آپشن راست", selected: state.hotkey == .rightOption) { onSelectHotkey(.rightOption) }
                    langChip("آپشن چپ", selected: state.hotkey == .leftOption) { onSelectHotkey(.leftOption) }
                    langChip("هر دو", selected: state.hotkey == .bothOption) { onSelectHotkey(.bothOption) }
                }
            }

            Divider().opacity(0.45)

            // Quick toggles
            VStack(spacing: 8) {
                toggleRow(
                    icon: "speaker.wave.2",
                    title: "صدای افکت شروع و پایان",
                    isOn: Binding(get: { state.soundEnabled }, set: { onToggleSound($0) })
                )
                toggleRow(
                    icon: "character.cursor.ibeam",
                    title: "تایپ زنده داخل فیلد",
                    isOn: Binding(get: { state.liveTypeEnabled }, set: { onToggleLiveType($0) })
                )
                toggleRow(
                    icon: "text.badge.checkmark",
                    title: "نیم‌فاصله و ویرگول خودکار",
                    isOn: Binding(get: { state.smartPersianEnabled }, set: { onToggleSmartPersian($0) })
                )
            }

            Divider().opacity(0.45)

            // Permissions
            VStack(spacing: 5) {
                permissionLine(icon: "mic.fill", title: "میکروفون", granted: state.micOK, action: onOpenMic)
                permissionLine(icon: "keyboard", title: "کنترل کلید و پیست", granted: state.axOK, action: onOpenAX)
            }

            if !state.lastDictation.isEmpty {
                Button(action: onCopyLast) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.accentColor)
                        Text(state.lastDictation)
                            .font(fa("Vazirmatn-Regular", 11))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                        Text("کپی")
                            .font(fa("Vazirmatn-Medium", 11))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.45)

            // Footer
            HStack {
                Button(action: onOpenGuide) {
                    HStack(spacing: 4) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 11.5))
                        Text("راهنما و دسترسی‌ها")
                            .font(fa("Vazirmatn-Medium", 11))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onQuit) {
                    HStack(spacing: 4) {
                        Image(systemName: "power")
                            .font(.system(size: 11))
                        Text("خروج")
                            .font(fa("Vazirmatn-Medium", 11))
                    }
                    .foregroundStyle(Color.red.opacity(0.9))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func modelRow(kind: TinyModelKind, title: String, subtitle: String) -> some View {
        let installed = state.installedModels.contains(kind)
        let isSelected = state.selectedModel == kind && installed
        let isDownloading = state.downloadingModel == kind

        return Button {
            if installed {
                onSelectModel(kind)
            } else if !isDownloading {
                onDownloadModel(kind)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : (installed ? "circle" : "arrow.down.circle"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : (installed ? Color.secondary : Color.orange))
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(fa("Vazirmatn-Medium", 12))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(fa("Vazirmatn-Regular", 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isDownloading {
                    ProgressView()
                        .controlSize(.small)
                } else if !installed {
                    Text("دانلود")
                        .font(fa("Vazirmatn-Medium", 10.5))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Color.accentColor, in: Capsule())
                } else if isSelected {
                    Text("فعال")
                        .font(fa("Vazirmatn-Medium", 10))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private func langChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(fa("Vazirmatn-Medium", 10.5))
                .foregroundStyle(selected ? Color.white : .primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
    }

    private var statusDotColor: Color {
        if state.isRecording { return Color.red }
        return state.isModelLoaded ? Color.green : Color.orange
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
                .font(fa("Vazirmatn-Regular", 11.5))
                .foregroundStyle(.primary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    private func permissionLine(icon: String, title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(granted ? Color.green : Color.orange)
                    .frame(width: 18)
                Text(title)
                    .font(fa("Vazirmatn-Regular", 11.5))
                    .foregroundStyle(.primary)
                Spacer()
                Text(granted ? "مجاز ✓" : "تنظیمات")
                    .font(fa("Vazirmatn-Medium", 10.5))
                    .foregroundStyle(granted ? Color.green : Color.orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(granted ? 0.03 : 0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func fa(_ name: String, _ size: CGFloat) -> Font {
        if NSFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: name.contains("Bold") ? .bold : (name.contains("Semi") ? .semibold : .regular))
    }
}
