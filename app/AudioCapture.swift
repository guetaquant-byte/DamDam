import AVFoundation
import Foundation

final class AudioCapture {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let targetFormat: AVAudioFormat? = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)

    // Serial queue prevents any data race or heavy work on the CoreAudio realtime thread
    private let processingQueue = DispatchQueue(label: "local.damdam.audio", qos: .userInteractive)
    private var pendingSamples: [Float] = []
    private var readOffset: Int = 0
    private let chunkSize = 1280 // 80 ms at 16 kHz
    private var running = false
    private var configObserver: NSObjectProtocol?

    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onVoiceMetrics: ((Float, Float) -> Void)?
    var onDisconnect: (() -> Void)?

    deinit {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func start() -> Bool {
        if running { return true }
        guard let targetFormat = targetFormat else { return false }

        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            return false
        }
        guard let conv = AVAudioConverter(from: hwFormat, to: targetFormat) else {
            return false
        }

        processingQueue.sync {
            self.converter = conv
            self.pendingSamples.removeAll(keepingCapacity: true)
            self.readOffset = 0
        }

        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: .main
            ) { [weak self] _ in
                guard let self = self, self.running else { return }
                _ = self.stop()
                self.onDisconnect?()
            }
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak self] buffer, _ in
            guard let self = self, buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
            // Copy PCM buffer out of realtime callback immediately so conversion runs off-thread
            guard let copy = Self.copyBuffer(buffer) else { return }
            self.processingQueue.async {
                self.processBuffer(copy)
            }
        }

        do {
            engine.prepare()
            try engine.start()
            running = true
            return true
        } catch {
            inputNode.removeTap(onBus: 0)
            return false
        }
    }

    func stop() -> [Float] {
        guard running else { return [] }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false

        var remainder: [Float] = []
        processingQueue.sync {
            if self.readOffset < self.pendingSamples.count {
                remainder = Array(self.pendingSamples[self.readOffset...])
            }
            self.pendingSamples.removeAll(keepingCapacity: false)
            self.readOffset = 0
            self.converter = nil
        }
        return remainder
    }

    private static func copyBuffer(_ src: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: src.format, frameCapacity: src.frameLength) else {
            return nil
        }
        copy.frameLength = src.frameLength
        let frames = Int(src.frameLength)
        let channels = Int(src.format.channelCount)
        if let srcF = src.floatChannelData, let dstF = copy.floatChannelData {
            if src.format.isInterleaved {
                memcpy(dstF[0], srcF[0], frames * channels * MemoryLayout<Float>.size)
            } else {
                for ch in 0..<channels {
                    memcpy(dstF[ch], srcF[ch], frames * MemoryLayout<Float>.size)
                }
            }
            return copy
        }
        if let srcI16 = src.int16ChannelData, let dstI16 = copy.int16ChannelData {
            let count = src.format.isInterleaved ? frames * channels : frames
            for ch in 0..<(src.format.isInterleaved ? 1 : channels) {
                memcpy(dstI16[ch], srcI16[ch], count * MemoryLayout<Int16>.size)
            }
            return copy
        }
        return nil
    }

    private func processBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let converter = converter, let targetFormat = targetFormat else { return }
        guard buffer.format.sampleRate > 0, buffer.frameLength > 0 else { return }

        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        guard ratio.isFinite, ratio > 0 else { return }

        let estimated = Double(buffer.frameLength) * ratio + 16.0
        guard estimated.isFinite, estimated > 0, estimated < 1_000_000 else { return }

        let outFrames = AVAudioFrameCount(estimated)
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else { return }

        var error: NSError?
        var inputConsumed = false
        let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
            if inputConsumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if status == .error || error != nil { return }
        guard let channelData = outBuffer.floatChannelData?[0] else { return }
        let frameCount = Int(outBuffer.frameLength)
        guard frameCount > 0 else { return }

        let samples = Array(UnsafeBufferPointer(start: channelData, count: frameCount))

        var sumSq: Float = 0
        for s in samples { sumSq += s * s }
        let rms = sqrt(sumSq / Float(frameCount))
        let db = 20.0 * log10f(max(rms, 1e-5))
        // Map -50 dB (quiet) .. -14 dB (loud speech) -> 0.0 .. 1.0
        let level = min(1.0, max(0.0, (db + 50.0) / 36.0))
        let pitch = Self.estimatePitch(samples: samples, rms: rms)
        DispatchQueue.main.async { [weak self] in
            self?.onLevel?(level)
            self?.onVoiceMetrics?(level, pitch)
        }

        pendingSamples.append(contentsOf: samples)
        while pendingSamples.count - readOffset >= chunkSize {
            let chunk = Array(pendingSamples[readOffset..<(readOffset + chunkSize)])
            readOffset += chunkSize
            onSamples?(chunk)
        }
        if readOffset > 16384 && readOffset * 2 >= pendingSamples.count {
            pendingSamples.removeFirst(readOffset)
            readOffset = 0
        }
    }

    private static func estimatePitch(samples: [Float], rms: Float) -> Float {
        guard rms > 0.004, samples.count >= 256 else { return -1.0 }
        let n = min(samples.count, 1024)
        var energy: Float = 0
        for i in 0..<n { energy += samples[i] * samples[i] }
        guard energy > 1e-6 else { return -1.0 }

        var bestLag = 0
        var bestCorr: Float = 0
        for lag in stride(from: 50, through: 190, by: 2) {
            if lag >= n { break }
            var sum: Float = 0
            let limit = n - lag
            for i in 0..<limit {
                sum += samples[i] * samples[i + lag]
            }
            let corr = sum / energy
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }
        guard bestLag > 0 else { return -1.0 }
        for lag in max(50, bestLag - 1)...min(190, bestLag + 1) {
            if lag >= n { break }
            var sum: Float = 0
            let limit = n - lag
            for i in 0..<limit {
                sum += samples[i] * samples[i + lag]
            }
            let corr = sum / energy
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }
        guard bestCorr > 0.35 else { return -1.0 }
        let freq = 16000.0 / Float(bestLag)
        return min(1.0, max(0.0, (freq - 95.0) / 195.0))
    }
}
