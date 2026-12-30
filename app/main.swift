import AppKit
import AVFoundation
import ApplicationServices
import Foundation
import SwiftUI

enum OutputMode: String, CaseIterable {
    case hudPaste = "hud_paste"
    case liveType = "live_type"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let menuState = MenuBarState()
    private let asr = TinyASREngine()
    private let audio = AudioCapture()
    private let hud = HUDPanel()
    private let hotkey = HotkeyMonitor()
    private var welcomeController: WelcomeWindowController?

    private var selectedModel: TinyModelKind = .fa
    private var enFaLangMode: EnFaLanguageMode = .auto
    private var outputMode: OutputMode = .hudPaste
    private var isRecording = false
    private var isFinishing = false
    private var currentSessionID: UInt64 = 0
    private var lastLiveTyped = ""
    private var lastDictation = ""

    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadPreferences()
        setupStatusBar()
        setupCallbacks()
        hotkey.start()
        loadSelectedModel()

        let micGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let axGranted = AXIsProcessTrusted()
        if !micGranted || (!axGranted && !defaults.bool(forKey: "skippedAX")) {
            showWelcomeGuide()
        } else if micGranted && axGranted {
            defaults.set(true, forKey: "onboardingDone")
        }
    }

    private func loadPreferences() {
        if let m = defaults.string(forKey: "model"), let kind = TinyModelKind(rawValue: m), asr.modelExists(kind) {
            selectedModel = kind
        } else if asr.modelExists(.fa) {
            selectedModel = .fa
        } else if asr.modelExists(.lombalo) {
            selectedModel = .lombalo
        } else {
            selectedModel = .fa
        }
        if let l = defaults.string(forKey: "enFaLang"), let lm = EnFaLanguageMode(rawValue: l) {
            enFaLangMode = lm
        }
        if let o = defaults.string(forKey: "outputMode"), let om = OutputMode(rawValue: o) {
            outputMode = om
        }
        if let hk = defaults.string(forKey: "hotkey"), let hkc = HotkeyChoice(rawValue: hk) {
            hotkey.choice = hkc
        }
        if defaults.object(forKey: "soundEnabled") != nil {
            SoundFeedback.shared.enabled = defaults.bool(forKey: "soundEnabled")
        } else {
            SoundFeedback.shared.enabled = true
        }
        if defaults.object(forKey: "smartPersianEnabled") != nil {
            asr.smartPersianEnabled = defaults.bool(forKey: "smartPersianEnabled")
        } else {
            asr.smartPersianEnabled = true
        }
        syncMenuState()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem?.button {
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }
        updateStatusIcon(recording: false)

        let view = MenuBarPopoverView(
            state: menuState,
            onSelectModel: { [weak self] kind in self?.setModel(kind) },
            onDownloadModel: { [weak self] kind in self?.downloadModel(kind) },
            onSelectEnFaLang: { [weak self] lm in self?.setEnFaLang(lm) },
            onSelectHotkey: { [weak self] hc in self?.setHotkey(hc) },
            onToggleLiveType: { [weak self] on in self?.setLiveType(on) },
            onToggleSmartPersian: { [weak self] on in self?.setSmartPersian(on) },
            onToggleSound: { [weak self] on in self?.setSound(on) },
            onOpenMic: { [weak self] in self?.closePopover(); self?.openMicSettings() },
            onOpenAX: { [weak self] in self?.closePopover(); self?.openAXSettings() },
            onCopyLast: { [weak self] in self?.copyLast(); self?.closePopover() },
            onOpenGuide: { [weak self] in self?.closePopover(); self?.showWelcomeGuide() },
            onQuit: { [weak self] in self?.quitApp() }
        )
        popover.behavior = .transient
        popover.animates = true
        let hostVC = NSHostingController(rootView: view)
        hostVC.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostVC
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            syncMenuState()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func closePopover() {
        if popover.isShown { popover.performClose(nil) }
    }

    private func updateStatusIcon(recording: Bool) {
        guard let button = statusItem?.button else { return }
        let symbol = recording ? "waveform.circle.fill" : "waveform"
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "DamDam")
        img?.isTemplate = !recording
        button.image = img
        button.contentTintColor = recording ? NSColor.systemTeal : nil
    }

    private func syncMenuState() {
        menuState.isRecording = isRecording
        menuState.isModelLoaded = asr.isLoaded
        menuState.selectedModel = selectedModel
        menuState.enFaLang = enFaLangMode
        var installed = Set<TinyModelKind>()
        for kind in TinyModelKind.allCases {
            if asr.modelExists(kind) { installed.insert(kind) }
        }
        menuState.installedModels = installed
        menuState.hotkey = hotkey.choice
        menuState.liveTypeEnabled = (outputMode == .liveType)
        menuState.smartPersianEnabled = asr.smartPersianEnabled
        menuState.soundEnabled = SoundFeedback.shared.enabled
        menuState.lastDictation = lastDictation
        menuState.refreshPermissions()
    }

    private func setupCallbacks() {
        hotkey.onPress = { [weak self] in
            DispatchQueue.main.async { self?.beginDictation() }
        }
        hotkey.onRelease = { [weak self] in
            DispatchQueue.main.async { self?.endDictation() }
        }
        hotkey.onCancel = { [weak self] in
            DispatchQueue.main.async { self?.cancelDictation() }
        }

        audio.onSamples = { [weak self] samples in
            guard let self = self, self.isRecording else { return }
            self.asr.pushAudio(sessionID: self.currentSessionID, samples: samples)
        }
        audio.onVoiceMetrics = { [weak self] level, pitch in
            guard let self = self, self.isRecording else { return }
            self.hud.updateVoiceMetrics(level: level, pitch: pitch)
        }
        audio.onDisconnect = { [weak self] in
            guard let self = self else { return }
            self.cancelDictation()
            self.hud.showError("میکروفون قطع یا تغییر کرد")
        }

        asr.onStatus = { [weak self] sid, badge in
            guard let self = self, sid == self.currentSessionID else { return }
            self.hud.updateBadge(badge)
        }
        asr.onPartial = { [weak self] sid, text in
            guard let self = self, sid == self.currentSessionID else { return }
            self.hud.updateLiveText(text)
            if self.outputMode == .liveType && self.isRecording {
                self.applyLiveDiff(newText: text)
            }
        }
        asr.onFinal = { [weak self] sid, text in
            guard let self = self, sid == self.currentSessionID else { return }
            self.isFinishing = false
            self.updateStatusIcon(recording: false)
            self.menuState.statusLabel = "آماده"
            if text.isEmpty {
                self.hud.hide()
                self.syncMenuState()
                return
            }
            self.lastDictation = text
            self.syncMenuState()

            if self.outputMode == .hudPaste {
                let pasted = TextInserter.pasteText(text)
                self.hud.flashDone(text, needsAX: !pasted)
            } else {
                self.applyLiveDiff(newText: text)
                self.lastLiveTyped = ""
                self.hud.flashDone(text, needsAX: !AXIsProcessTrusted())
            }
        }
        asr.onError = { [weak self] sid, msg in
            guard let self = self, sid == self.currentSessionID else { return }
            self.isRecording = false
            self.isFinishing = false
            self.updateStatusIcon(recording: false)
            self.menuState.statusLabel = "خطا"
            self.hud.showError(msg)
            self.syncMenuState()
        }
    }

    private func applyLiveDiff(newText: String) {
        if newText == lastLiveTyped { return }
        let oldChars = Array(lastLiveTyped)
        let newChars = Array(newText)
        var common = 0
        let limit = min(oldChars.count, newChars.count)
        while common < limit && oldChars[common] == newChars[common] {
            common += 1
        }
        let toDelete = oldChars.count - common
        let toInsert = String(newChars[common...])
        if toDelete > 0 {
            TextInserter.sendBackspaces(toDelete)
        }
        if !toInsert.isEmpty {
            TextInserter.typeUnicodeDelta(toInsert)
        }
        lastLiveTyped = newText
    }

    private func loadSelectedModel() {
        if !asr.modelExists(selectedModel) {
            menuState.statusLabel = "در حال دانلود مدل اولیه…"
            syncMenuState()
            downloadModel(selectedModel)
            return
        }
        menuState.statusLabel = "در حال بارگذاری مدل…"
        syncMenuState()
        asr.loadModel(selectedModel) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                self.menuState.statusLabel = "آماده"
            case .failure(let err):
                self.menuState.statusLabel = "خطای مدل"
                self.hud.showError(err.localizedDescription)
            }
            self.syncMenuState()
        }
    }

    private func beginDictation() {
        guard !isRecording && !isFinishing else { return }
        guard asr.isLoaded else {
            hud.showError("مدل هنوز بارگذاری نشده")
            return
        }
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async { self?.syncMenuState() }
            }
            return
        }
        if micStatus != .authorized {
            hud.showError("دسترسی میکروفون داده نشده")
            return
        }
        guard audio.start() else {
            hud.showError("خطا در شروع ضبط میکروفون")
            return
        }

        currentSessionID &+= 1
        lastLiveTyped = ""
        isRecording = true
        updateStatusIcon(recording: true)
        SoundFeedback.shared.playStart()
        menuState.statusLabel = "در حال ضبط…"
        let badge = (selectedModel == .enFa)
            ? (enFaLangMode == .en ? "EN" : (enFaLangMode == .fa ? "فا" : "AUTO"))
            : selectedModel.badgeText
        hud.showListening(badge: badge)
        asr.startSession(sessionID: currentSessionID, langMode: enFaLangMode)
        syncMenuState()
    }

    private func endDictation() {
        guard isRecording else { return }
        isRecording = false
        isFinishing = true
        SoundFeedback.shared.playStop()
        let sid = currentSessionID
        let rem = audio.stop()
        if !rem.isEmpty {
            asr.pushAudio(sessionID: sid, samples: rem)
        }
        hud.showProcessing()
        menuState.statusLabel = "در حال پردازش…"
        asr.finishSession(sessionID: sid)
        syncMenuState()
    }

    private func cancelDictation() {
        guard isRecording || isFinishing else { return }
        let sid = currentSessionID
        currentSessionID &+= 1
        isRecording = false
        isFinishing = false
        SoundFeedback.shared.playCancel()
        _ = audio.stop()
        asr.cancelSession(sessionID: sid)
        updateStatusIcon(recording: false)
        hud.hide()
        menuState.statusLabel = "آماده"
        syncMenuState()
    }

    private func setModel(_ kind: TinyModelKind) {
        selectedModel = kind
        defaults.set(kind.rawValue, forKey: "model")
        loadSelectedModel()
    }

    private func downloadModel(_ kind: TinyModelKind) {
        guard menuState.downloadingModel == nil else { return }
        menuState.downloadingModel = kind
        menuState.statusLabel = "در حال دانلود \(kind.rawValue)…"
        asr.downloadModel(kind) { [weak self] result in
            guard let self = self else { return }
            self.menuState.downloadingModel = nil
            switch result {
            case .success:
                self.setModel(kind)
            case .failure(let err):
                self.menuState.statusLabel = "خطای دانلود"
                self.hud.showError(err.localizedDescription)
                self.syncMenuState()
            }
        }
    }

    private func setEnFaLang(_ lm: EnFaLanguageMode) {
        enFaLangMode = lm
        defaults.set(lm.rawValue, forKey: "enFaLang")
        syncMenuState()
    }

    private func setHotkey(_ hc: HotkeyChoice) {
        hotkey.choice = hc
        defaults.set(hc.rawValue, forKey: "hotkey")
        syncMenuState()
    }

    private func setLiveType(_ on: Bool) {
        outputMode = on ? .liveType : .hudPaste
        defaults.set(outputMode.rawValue, forKey: "outputMode")
        syncMenuState()
    }

    private func setSmartPersian(_ on: Bool) {
        asr.smartPersianEnabled = on
        defaults.set(on, forKey: "smartPersianEnabled")
        syncMenuState()
    }

    private func setSound(_ on: Bool) {
        SoundFeedback.shared.enabled = on
        defaults.set(on, forKey: "soundEnabled")
        if on { SoundFeedback.shared.playStart() }
        syncMenuState()
    }

    private func copyLast() {
        guard !lastDictation.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lastDictation, forType: .string)
    }

    private func showWelcomeGuide() {
        if welcomeController == nil {
            let wc = WelcomeWindowController(
                hotkeyLabel: hotkey.choice.displayName,
                onRequestMic: { [weak self] in
                    let status = AVCaptureDevice.authorizationStatus(for: .audio)
                    if status == .notDetermined {
                        AVCaptureDevice.requestAccess(for: .audio) { _ in
                            DispatchQueue.main.async {
                                self?.syncMenuState()
                                // Pull Welcome right back to front smoothly so user immediately sees Step 2!
                                self?.welcomeController?.refreshAndFocus()
                            }
                        }
                    } else if status == .authorized {
                        // Already granted: refresh straight to Step 2 instead of jumping out to System Settings!
                        self?.welcomeController?.refreshAndFocus()
                    } else {
                        self?.openMicSettings()
                    }
                },
                onOpenAX: { [weak self] in
                    self?.openAXSettings()
                }
            )
            wc.onDismiss = { [weak self] in
                self?.defaults.set(true, forKey: "onboardingDone")
                self?.syncMenuState()
            }
            welcomeController = wc
        }
        welcomeController?.show(hotkeyLabel: hotkey.choice.displayName)
    }

    private func openMicSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openAXSettings() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func quitApp() {
        hotkey.stop()
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
