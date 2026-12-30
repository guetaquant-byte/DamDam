import AppKit
import Carbon
import Foundation

enum HotkeyChoice: String, CaseIterable {
    case rightOption = "right_option"
    case leftOption = "left_option"
    case bothOption = "both_option"

    var displayName: String {
        switch self {
        case .rightOption: return "Right Option (پیشنهادی)"
        case .leftOption: return "Left Option"
        case .bothOption: return "هر دو Option"
        }
    }
}

final class HotkeyMonitor {
    var choice: HotkeyChoice = .rightOption
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onCancel: (() -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distObserver: NSObjectProtocol?
    private var holdTimer: DispatchWorkItem?
    private var watchdogTimer: Timer?

    private var physicallyHeld = false
    private var activeDictation = false

    private let leftOptionMask: UInt = 0x00000020   // NX_DEVICELALTKEYMASK
    private let rightOptionMask: UInt = 0x00000040  // NX_DEVICERALTKEYMASK
    private let holdDebounceSec: TimeInterval = 0.13

    func start() {
        stop()
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
            return event
        }

        // Cancel cleanly on sleep / screen lock so mic never gets stuck open
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.forceCancel()
        })
        workspaceObservers.append(wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.forceCancel()
        })
        distObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.forceCancel()
        }

        // Watchdog reconciles state if Secure Event Input swallowed a key-up event
        let wd = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.reconcileState()
        }
        RunLoop.main.add(wd, forMode: .common)
        watchdogTimer = wd
    }

    func stop() {
        holdTimer?.cancel()
        holdTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { wsCenter.removeObserver(obs) }
        workspaceObservers.removeAll()
        if let d = distObserver {
            DistributedNotificationCenter.default().removeObserver(d)
            distObserver = nil
        }
        physicallyHeld = false
        activeDictation = false
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == TextInserter.syntheticTag ||
           TextInserter.isSuppressingOwnEvents {
            return
        }
        let raw = event.modifierFlags.rawValue
        let hasOtherMods = event.modifierFlags.contains(.command) ||
                           event.modifierFlags.contains(.control) ||
                           event.modifierFlags.contains(.shift)

        let leftDown = (raw & leftOptionMask) != 0
        let rightDown = (raw & rightOptionMask) != 0

        let targetDown: Bool
        switch choice {
        case .rightOption: targetDown = rightDown && !hasOtherMods
        case .leftOption: targetDown = leftDown && !hasOtherMods
        case .bothOption: targetDown = (leftDown || rightDown) && !hasOtherMods
        }

        if targetDown && !physicallyHeld {
            if IsSecureEventInputEnabled() { return }
            physicallyHeld = true
            holdTimer?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, self.physicallyHeld, !self.activeDictation else { return }
                if IsSecureEventInputEnabled() {
                    self.physicallyHeld = false
                    return
                }
                self.activeDictation = true
                self.onPress?()
            }
            holdTimer = item
            DispatchQueue.main.asyncAfter(deadline: .now() + holdDebounceSec, execute: item)
        } else if !targetDown && physicallyHeld {
            physicallyHeld = false
            holdTimer?.cancel()
            holdTimer = nil
            if activeDictation {
                activeDictation = false
                onRelease?()
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        if event.isARepeat { return }
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == TextInserter.syntheticTag ||
           TextInserter.isSuppressingOwnEvents {
            return
        }
        guard physicallyHeld || activeDictation else { return }
        // Once dictation is active, only Escape (keyCode 53) cancels; other keys are ignored
        // so live_type or accidental key presses do not kill an active session.
        if activeDictation && event.keyCode != 53 { return }
        holdTimer?.cancel()
        holdTimer = nil
        physicallyHeld = false
        if activeDictation {
            activeDictation = false
            onCancel?()
        }
    }

    private func reconcileState() {
        guard physicallyHeld || activeDictation else { return }
        if IsSecureEventInputEnabled() {
            forceCancel()
        }
    }

    private func forceCancel() {
        holdTimer?.cancel()
        holdTimer = nil
        physicallyHeld = false
        if activeDictation {
            activeDictation = false
            onCancel?()
        }
    }
}
