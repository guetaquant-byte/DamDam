import AVFoundation
import Foundation

final class SoundFeedback {
    static let shared = SoundFeedback()

    private var startData: Data?
    private var stopData: Data?
    private var cancelData: Data?
    private var activePlayer: AVAudioPlayer?
    private let queue = DispatchQueue(label: "local.damdam.sound", qos: .userInteractive)

    var enabled: Bool = true

    private init() {
        // Warm, organic Liquid-Glass inspired harmonic chimes (48 kHz 16-bit mono WAV, zero external files)
        // Start: delicate rising glass shimmer (D5 -> F#5 -> A5 with gentle airy overtone)
        startData = Self.makeHarmonicChime(
            notes: [
                ChimeNote(freq: 587.33, start: 0.000, dur: 0.24, amp: 0.11, decay: 11.0, shimmer: 0.26),
                ChimeNote(freq: 739.99, start: 0.042, dur: 0.24, amp: 0.085, decay: 12.0, shimmer: 0.22),
                ChimeNote(freq: 880.00, start: 0.082, dur: 0.28, amp: 0.095, decay: 10.5, shimmer: 0.30),
            ],
            tailSec: 0.08
        )
        // Stop/Done: calm resolving two-note velvet drop (A5 -> E5 -> soft D5 glow)
        stopData = Self.makeHarmonicChime(
            notes: [
                ChimeNote(freq: 880.00, start: 0.000, dur: 0.18, amp: 0.085, decay: 13.0, shimmer: 0.18),
                ChimeNote(freq: 659.25, start: 0.045, dur: 0.22, amp: 0.095, decay: 12.0, shimmer: 0.20),
                ChimeNote(freq: 587.33, start: 0.090, dur: 0.28, amp: 0.075, decay: 10.0, shimmer: 0.14),
            ],
            tailSec: 0.08
        )
        // Cancel: muted, polite soft pluck (E4 -> B3)
        cancelData = Self.makeHarmonicChime(
            notes: [
                ChimeNote(freq: 329.63, start: 0.000, dur: 0.11, amp: 0.08, decay: 18.0, shimmer: 0.06),
                ChimeNote(freq: 246.94, start: 0.036, dur: 0.14, amp: 0.075, decay: 16.0, shimmer: 0.04),
            ],
            tailSec: 0.04
        )
    }

    func playStart() { play(startData, volume: 0.62) }
    func playStop() { play(stopData, volume: 0.56) }
    func playCancel() { play(cancelData, volume: 0.48) }

    private func play(_ data: Data?, volume: Float) {
        guard enabled, let data = data else { return }
        queue.async { [weak self] in
            guard let self = self else { return }
            do {
                let player = try AVAudioPlayer(data: data)
                player.volume = volume
                player.prepareToPlay()
                self.activePlayer = player
                player.play()
            } catch {
                // Non-fatal
            }
        }
    }

    private struct ChimeNote {
        let freq: Double
        let start: Double
        let dur: Double
        let amp: Double
        let decay: Double
        let shimmer: Double
    }

    private static func makeHarmonicChime(notes: [ChimeNote], tailSec: Double) -> Data {
        let sr: Double = 48000.0
        let totalDur = (notes.map { $0.start + $0.dur }.max() ?? 0.25) + tailSec
        let numSamples = Int(sr * totalDur)
        var raw = [Double](repeating: 0.0, count: numSamples)

        for i in 0..<numSamples {
            let t = Double(i) / sr
            var acc = 0.0
            for n in notes {
                let lt = t - n.start
                if lt < 0 || lt > n.dur + 0.06 { continue }
                // Raised-cosine ultra-smooth attack eliminates clicks completely
                let attackDur = 0.011
                let attack = lt < attackDur ? 0.5 * (1.0 - cos(.pi * lt / attackDur)) : 1.0
                let decay = exp(-lt * n.decay)
                let env = attack * decay
                // Subtle warm pitch glide down by 0.15% gives organic glass/marimba body
                let glide = 1.0 + 0.0018 * exp(-lt * 35.0)
                let w = 2.0 * .pi * n.freq * glide * lt
                let fund = sin(w)
                let oct = n.shimmer * sin(w * 2.0) * exp(-lt * 16.0)
                let bell = (n.shimmer * 0.28) * sin(w * 3.005) * exp(-lt * 26.0)
                acc += (fund + oct + bell) * env * n.amp
            }
            raw[i] = acc
        }

        // Tiny soft one-pole lowpass + subtle room echo tap (62ms, 14% wet) for airy space
        let tapOffset = Int(0.062 * sr)
        var wet = raw
        var lp = 0.0
        for i in 0..<numSamples {
            let echo = i >= tapOffset ? raw[i - tapOffset] * 0.14 : 0.0
            let sample = raw[i] + echo
            lp = lp + 0.42 * (sample - lp)
            wet[i] = tanh(lp * 1.15)
        }

        var pcm = [Int16](repeating: 0, count: numSamples)
        for i in 0..<numSamples {
            let clamped = max(-1.0, min(1.0, wet[i]))
            pcm[i] = Int16(clamped * 32767.0)
        }

        var wav = Data(capacity: 44 + numSamples * 2)
        let dataSize = UInt32(numSamples * 2)
        let chunkSize = UInt32(36) + dataSize
        let sr32 = UInt32(sr)
        wav.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        wav.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        wav.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        wav.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: sr32.littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: (sr32 * 2).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(2).littleEndian) { Array($0) })
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(16).littleEndian) { Array($0) })
        wav.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        wav.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
        pcm.withUnsafeBytes { wav.append(contentsOf: $0) }
        return wav
    }
}
