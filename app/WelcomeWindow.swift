import AppKit
import AVFoundation
import ApplicationServices
import Foundation
import SwiftUI

enum WelcomeStep: Int {
    case microphone = 0
    case accessibility = 1
    case done = 2
}

final class WelcomeState: ObservableObject {
    @Published var micAuthorized: Bool = false
    @Published var axAuthorized: Bool = false
    @Published var step: WelcomeStep = .microphone
    @Published var hotkeyLabel: String = "Right Option"

    func refresh() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let ax = AXIsProcessTrusted()
        micAuthorized = mic
        axAuthorized = ax

        if !mic {
            step = .microphone
        } else if !ax {
            step = .accessibility
        } else {
            step = .done
        }
    }
}

private struct NativeVibrancyBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let ve = NSVisualEffectView()
        ve.material = .popover
        ve.blendingMode = .behindWindow
        ve.state = .active
        return ve
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct WelcomeView: View {
    @ObservedObject var state: WelcomeState
    var onRequestMic: () -> Void
    var onOpenAX: () -> Void
    var onSkipAX: () -> Void
    var onFinish: () -> Void

    var body: some View {
        ZStack {
            NativeVibrancyBackdrop()
                .ignoresSafeArea()

            VStack(spacing: 18) {
                HStack(spacing: 8) {
                    stepPill(index: 0, label: "میکروفون")
                    stepPill(index: 1, label: "پیست خودکار")
                    stepPill(index: 2, label: "آماده")
                }
                .padding(.top, 30)

                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 62, height: 62)
                        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                }

                Group {
                    switch state.step {
                    case .microphone: micStepView
                    case .accessibility: axStepView
                    case .done: doneStepView
                    }
                }
                .frame(maxWidth: .infinity)
                .transition(.opacity)

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.green)
                    Text("۱۰۰٪ آفلاین · صفر اینترنت · صفر ذخیرهٔ صدا یا متن")
                        .font(fa("Vazirmatn-Regular", 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 28)
        }
        .frame(width: 440, height: 390)
        .environment(\.layoutDirection, .rightToLeft)
        .animation(.easeInOut(duration: 0.24), value: state.step)
    }

    private var micStepView: some View {
        VStack(spacing: 14) {
            Text("مرحلهٔ ۱: اجازهٔ میکروفون")
                .font(fa("Vazirmatn-Bold", 19))
            Text("دَمدَم (\u{2066}DamDam\u{2069}) برای شنیدن صدای شما و تبدیل آن به متن روی خود مک به میکروفون نیاز دارد.")
                .font(fa("Vazirmatn-Regular", 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .environment(\.layoutDirection, .rightToLeft)

            Button(action: onRequestMic) {
                HStack(spacing: 7) {
                    Image(systemName: "mic.fill")
                    Text("فعال‌سازی میکروفون")
                        .font(fa("Vazirmatn-SemiBold", 13.5))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 26)
                .padding(.vertical, 10)
                .background(Color.accentColor, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private var axStepView: some View {
        VStack(spacing: 12) {
            Text("مرحلهٔ ۲: کنترل کلید و پیست خودکار")
                .font(fa("Vazirmatn-Bold", 18.5))
            Text("در \u{2066}macOS 27.3\u{2069} این دسترسی در بخش \u{2066}System & App Protection Override\u{2069} است و فقط برای تشخیص \u{2066}Right Option\u{2069} و ارسال خودکار \u{2066}Cmd+V\u{2069} لازم است.")
                .font(fa("Vazirmatn-Regular", 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .environment(\.layoutDirection, .rightToLeft)

            HStack(spacing: 10) {
                Button(action: onOpenAX) {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape.fill")
                        Text("باز کردن تنظیمات")
                            .font(fa("Vazirmatn-SemiBold", 13))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(Color.accentColor, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)

                Button(action: onSkipAX) {
                    Text("فعلاً رد کردن")
                        .font(fa("Vazirmatn-Medium", 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.primary.opacity(0.06), in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)

            Text("بعد از فعال کردن سوییچ، این پنجره خودکار سبز می‌شود.")
                .font(fa("Vazirmatn-Regular", 11))
                .foregroundStyle(.secondary)
        }
    }

    private var doneStepView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Color.green)
                    .font(.system(size: 20))
                Text("همه چیز آماده است!")
                    .font(fa("Vazirmatn-Bold", 19))
            }
            Text("کافی است کلید \(state.hotkeyLabel) را نگه دارید، فارسی یا انگلیسی صحبت کنید و رها کنید.")
                .font(fa("Vazirmatn-Regular", 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            Button(action: onFinish) {
                Text("شروع استفاده")
                    .font(fa("Vazirmatn-SemiBold", 13.5))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(Color.green, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
    }

    private func stepPill(index: Int, label: String) -> some View {
        let isActive = state.step.rawValue == index
        let isDone = state.step.rawValue > index
        return HStack(spacing: 4) {
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.green)
            } else {
                Circle()
                    .fill(isActive ? Color.accentColor : Color.primary.opacity(0.20))
                    .frame(width: 6.5, height: 6.5)
            }
            Text(label)
                .font(fa("Vazirmatn-Medium", 10.5))
                .foregroundStyle(isActive ? .primary : .secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear))
    }

    private func fa(_ name: String, _ size: CGFloat) -> Font {
        if NSFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: name.contains("Bold") ? .bold : (name.contains("Semi") ? .semibold : .regular))
    }
}

final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private let state = WelcomeState()
    private var pollTimer: Timer?
    private var activeObserver: NSObjectProtocol?
    var onDismiss: (() -> Void)?

    init(hotkeyLabel: String, onRequestMic: @escaping () -> Void, onOpenAX: @escaping () -> Void) {
        state.hotkeyLabel = hotkeyLabel
        state.refresh()

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 390),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = ""
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.level = .floating
        win.hidesOnDeactivate = false
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.center()
        win.isReleasedWhenClosed = false

        super.init(window: win)
        win.delegate = self

        let view = WelcomeView(
            state: state,
            onRequestMic: { [weak self] in
                onRequestMic()
                self?.startPolling()
            },
            onOpenAX: { [weak self] in
                win.level = .normal
                if let screen = win.screen ?? NSScreen.main {
                    let vf = screen.visibleFrame
                    win.setFrameOrigin(NSPoint(x: vf.maxX - win.frame.width - 20, y: vf.minY + 24))
                }
                onOpenAX()
                self?.startPolling()
            },
            onSkipAX: { [weak self] in
                UserDefaults.standard.set(true, forKey: "skippedAX")
                self?.closeGuide(markDone: true)
            },
            onFinish: { [weak self] in
                self?.closeGuide(markDone: true)
            }
        )
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 440, height: 390)
        win.contentView = host

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.state.refresh()
        }
    }

    deinit {
        if let obs = activeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refreshAndFocus() {
        state.refresh()
        window?.level = .floating
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        startPolling()
        // Re-assert focus after macOS finishes dismissing its native Microphone TCC alert
        for delay in [0.25, 0.65] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self else { return }
                self.state.refresh()
                self.window?.level = .floating
                self.window?.orderFrontRegardless()
                self.window?.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
        }
    }

    func show(hotkeyLabel: String) {
        state.hotkeyLabel = hotkeyLabel
        state.refresh()
        window?.level = .floating
        window?.hidesOnDeactivate = false
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        startPolling()
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let prevStep = self.state.step
            self.state.refresh()
            if prevStep == .microphone && self.state.step == .accessibility {
                self.refreshAndFocus()
            } else if prevStep == .accessibility && self.state.step == .done {
                self.window?.center()
                self.refreshAndFocus()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        pollTimer?.invalidate()
        pollTimer = nil
        onDismiss?()
    }

    private func closeGuide(markDone: Bool) {
        pollTimer?.invalidate()
        pollTimer = nil
        window?.orderOut(nil)
        if markDone {
            onDismiss?()
        }
    }
}
