import AVFoundation

struct AudioLevel {
    var average: Float
    var peak: Float
    func applying(volume: Float) -> Self {
        guard volume.isFinite && volume > 0 else { return Self(average: -160, peak: -160) }
        let gain = 20 * log10(volume)
        return Self(average: max(-160, average + gain), peak: max(-160, peak + gain))
    }
    static func measure(_ buffer: AVAudioPCMBuffer, previous: [Self] = []) -> [Self] {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return [] }
        let count = Int(buffer.frameLength)
        let decay = Float(Double(count) / buffer.format.sampleRate) * 18
        return (0..<Int(buffer.format.channelCount)).map { channel in
            var squares: Double = 0
            var peak: Float = 0
            for frame in 0..<count {
                let sample = data[channel][frame].isFinite ? data[channel][frame] : 0
                squares += Double(sample) * Double(sample)
                peak = max(peak, abs(sample))
            }
            let average = Float(10 * log10(max(1e-16, squares / Double(count))))
            let instantaneousPeak = 20 * log10(max(1e-8, peak))
            let held = channel < previous.count ? previous[channel].peak - decay : -160
            return Self(average: average, peak: max(instantaneousPeak, held))
        }
    }
}

struct CompressorSettings {
    var threshold: Float = -18
    var ratio: Float = 4
    var makeup: Float = 0

    func reduction(for level: Float) -> Float {
        let over = level - threshold
        let slope = 1 - 1 / max(1, ratio)
        // A 6 dB soft knee avoids abrupt gain changes at the threshold.
        if over <= -3 { return 0 }
        if over < 3 { return slope * (over + 3) * (over + 3) / 12 }
        return slope * over
    }
}

struct StereoCompressorDSP {
    var reduction: Float = 0

    mutating func process(_ buffer: AVAudioPCMBuffer, settings: CompressorSettings) {
        guard let data = buffer.floatChannelData else { return }
        let channels = Int(buffer.format.channelCount)
        let frames = Int(buffer.frameLength)
        let attack = Float(exp(-1 / (0.005 * buffer.format.sampleRate)))
        let release = Float(exp(-1 / (0.100 * buffer.format.sampleRate)))
        let makeup = pow(Float(10), settings.makeup / 20)
        for frame in 0..<frames {
            var peak: Float = 0
            for channel in 0..<channels {
                let value = data[channel][frame]
                peak = max(peak, value.isFinite ? abs(value) : 0)
            }
            let level = 20 * log10(max(peak, 0.00000001))
            let target = settings.reduction(for: level)
            let coefficient = target > reduction ? attack : release
            reduction = coefficient * reduction + (1 - coefficient) * target
            let gain = pow(Float(10), -reduction / 20) * makeup
            for channel in 0..<channels {
                let value = data[channel][frame]
                data[channel][frame] = value.isFinite ? min(0.999, max(-0.999, value * gain)) : 0
            }
        }
    }
}

// All state and AVAudioEngine operations belong to this serial callback queue.
// Native AVCaptureAudioPreviewOutput remains the bypass path when disabled.
final class CompressorAudioSink: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "local.usb3viewer.compressor", qos: .userInitiated)
    private var enabled = false
    private var settings = CompressorSettings()
    private var volume: Float = 1
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var queuedFrames = 0
    private var generation = 0
    private var dsp = StereoCompressorDSP()
    private var failed = false
    private var outputMetering = false
    private var outputLevels: [AudioLevel] = []
    var diagnosticsURL: URL?
    private var diagnosticBuffers = 0
    var onFailure: ((String) -> Void)?

    func configure(enabled: Bool, settings: CompressorSettings, volume: Float) {
        queue.async { [self] in
            self.settings = settings
            self.volume = volume
            self.enabled = enabled
            failed = false
            if !enabled { stop() }
            engine?.mainMixerNode.outputVolume = volume
        }
    }

    func setOutputMetering(_ enabled: Bool) {
        queue.async { [self] in
            outputMetering = enabled
            if !enabled { outputLevels = [] }
        }
    }
    func readOutputLevels(_ completion: @escaping (Bool, Float, [AudioLevel]) -> Void) {
        queue.async { [self] in
            let levels = enabled && !failed && engine?.isRunning == true ? outputLevels : []
            completion(enabled, volume, levels)
        }
    }

    // Read DSP state on its owning queue; the UI never touches the render state.
    func readGainReduction(_ completion: @escaping (Float) -> Void) {
        queue.async { [self] in
            completion(enabled && !failed && engine?.isRunning == true ? dsp.reduction : 0)
        }
    }

    func shutdown() {
        queue.sync { enabled = false; stop() }
    }

    private func stop() {
        generation += 1
        player?.stop()
        engine?.stop()
        player = nil; engine = nil; format = nil
        queuedFrames = 0
        dsp = StereoCompressorDSP()
        outputLevels = []
    }

    private func prepare(_ newFormat: AVAudioFormat) throws {
        stop()
        let newEngine = AVAudioEngine()
        let newPlayer = AVAudioPlayerNode()
        newEngine.attach(newPlayer)
        newEngine.connect(newPlayer, to: newEngine.mainMixerNode, format: newFormat)
        newEngine.mainMixerNode.outputVolume = volume
        newEngine.prepare()
        try newEngine.start()
        engine = newEngine; player = newPlayer; format = newFormat
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard enabled, !failed else { return }
        do {
            guard let description = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
            let sourceFormat = AVAudioFormat(cmAudioFormatDescription: description)
            guard
                  sourceFormat.commonFormat == .pcmFormatFloat32,
                  let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))),
                  let targetFormat = AVAudioFormat(standardFormatWithSampleRate: sourceFormat.sampleRate, channels: sourceFormat.channelCount) else {
                throw NSError(domain: "USB3Compressor", code: 1, userInfo: [NSLocalizedDescriptionKey: "The audio input did not provide compatible PCM audio."])
            }
            source.frameLength = source.frameCapacity
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(source.frameLength), into: source.mutableAudioBufferList) == noErr else {
                throw NSError(domain: "USB3Compressor", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unable to read capture audio."])
            }
            if format != targetFormat || engine?.isRunning != true { try prepare(targetFormat) }
            guard let player, let buffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: source.frameLength),
                  let src = source.floatChannelData, let dst = buffer.floatChannelData else { return }
            buffer.frameLength = source.frameLength
            let count = Int(buffer.frameLength)
            let channels = Int(targetFormat.channelCount)
            // Keep at most about 40 ms (or two device packets) waiting for rendering.
            let limit = max(Int(targetFormat.sampleRate * 0.040), count * 2)
            guard queuedFrames + count <= limit else { return }
            for channel in 0..<channels {
                if sourceFormat.isInterleaved {
                    for frame in 0..<count { dst[channel][frame] = src[0][frame * channels + channel] }
                } else { dst[channel].update(from: src[channel], count: count) }
            }
            dsp.process(buffer, settings: settings)
            if outputMetering { outputLevels = AudioLevel.measure(buffer, previous: outputLevels) }
            queuedFrames += count
            if let diagnosticsURL {
                diagnosticBuffers += 1
                if diagnosticBuffers == 200 {
                    let report: [String: Any] = ["engineRunning": engine?.isRunning ?? false, "rendering": player.lastRenderTime != nil, "sampleRate": targetFormat.sampleRate, "channels": channels, "queuedMilliseconds": Double(queuedFrames) / targetFormat.sampleRate * 1000, "gainReductionDB": dsp.reduction, "thresholdDB": settings.threshold, "ratio": settings.ratio, "makeupDB": settings.makeup, "volume": volume]
                    if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: diagnosticsURL) }
                }
            }
            let token = generation
            player.scheduleBuffer(buffer, completionCallbackType: .dataRendered) { [weak self] _ in
                self?.queue.async { [weak self] in
                    guard let self, self.generation == token else { return }
                    self.queuedFrames = max(0, self.queuedFrames - count)
                }
            }
            if !player.isPlaying { player.play() }
        } catch {
            failed = true
            stop()
            let message = error.localizedDescription
            DispatchQueue.main.async { [weak self] in self?.onFailure?(message) }
        }
    }
}

func testAudioCompressor() {
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    func signal(_ amplitude: Float) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000)!
        buffer.frameLength = 48000
        for channel in 0..<2 {
            for i in 0..<48000 { buffer.floatChannelData![channel][i] = amplitude * (channel == 0 ? 1 : 0.5) }
        }
        return buffer
    }
    var dsp = StereoCompressorDSP()
    let settings = CompressorSettings(threshold: -18, ratio: 4, makeup: 0)
    let loud = signal(pow(10, -6 / 20))
    dsp.process(loud, settings: settings)
    let level = 20 * log10(abs(loud.floatChannelData![0][47999]))
    precondition(abs(level - (-15)) < 0.15, "Compression ratio/threshold incorrect")
    precondition(abs(loud.floatChannelData![1][47999] / loud.floatChannelData![0][47999] - 0.5) < 0.001, "Stereo balance changed")
    dsp = StereoCompressorDSP()
    let quiet = signal(pow(10, -30 / 20))
    dsp.process(quiet, settings: settings)
    precondition(abs(20 * log10(quiet.floatChannelData![0][47999]) + 30) < 0.01, "Below-threshold audio changed")
    dsp = StereoCompressorDSP()
    let unity = signal(0.25)
    dsp.process(unity, settings: CompressorSettings(threshold: -36, ratio: 1, makeup: 0))
    precondition(abs(unity.floatChannelData![0][47999] - 0.25) < 0.0001, "1:1 ratio changed audio")
    dsp = StereoCompressorDSP()
    let attackSignal = signal(pow(10, -6 / 20))
    dsp.process(attackSignal, settings: settings)
    precondition(abs(dsp.reduction - 9) < 0.15)
    let silence = signal(0)
    dsp.process(silence, settings: settings)
    precondition(silence.floatChannelData![0][47999] == 0)
    precondition(dsp.reduction < 0.01, "Compressor did not release after silence")
    let invalid = signal(0)
    invalid.floatChannelData![0][0] = .nan
    dsp.process(invalid, settings: settings)
    precondition(invalid.floatChannelData![0][0] == 0)
    let boosted = signal(0.8)
    dsp.process(boosted, settings: CompressorSettings(threshold: 0, ratio: 1, makeup: 12))
    precondition(boosted.floatChannelData![0][47999] <= 0.999)
    let settled = AVAudioPCMBuffer(pcmFormat: loud.format, frameCapacity: 4800)!
    settled.frameLength = 4800
    for channel in 0..<2 {
        settled.floatChannelData![channel].update(from: loud.floatChannelData![channel].advanced(by: 43200), count: 4800)
    }
    let measured = AudioLevel.measure(settled)
    precondition(abs(measured[0].peak - (-15)) < 0.15, "Output metering does not match processed audio")
    precondition(abs(measured[1].average - measured[0].average + 6.0206) < 0.01, "Output channel levels incorrect")
    precondition(measured[0].applying(volume: 0).average == -160, "Muted output meter not silent")
    precondition(abs(measured[0].applying(volume: 0.5).average - measured[0].average + 6.0206) < 0.01, "Output meter volume gain incorrect")
    print("Passed output metering checks: processed peaks, channel balance, volume, and mute.")
    print("Passed compressor checks: ratio, threshold, stereo link, 1:1, attack/release, silence, invalid samples, and output ceiling.")
}
