import AppKit
import AVFoundation

final class PreviewView: NSView {
    let preview = AVCaptureVideoPreviewLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspect
        layer?.addSublayer(preview)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.frame = bounds
        CATransaction.commit()
    }
}

// Input meters are independent of playback volume and mute.
final class StereoMeterView: NSView {
    struct Reading {
        let average: Float
        let peak: Float
        static func position(_ decibels: Float) -> CGFloat {
            guard decibels.isFinite else { return 0 }
            return CGFloat(min(1, max(0, (decibels + 60) / 60)))
        }
    }
    let meterTitle: String
    var readings: [Reading] = [] { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 400, height: 54) }
    init(frame: NSRect, title: String = "INPUT") {
        meterTitle = title
        super.init(frame: frame)
        toolTip = title == "INPUT" ? "Input levels before compression, volume, and mute, in dBFS." : "Output after compression, makeup gain, viewer volume, and mute, before macOS system volume, in dBFS."
        setAccessibilityElement(true)
        setAccessibilityLabel(title == "INPUT" ? "Stereo input level meters" : "Stereo output level meters")
        setAccessibilityRole(.levelIndicator)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    func update(_ values: [Reading]) {
        readings = Array(values.prefix(2))
        let labels = ["Left", "Right"]
        setAccessibilityValue((0..<2).map { i in
            i < readings.count ? "\(labels[i]): \(String(format: "%.1f", readings[i].average)) dBFS" : "\(labels[i]): no channel"
        }.joined(separator: "; "))
    }
    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let text: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let left: CGFloat = 64
        let width = max(100, bounds.width - left - 68)
        meterTitle.draw(at: NSPoint(x: 0, y: 23), withAttributes: text)
        for tick in [-60, -48, -36, -24, -12, 0] {
            let x = left + width * Reading.position(Float(tick))
            "\(tick)".draw(at: NSPoint(x: x - 7, y: 0), withAttributes: text)
        }
        for channel in 0..<2 {
            let y: CGFloat = channel == 0 ? 31 : 15
            let available = channel < readings.count
            let value = available ? Reading.position(readings[channel].average) : 0
            (channel == 0 ? "L" : "R").draw(at: NSPoint(x: 50, y: y), withAttributes: text)
            for segment in 0..<40 {
                let fraction = CGFloat(segment + 1) / 40
                let db = Float(fraction) * 60 - 60
                let color: NSColor = db >= -3 ? .systemRed : db >= -12 ? .systemYellow : .systemGreen
                (available && fraction <= value ? color : NSColor.quaternaryLabelColor).setFill()
                NSBezierPath(roundedRect: NSRect(x: left + CGFloat(segment) * width / 40, y: y + 2, width: max(1, width / 40 - 2), height: 10), xRadius: 1, yRadius: 1).fill()
            }
            if available && readings[channel].peak > -60 {
                NSColor.labelColor.setFill()
                NSRect(x: left + (width - 2) * Reading.position(readings[channel].peak), y: y + 1, width: 2, height: 12).fill()
            }
            let label = available ? (readings[channel].average <= -60 ? "<−60 dBFS" : String(format: "%5.1f dBFS", readings[channel].average)) : "—"
            label.draw(at: NSPoint(x: left + width + 10, y: y), withAttributes: text)
        }
    }
}

final class GainReductionMeterView: NSView {
    private var reduction: Float = 0
    private var active = false
    override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 22) }
    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Compressor gain reduction before makeup gain. The bar spans 0–36 dB; the number shows the current reduction."
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        setAccessibilityLabel("Compressor gain reduction")
        update(0, enabled: false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    func update(_ value: Float, enabled: Bool) {
        let next = value.isFinite ? max(0, value) : 0
        guard active != enabled || abs(next - reduction) >= 0.05 || accessibilityValue() == nil else { return }
        active = enabled; reduction = next
        setAccessibilityValue(enabled ? String(format: "%.1f dB reduction", next) : "Off")
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: active ? NSColor.labelColor : NSColor.secondaryLabelColor]
        "GR".draw(at: NSPoint(x: 0, y: 5), withAttributes: attributes)
        let track = NSRect(x: 20, y: 7, width: 42, height: 8)
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        if active && reduction > 0 {
            NSColor.systemOrange.setFill()
            NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(1, reduction / 36)), height: track.height), xRadius: 2, yRadius: 2).fill()
        }
        let text = active ? (reduction < 0.05 ? "0.0 dB" : String(format: "−%.1f dB", reduction)) : "Off"
        text.draw(at: NSPoint(x: 68, y: 5), withAttributes: attributes)
    }
}

enum CaptureFPS {
    static let common: [Double] = [1, 5, 10, 15, 20, 23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 90, 100, 119.88, 120, 144, 165, 240]
    static func accepts(_ fps: Double, minimum: Double, maximum: Double) -> Bool {
        fps.isFinite && fps > 0 && fps >= minimum - 0.000001 && fps <= maximum + 0.000001
    }
    static func menuRates(_ ranges: [(Double, Double)]) -> [Double] {
        var rates: [Double] = []
        for (minimum, maximum) in ranges where minimum.isFinite && maximum.isFinite && minimum > 0 && maximum >= minimum {
            for fps in [minimum, maximum] + common.filter({ accepts($0, minimum: minimum, maximum: maximum) }) {
                if !rates.contains(where: { abs($0 - fps) < 0.001 }) { rates.append(fps) }
            }
        }
        return rates.sorted(by: >)
    }
    static func label(_ fps: Double) -> String {
        if abs(fps - fps.rounded()) < 0.001 { return String(format: "%.0f", fps) }
        var result = String(format: "%.3f", fps)
        while result.last == "0" { result.removeLast() }
        if result.last == "." { result.removeLast() }
        return result
    }
    static func duration(_ fps: Double, in range: AVFrameRateRange) -> CMTime {
        if abs(fps - range.maxFrameRate) < 0.000001 { return range.minFrameDuration }
        if abs(fps - range.minFrameRate) < 0.000001 { return range.maxFrameDuration }
        let requested = CMTime(seconds: 1 / fps, preferredTimescale: 1_000_000_000)
        return CMTimeMaximum(range.minFrameDuration, CMTimeMinimum(range.maxFrameDuration, requested))
    }
}

struct PreviewModeRank {
    let fps: Double
    let pixels: Int64
    let nativeYUV: Bool
    var biPlanar: Bool = false
    func preferred(over other: Self) -> Bool {
        if abs(fps - other.fps) > 0.1 { return fps > other.fps }
        if nativeYUV != other.nativeYUV { return nativeYUV }
        if pixels != other.pixels { return pixels > other.pixels }
        return biPlanar && !other.biPlanar
    }
}

final class CaptureStats: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let destination: String
    var warmup = 30
    var count = 0
    var firstPTS = 0.0
    var firstWall = 0.0
    var dropped = 0
    init(destination: String) { self.destination = destination }
    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) { dropped += 1 }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard count < 181 else { return }
        if warmup > 0 { warmup -= 1; return }
        let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let wall = ProcessInfo.processInfo.systemUptime
        if count == 0 { firstPTS = pts; firstWall = wall }
        count += 1
        if count == 181 {
            let dims = CMSampleBufferGetFormatDescription(sampleBuffer).map { CMVideoFormatDescriptionGetDimensions($0) }
            let record: [String: Any] = ["frames": count, "timestampFPS": 180 / (pts - firstPTS), "deliveredFPS": 180 / (wall - firstWall), "dropped": dropped, "width": dims?.width ?? 0, "height": dims?.height ?? 0]
            if let data = try? JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: destination)) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let session = AVCaptureSession()
    let statsOutput = AVCaptureVideoDataOutput()
    var statsSink: CaptureStats?
    let statsQueue = DispatchQueue(label: "local.usb3viewer.capture-stats", qos: .userInitiated)
    let queue = DispatchQueue(label: "local.usb3viewer.capture", qos: .userInitiated)
    let audioPreview = AVCaptureAudioPreviewOutput()
    let meterOutput = AVCaptureAudioDataOutput()
    let meterSink = CompressorAudioSink()
    let meters = StereoMeterView(frame: .zero)
    let outputMeters = StereoMeterView(frame: .zero, title: "OUTPUT")
    let meterRow = NSStackView()
    let meterUIReady = DispatchSemaphore(value: 1)
    var captureActivity: NSObjectProtocol?
    var meterTimer: DispatchSourceTimer?
    var meterDisplayVisible = true // Capture-queue state; hides meter UI work with the panel.
    var controlsHidden = false
    let controls = NSStackView()
    let hideControlsButton = NSButton(title: "Hide Controls", target: nil, action: nil)
    let showControlsButton = NSButton(title: "Show Controls", target: nil, action: nil)
    let controlsMenuItem = NSMenuItem(title: "Hide Controls", action: nil, keyEquivalent: "h")
    var previewToControls: NSLayoutConstraint!
    var previewToBottom: NSLayoutConstraint!
    var metersEnabled = true
    let meterButton = NSButton(title: "Hide Meters", target: nil, action: nil)
    let defaults = UserDefaults.standard
    var window: NSWindow!
    let preview = PreviewView(frame: .zero)
    let videoPicker = NSPopUpButton()
    let audioPicker = NSPopUpButton()
    let fpsPicker = NSPopUpButton()
    var selectedFPS: Double?
    let appearancePicker = NSPopUpButton()
    let status = NSTextField(labelWithString: "Starting…")
    let saveStatus = NSTextField(labelWithString: "")
    var videoDevices: [AVCaptureDevice] = []
    var audioDevices: [AVCaptureDevice] = []
    var observers: [NSObjectProtocol] = []
    var retryTimer: Timer?
    var configuring = false
    var pendingConfiguration = false
    var permissionGranted = false
    var muted = false
    var volume: Float = 1
    var currentVideoID: String?
    var currentAudioID: String?
    var runtimeFailure = false
    var compressorEnabled = false
    var compressorSettings = CompressorSettings()
    let compressorToggle = NSButton(checkboxWithTitle: "Compressor", target: nil, action: nil)
    let thresholdSlider = NSSlider()
    let ratioSlider = NSSlider()
    let makeupSlider = NSSlider()
    let thresholdLabel = NSTextField(labelWithString: "")
    let ratioLabel = NSTextField(labelWithString: "")
    let makeupLabel = NSTextField(labelWithString: "")
    let gainReductionMeter = GainReductionMeterView(frame: .zero)
    var gainReductionTimer: Timer?
    var gainReductionReadPending = false
    let muteButton = NSButton(title: "Mute", target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        controlsHidden = defaults.bool(forKey: "controlsHidden")
        meterDisplayVisible = !controlsHidden
        if let index = CommandLine.arguments.firstIndex(of: "--compressor-stats"), CommandLine.arguments.indices.contains(index + 1) {
            meterSink.diagnosticsURL = URL(fileURLWithPath: CommandLine.arguments[index + 1])
        }
        compressorEnabled = defaults.bool(forKey: "compressorEnabled")
        compressorSettings.threshold = min(0, max(-36, defaults.object(forKey: "compressorThreshold") as? Float ?? -18))
        compressorSettings.ratio = min(10, max(1, defaults.object(forKey: "compressorRatio") as? Float ?? 4))
        compressorSettings.makeup = min(12, max(0, defaults.object(forKey: "compressorMakeup") as? Float ?? 0))
        meterOutput.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: true]
        meterOutput.setSampleBufferDelegate(meterSink, queue: meterSink.queue)
        meterSink.onFailure = { [weak self] message in
            guard let self, self.compressorEnabled else { return }
            self.compressorEnabled = false
            self.defaults.set(false, forKey: "compressorEnabled")
            self.updateCompressorControls()
            self.startCapture()
            self.saveStatus.stringValue = "Compressor unavailable: \(message) Using original audio."
        }
        metersEnabled = defaults.object(forKey: "metersEnabled") as? Bool ?? true
        if let index = CommandLine.arguments.firstIndex(of: "--capture-stats"), CommandLine.arguments.indices.contains(index + 1) {
            statsSink = CaptureStats(destination: CommandLine.arguments[index + 1])
            statsOutput.alwaysDiscardsLateVideoFrames = true
            statsOutput.setSampleBufferDelegate(statsSink, queue: statsQueue)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemAppearanceChanged), name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        applyAppearance()
        buildMenus()
        buildWindow()
        startGainReductionMeter()
        preview.preview.session = session
        captureActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Live USB capture preview")
        volume = defaults.object(forKey: "volume") as? Float ?? 1
        muted = defaults.bool(forKey: "muted")
        muteButton.title = muted ? "Unmute" : "Mute"
        status.stringValue = "Allow Camera and Microphone access to view your capture device."
        requestPermissions()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.refreshDevices()
                let videoID = self.videoPicker.selectedItem?.representedObject as? String
                let audioID = self.audioPicker.selectedItem?.representedObject as? String
                // Unrelated device changes should not interrupt a live feed.
                if videoID != self.currentVideoID || audioID != self.currentAudioID {
                    self.startCapture()
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: .main) { [weak self] note in
            self?.runtimeFailure = true
            self?.status.stringValue = "Capture interrupted. Close other capture windows if needed, then click Re-connect."
        })
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, self.permissionGranted, !self.configuring, !self.runtimeFailure else { return }
            if self.currentVideoID == nil {
                self.refreshDevices(); self.startCapture()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func buildMenus() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About USB3 Viewer", action: #selector(about), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit USB3 Viewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let viewItem = NSMenuItem(); menu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View"); viewItem.submenu = viewMenu
        viewMenu.addItem(withTitle: "Enter Full Screen", action: #selector(fullScreen), keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(withTitle: "Mute / Unmute", action: #selector(toggleMute), keyEquivalent: "m")
        viewMenu.addItem(withTitle: "Re-connect", action: #selector(retry), keyEquivalent: "r")
        viewMenu.addItem(.separator())
        controlsMenuItem.target = self
        controlsMenuItem.action = #selector(toggleControls)
        controlsMenuItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(controlsMenuItem)
        NSApp.mainMenu = menu
    }

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "USB3 Viewer"
        window.minSize = NSSize(width: 800, height: 480)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        let root = NSView(); window.contentView = root
        controls.orientation = .vertical; controls.detachesHiddenViews = true; controls.alignment = .leading; controls.spacing = 8
        controls.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 8, right: 14)
        func row(_ views: [NSView]) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = 8
            return stack
        }
        func caption(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: 12)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            return label
        }
        func spacer() -> NSView {
            let view = NSView()
            view.setContentHuggingPriority(.defaultLow, for: .horizontal)
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: 0).isActive = true
            return view
        }
        func flexibleWidth(_ view: NSView, minimum: CGFloat, preferred: CGFloat) {
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: minimum).isActive = true
            view.widthAnchor.constraint(lessThanOrEqualToConstant: preferred).isActive = true
            let ideal = view.widthAnchor.constraint(equalToConstant: preferred)
            ideal.priority = .defaultHigh; ideal.isActive = true
        }
        videoPicker.target = self; videoPicker.action = #selector(selectionChanged)
        audioPicker.target = self; audioPicker.action = #selector(selectionChanged)
        fpsPicker.target = self; fpsPicker.action = #selector(fpsChanged)
        videoPicker.toolTip = "Video input. Click Save Defaults to remember it."
        audioPicker.toolTip = "Audio input. Click Save Defaults to remember it."
        fpsPicker.toolTip = "Supported capture frame rates. Your choice is saved per device."
        fpsPicker.addItem(withTitle: "Auto (fastest)"); fpsPicker.isEnabled = false
        flexibleWidth(videoPicker, minimum: 150, preferred: 260)
        fpsPicker.setContentHuggingPriority(.required, for: .horizontal)
        fpsPicker.setContentCompressionResistancePriority(.required, for: .horizontal)
        let save = NSButton(title: "Save Defaults", target: self, action: #selector(saveDefaults))
        let full = NSButton(title: "Full Screen", target: self, action: #selector(fullScreen))
        muteButton.target = self; muteButton.action = #selector(toggleMute); muteButton.bezelStyle = .rounded
        meterButton.target = self; meterButton.action = #selector(toggleMeters); meterButton.bezelStyle = .rounded
        meterButton.title = metersEnabled ? "Hide Meters" : "Show Meters"
        meterButton.toolTip = "Show or hide both input and output meters."
        meterRow.isHidden = !metersEnabled
        let slider = NSSlider(value: Double(defaults.object(forKey: "volume") as? Float ?? 1), minValue: 0, maxValue: 1, target: self, action: #selector(volumeChanged(_:)))
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        slider.toolTip = "Capture audio playback volume"
        let reconnect = NSButton(title: "Re-connect", target: self, action: #selector(self.retry))
        appearancePicker.target = self; appearancePicker.action = #selector(appearanceChanged)
        appearancePicker.toolTip = "Light, Dark, or Match Mac. Saved immediately."
        for (title, value) in [("Match Mac", "system"), ("Light", "light"), ("Dark", "dark")] {
            appearancePicker.addItem(withTitle: title)
            appearancePicker.lastItem?.representedObject = value
        }
        appearancePicker.selectItem(at: ["system", "light", "dark"].firstIndex(of: defaults.string(forKey: "appearanceMode") ?? "system") ?? 0)
        appearancePicker.setContentHuggingPriority(.required, for: .horizontal)
        appearancePicker.setContentCompressionResistancePriority(.required, for: .horizontal)
        hideControlsButton.target = self; hideControlsButton.action = #selector(toggleControls)
        hideControlsButton.toolTip = "Hide the bottom panel. Restore it with Show Controls or Command-Shift-H."
        for button in [reconnect, save, full, hideControlsButton, meterButton] {
            button.bezelStyle = .rounded
            button.widthAnchor.constraint(equalToConstant: 104).isActive = true
        }
        let videoLabel = caption("Video")
        let audioLabel = caption("Audio")
        let headerRow = row([videoLabel, videoPicker, caption("FPS"), fpsPicker, caption("Appearance"), appearancePicker, spacer(), save, hideControlsButton])
        let audioRow = row([audioLabel, audioPicker, spacer(), full, meterButton])
        let transportRow = row([caption("Volume"), slider, muteButton, spacer(), reconnect])
        saveStatus.textColor = .secondaryLabelColor; saveStatus.font = .systemFont(ofSize: 11)
        saveStatus.lineBreakMode = .byTruncatingTail
        saveStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail; status.alignment = .right
        let footerRow = row([saveStatus, spacer(), status])
        meterRow.orientation = .horizontal; meterRow.alignment = .centerY; meterRow.spacing = 24
        meterRow.distribution = .fillEqually
        meterRow.addArrangedSubview(meters); meterRow.addArrangedSubview(outputMeters)
        let compressorRow = NSStackView()
        compressorRow.orientation = .horizontal; compressorRow.alignment = .centerY; compressorRow.spacing = 12
        compressorToggle.target = self; compressorToggle.action = #selector(compressorToggled)
        compressorToggle.toolTip = "Compress playback audio. Off uses the original direct audio preview."
        compressorToggle.widthAnchor.constraint(equalToConstant: 96).isActive = true
        let preferredRowWidth = compressorRow.widthAnchor.constraint(equalToConstant: 852)
        preferredRowWidth.priority = .defaultHigh
        preferredRowWidth.isActive = true
        compressorRow.addArrangedSubview(compressorToggle)
        for (slider, label, minimum, maximum, value, help) in [
            (thresholdSlider, thresholdLabel, -36.0, 0.0, Double(compressorSettings.threshold), "Threshold: audio above this level is reduced."),
            (ratioSlider, ratioLabel, 1.0, 10.0, Double(compressorSettings.ratio), "Ratio: higher values reduce loud peaks more."),
            (makeupSlider, makeupLabel, 0.0, 12.0, Double(compressorSettings.makeup), "Makeup gain: restore playback loudness after compression.")
        ] {
            slider.minValue = minimum; slider.maxValue = maximum; slider.doubleValue = value
            slider.target = self; slider.action = #selector(compressorAdjusted); slider.isContinuous = true; slider.toolTip = help
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
            slider.widthAnchor.constraint(lessThanOrEqualToConstant: 100).isActive = true
            let preferredWidth = slider.widthAnchor.constraint(equalToConstant: 100)
            preferredWidth.priority = .defaultHigh; preferredWidth.isActive = true
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.alignment = .right
            let labelWidth: CGFloat = label === thresholdLabel ? 110 : (label === ratioLabel ? 76 : 90)
            label.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true
            let pair = NSStackView(views: [label, slider])
            pair.orientation = .horizontal
            pair.alignment = .centerY
            pair.spacing = 4
            pair.widthAnchor.constraint(equalTo: slider.widthAnchor, constant: labelWidth + 4).isActive = true
            compressorRow.addArrangedSubview(pair)
        }
        thresholdSlider.widthAnchor.constraint(equalTo: ratioSlider.widthAnchor).isActive = true
        thresholdSlider.widthAnchor.constraint(equalTo: makeupSlider.widthAnchor).isActive = true
        gainReductionMeter.widthAnchor.constraint(equalToConstant: 120).isActive = true
        gainReductionMeter.heightAnchor.constraint(equalToConstant: 22).isActive = true
        compressorRow.addArrangedSubview(gainReductionMeter)
        updateCompressorControls()
        for v in [headerRow, audioRow, transportRow, compressorRow, meterRow, footerRow] { controls.addArrangedSubview(v) }
        root.addSubview(preview); root.addSubview(controls)
        showControlsButton.target = self; showControlsButton.action = #selector(toggleControls)
        showControlsButton.bezelStyle = .rounded
        showControlsButton.toolTip = "Restore the bottom controls (Command-Shift-H)."
        showControlsButton.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(showControlsButton)
        preview.translatesAutoresizingMaskIntoConstraints = false; controls.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: root.leadingAnchor), preview.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            preview.topAnchor.constraint(equalTo: root.topAnchor),
            controls.leadingAnchor.constraint(equalTo: root.leadingAnchor), controls.trailingAnchor.constraint(equalTo: root.trailingAnchor), controls.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            videoLabel.widthAnchor.constraint(equalTo: audioLabel.widthAnchor),
            audioPicker.widthAnchor.constraint(equalTo: videoPicker.widthAnchor),
            headerRow.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -28),
            audioRow.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -28),
            transportRow.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -28),
            meterRow.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -28),
            meters.heightAnchor.constraint(equalToConstant: 54),
            outputMeters.heightAnchor.constraint(equalToConstant: 54),
            footerRow.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -28),
            compressorRow.widthAnchor.constraint(lessThanOrEqualTo: controls.widthAnchor, constant: -28),
            saveStatus.widthAnchor.constraint(lessThanOrEqualTo: footerRow.widthAnchor, multiplier: 0.4),
            showControlsButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            showControlsButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16)
        ])
        previewToControls = preview.bottomAnchor.constraint(equalTo: controls.topAnchor)
        previewToBottom = preview.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        updateControlsVisibility()
        // AppKit saves frame changes and restores them safely for the current displays.
        if !window.setFrameUsingName("CaptureWindow") { window.center() }
        window.setFrameAutosaveName("CaptureWindow")
        window.makeKeyAndOrderFront(nil)
    }

    @objc func toggleControls() {
        controlsHidden.toggle()
        defaults.set(controlsHidden, forKey: "controlsHidden")
        updateControlsVisibility()
    }

    func updateControlsVisibility() {
        controls.isHidden = controlsHidden
        showControlsButton.isHidden = !controlsHidden
        controlsMenuItem.title = controlsHidden ? "Show Controls" : "Hide Controls"
        NSLayoutConstraint.deactivate([previewToControls, previewToBottom])
        NSLayoutConstraint.activate([controlsHidden ? previewToBottom! : previewToControls!])
        window.contentView?.layoutSubtreeIfNeeded()
        startGainReductionMeter()
        meterSink.setOutputMetering(metersEnabled && !controlsHidden)
        let visible = !controlsHidden
        let poll = visible && metersEnabled
        queue.async { [self] in
            meterDisplayVisible = visible
            if !poll { stopMeterPolling() }
            else if session.isRunning && session.outputs.contains(where: { $0 === meterOutput }) { startMeterPolling() }
        }
    }

    func startGainReductionMeter() {
        guard compressorEnabled, !controlsHidden else {
            gainReductionTimer?.invalidate()
            gainReductionTimer = nil
            return
        }
        guard gainReductionTimer == nil else { return }
        gainReductionTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, self.compressorEnabled, !self.controlsHidden, !self.gainReductionReadPending else { return }
            self.gainReductionReadPending = true
            self.meterSink.readGainReduction { [weak self] value in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.gainReductionReadPending = false
                    guard self.compressorEnabled, !self.controlsHidden else { return }
                    self.gainReductionMeter.update(value, enabled: true)
                }
            }
        }
        if let gainReductionTimer { RunLoop.main.add(gainReductionTimer, forMode: .common) }
    }

    func updateCompressorControls() {
        compressorToggle.state = compressorEnabled ? .on : .off
        if !compressorEnabled { gainReductionMeter.update(0, enabled: false) }
        startGainReductionMeter()
        for slider in [thresholdSlider, ratioSlider, makeupSlider] { slider.isEnabled = compressorEnabled }
        thresholdLabel.stringValue = String(format: "Threshold %.0f dB", compressorSettings.threshold)
        ratioLabel.stringValue = String(format: "Ratio %.1f:1", compressorSettings.ratio)
        makeupLabel.stringValue = String(format: "Makeup +%.0f dB", compressorSettings.makeup)
    }
    @objc func compressorToggled() {
        compressorEnabled = compressorToggle.state == .on
        defaults.set(compressorEnabled, forKey: "compressorEnabled")
        updateCompressorControls()
        startCapture()
    }
    @objc func compressorAdjusted() {
        compressorSettings = CompressorSettings(threshold: thresholdSlider.floatValue, ratio: ratioSlider.floatValue, makeup: makeupSlider.floatValue)
        defaults.set(compressorSettings.threshold, forKey: "compressorThreshold")
        defaults.set(compressorSettings.ratio, forKey: "compressorRatio")
        defaults.set(compressorSettings.makeup, forKey: "compressorMakeup")
        updateCompressorControls()
        updateVolume()
    }

    func applyAppearance() {
        switch defaults.string(forKey: "appearanceMode") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            // A standalone AppKit app can inherit Aqua even when macOS is Dark.
            // Resolve the global preference explicitly rather than inheriting it.
            let style = CFPreferencesCopyValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
            NSApp.appearance = NSAppearance(named: style?.caseInsensitiveCompare("Dark") == .orderedSame ? .darkAqua : .aqua)
        }
        meters.needsDisplay = true
        outputMeters.needsDisplay = true
    }

    @objc func systemAppearanceChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !["light", "dark"].contains(self.defaults.string(forKey: "appearanceMode") ?? "system") else { return }
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            self.applyAppearance()
        }
    }

    @objc func appearanceChanged() {
        defaults.set(appearancePicker.selectedItem?.representedObject as? String ?? "system", forKey: "appearanceMode")
        applyAppearance()
    }

    // Capture session and timer changes run on the serial capture queue.
    func startMeterPolling() {
        guard meterTimer == nil, meterDisplayVisible else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            guard self.meterUIReady.wait(timeout: .now()) == .success else { return }
            let channels = self.session.isRunning
                ? self.meterOutput.connection(with: .audio)?.audioChannels ?? [] : []
            let readings = channels.prefix(2).map { channel in
                StereoMeterView.Reading(average: channel.averagePowerLevel, peak: channel.peakHoldLevel)
            }
            self.meterSink.readOutputLevels { [weak self] processing, volume, processedLevels in
                let sourceLevels = processing ? processedLevels : readings.map { AudioLevel(average: $0.average, peak: $0.peak) }
                let output = sourceLevels.map { level -> StereoMeterView.Reading in
                    let adjusted = level.applying(volume: volume)
                    return StereoMeterView.Reading(average: adjusted.average, peak: adjusted.peak)
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    defer { self.meterUIReady.signal() }
                    guard self.metersEnabled, !self.controlsHidden else { return }
                    self.meters.update(readings)
                    self.outputMeters.update(output)
                }
            }
        }
        meterTimer = timer
        timer.resume()
    }

    func stopMeterPolling() {
        meterTimer?.cancel()
        meterTimer = nil
    }

    @objc func toggleMeters() {
        metersEnabled.toggle()
        defaults.set(metersEnabled, forKey: "metersEnabled")
        meterRow.isHidden = !metersEnabled
        meters.update([])
        outputMeters.update([])
        meterButton.title = metersEnabled ? "Hide Meters" : "Show Meters"
        meterSink.setOutputMetering(metersEnabled && !controlsHidden)
        let enabled = metersEnabled
        let processing = compressorEnabled
        let requestedFPS = selectedFPS
        queue.async { [self] in
            stopMeterPolling()
            session.beginConfiguration()
            if session.outputs.contains(where: { $0 === meterOutput }) { session.removeOutput(meterOutput) }
            if (enabled || processing) && session.outputs.contains(where: { $0 === audioPreview }) && session.canAddOutput(meterOutput) {
                session.addOutput(meterOutput)
            }
            var lockedVideo: AVCaptureDevice?
            if let device = session.inputs.compactMap({ ($0 as? AVCaptureDeviceInput)?.device }).first(where: { $0.hasMediaType(.video) }) {
                if (try? lockFastVideo(device, requestedFPS: requestedFPS)) != nil { lockedVideo = device }
            }
            session.commitConfiguration()
            lockedVideo?.unlockForConfiguration()
            if enabled && session.outputs.contains(where: { $0 === meterOutput }) { startMeterPolling() }
        }
    }

    func requestPermissions() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] videoAllowed in
            AVCaptureDevice.requestAccess(for: .audio) { audioAllowed in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.permissionGranted = videoAllowed
                    self.refreshDevices()
                    if !videoAllowed {
                        self.status.stringValue = "Camera access is required. Enable USB3 Viewer in System Settings → Privacy & Security → Camera, then relaunch."
                    } else {
                        self.startCapture()
                        if !audioAllowed { self.saveStatus.stringValue = "Enable Microphone access in System Settings for sound." }
                    }
                }
            }
        }
    }

    func devices(for media: AVMediaType) -> [AVCaptureDevice] {
        AVCaptureDevice.devices(for: media).sorted { $0.localizedName.localizedStandardCompare($1.localizedName) == .orderedAscending }
    }
    func refreshDevices() {
        let oldVideo = videoPicker.selectedItem?.representedObject as? String
        let oldAudio = audioPicker.selectedItem?.representedObject as? String
        videoDevices = devices(for: .video); audioDevices = devices(for: .audio)
        fill(videoPicker, devices: videoDevices, preferred: oldVideo ?? defaults.string(forKey: "videoID"), savedName: defaults.string(forKey: "videoName") ?? "USB3 Video")
        fill(audioPicker, devices: audioDevices, preferred: oldAudio ?? defaults.string(forKey: "audioID"), savedName: defaults.string(forKey: "audioName") ?? "USB3 Audio")
        let unavailableFPS = refreshFPSChoices()
        saveStatus.stringValue = defaults.string(forKey: "videoName").map { "Defaults: \($0) + \(defaults.string(forKey: "audioName") ?? "USB3 Audio")" } ?? "Choose inputs, then Save Defaults."
        if unavailableFPS { saveStatus.stringValue += " • Saved FPS unavailable; using Auto." }
    }
    func fill(_ picker: NSPopUpButton, devices: [AVCaptureDevice], preferred: String?, savedName: String) {
        picker.removeAllItems()
        for device in devices {
            picker.addItem(withTitle: device.localizedName)
            picker.lastItem?.representedObject = device.uniqueID
        }
        let selected = devices.first { $0.uniqueID == preferred } ?? devices.first { $0.localizedName.caseInsensitiveCompare(savedName) == .orderedSame }
            ?? (preferred == nil && savedName.hasPrefix("USB3") ? devices.first { $0.localizedName.lowercased().contains("usb3") } : nil)
        if let selected, let i = devices.firstIndex(where: { $0.uniqueID == selected.uniqueID }) { picker.selectItem(at: i) }
        else {
            picker.insertItem(withTitle: "Waiting for \(savedName)…", at: 0)
            picker.selectItem(at: 0)
        }
    }

    @discardableResult
    func refreshFPSChoices() -> Bool {
        fpsPicker.removeAllItems()
        fpsPicker.addItem(withTitle: "Auto (fastest)")
        selectedFPS = nil
        guard let id = videoPicker.selectedItem?.representedObject as? String,
              let device = videoDevices.first(where: { $0.uniqueID == id }) else {
            fpsPicker.isEnabled = false
            return false
        }
        let ranges = device.formats.flatMap { $0.videoSupportedFrameRateRanges }.map { ($0.minFrameRate, $0.maxFrameRate) }
        let rates = CaptureFPS.menuRates(ranges)
        for fps in rates {
            fpsPicker.addItem(withTitle: "\(CaptureFPS.label(fps)) fps")
            fpsPicker.lastItem?.representedObject = NSNumber(value: fps)
        }
        fpsPicker.isEnabled = !rates.isEmpty
        let saved = (defaults.dictionary(forKey: "preferredFrameRates")?[id] as? NSNumber)?.doubleValue
        if let saved, let index = rates.firstIndex(where: { abs($0 - saved) < 0.000001 }) {
            fpsPicker.selectItem(at: index + 1)
            selectedFPS = rates[index]
            return false
        }
        return saved != nil
    }

    @objc func fpsChanged() {
        selectedFPS = (fpsPicker.selectedItem?.representedObject as? NSNumber)?.doubleValue
        if let id = videoPicker.selectedItem?.representedObject as? String {
            var preferences = defaults.dictionary(forKey: "preferredFrameRates") ?? [:]
            if let selectedFPS { preferences[id] = selectedFPS } else { preferences.removeValue(forKey: id) }
            defaults.set(preferences, forKey: "preferredFrameRates")
        }
        saveStatus.stringValue = "Capture FPS saved: \(selectedFPS.map { CaptureFPS.label($0) + " fps" } ?? "Auto (fastest)")."
        runtimeFailure = false
        startCapture()
    }

    @objc func selectionChanged(_ sender: NSPopUpButton) {
        if sender === videoPicker { refreshFPSChoices() }
        saveStatus.stringValue = "Selection changed — click Save Defaults to remember it."
        runtimeFailure = false; startCapture()
    }
    @objc func saveDefaults() {
        if !window.styleMask.contains(.fullScreen) { window.saveFrame(usingName: "CaptureWindow") }
        guard let videoID = videoPicker.selectedItem?.representedObject as? String,
              let audioID = audioPicker.selectedItem?.representedObject as? String else {
            saveStatus.stringValue = "Window layout saved. Select connected video and audio devices to save their defaults."; return
        }
        defaults.set(videoID, forKey: "videoID"); defaults.set(audioID, forKey: "audioID")
        defaults.set(videoPicker.titleOfSelectedItem, forKey: "videoName"); defaults.set(audioPicker.titleOfSelectedItem, forKey: "audioName")
        saveStatus.stringValue = "Defaults saved — ready for the next launch."
    }

    // Keep the hardware lock through commit/start on macOS so .high cannot
    // immediately renegotiate the explicit format and frame duration.
    func lockFastVideo(_ device: AVCaptureDevice, requestedFPS: Double?) throws -> String? {
        var choices: [(AVCaptureDevice.Format, AVFrameRateRange, PreviewModeRank)] = []
        for format in device.formats {
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            let yuv = [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_422YpCbCr8, kCVPixelFormatType_422YpCbCr8_yuvs].contains(subtype)
            for range in format.videoSupportedFrameRateRanges where range.maxFrameRate.isFinite && range.maxFrameRate > 0 {
                choices.append((format, range, PreviewModeRank(fps: range.maxFrameRate, pixels: Int64(size.width) * Int64(size.height), nativeYUV: yuv, biPlanar: [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange].contains(subtype))))
            }
        }
        let supported = requestedFPS.map { fps in
            choices.filter { CaptureFPS.accepts(fps, minimum: $0.1.minFrameRate, maximum: $0.1.maxFrameRate) }
        } ?? choices
        // A disconnected/replaced device may no longer support a saved choice.
        let available = supported.isEmpty ? choices : supported
        // Avoid unnecessary 4K bandwidth and scaling for this live viewer.
        let hd = available.filter {
            let size = CMVideoFormatDescriptionGetDimensions($0.0.formatDescription)
            return size.width <= 1920 && size.height <= 1080
        }
        let pool = hd.isEmpty ? available : hd
        guard let best = pool.reduce(nil as (AVCaptureDevice.Format, AVFrameRateRange, PreviewModeRank)?, { current, candidate in
            guard let current else { return candidate }
            if requestedFPS != nil && !supported.isEmpty {
                let a = PreviewModeRank(fps: 0, pixels: candidate.2.pixels, nativeYUV: candidate.2.nativeYUV, biPlanar: candidate.2.biPlanar)
                let b = PreviewModeRank(fps: 0, pixels: current.2.pixels, nativeYUV: current.2.nativeYUV, biPlanar: current.2.biPlanar)
                return a.preferred(over: b) ? candidate : current
            }
            return candidate.2.preferred(over: current.2) ? candidate : current
        }) else { return nil }
        try device.lockForConfiguration()
        device.activeFormat = best.0
        // Preserve exact rational durations for discrete device rates.
        let actualFPS = !supported.isEmpty ? (requestedFPS ?? best.1.maxFrameRate) : best.1.maxFrameRate
        let duration = CaptureFPS.duration(actualFPS, in: best.1)
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
        let size = CMVideoFormatDescriptionGetDimensions(best.0.formatDescription)
        return "\(size.width)×\(size.height) @ \(CaptureFPS.label(actualFPS)) fps"
    }

    func startCapture() {
        guard permissionGranted else { return }
        if configuring { pendingConfiguration = true; return }
        let videoID = videoPicker.selectedItem?.representedObject as? String
        let audioID = audioPicker.selectedItem?.representedObject as? String
        let video = videoDevices.first { $0.uniqueID == videoID }
        let audio = audioDevices.first { $0.uniqueID == audioID }
        let playbackVolume = muted ? Float(0) : volume
        let includeMeters = metersEnabled
        let processing = compressorEnabled
        let settings = compressorSettings
        let requestedFPS = selectedFPS
        configuring = true
        status.stringValue = "Connecting to capture device…"
        queue.async { [self] in
            stopMeterPolling()
            session.stopRunning()
            meterSink.shutdown()
            meterSink.configure(enabled: processing, settings: settings, volume: playbackVolume)
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            for output in session.outputs { session.removeOutput(output) }
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            var messages: [String] = []
            var lockedVideo: AVCaptureDevice?
            var modeDescription = ""
            var videoConnected = false
            var audioConnected = false
            if let video {
                do {
                    let input = try AVCaptureDeviceInput(device: video)
                    if session.canAddInput(input) { session.addInput(input); videoConnected = true }
                    else { messages.append("Video input unavailable; close QuickTime’s capture window and click Re-connect.") }
                } catch { messages.append("Video: \(error.localizedDescription)") }
            } else { messages.append("Waiting for selected video device.") }
            if let audio, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                do {
                    let input = try AVCaptureDeviceInput(device: audio)
                    if session.canAddInput(input) {
                        session.addInput(input)
                        if includeMeters || processing {
                            if session.canAddOutput(meterOutput) { session.addOutput(meterOutput) }
                            else {
                                messages.append("Audio processing output unavailable.")
                                if processing { DispatchQueue.main.async { self.meterSink.onFailure?("The capture device cannot provide an audio processing output.") } }
                            }
                        }
                        if session.canAddOutput(audioPreview) {
                            session.addOutput(audioPreview); audioPreview.volume = processing ? 0 : playbackVolume; audioConnected = true
                        } else { messages.append("Audio playback unavailable.") }
                    } else { messages.append("Audio input unavailable; close other capture windows and click Re-connect.") }
                } catch { messages.append("Audio: \(error.localizedDescription)") }
            } else { messages.append("Waiting for selected audio device or Microphone permission.") }
            if statsSink != nil && session.canAddOutput(statsOutput) { session.addOutput(statsOutput) }
            if videoConnected, let video {
                do {
                    if let mode = try lockFastVideo(video, requestedFPS: requestedFPS) { lockedVideo = video; modeDescription = mode }
                } catch { messages.append("Fast capture mode unavailable: \(error.localizedDescription)") }
            }
            session.commitConfiguration()
            if videoConnected { session.startRunning() }
            lockedVideo?.unlockForConfiguration()
            if includeMeters && session.outputs.contains(where: { $0 === meterOutput }) { startMeterPolling() }
            let running = session.isRunning
            let message = messages.isEmpty ? "Live • \(video?.localizedName ?? "") + \(audio?.localizedName ?? "") • \(modeDescription) • Audio to system output" : messages.joined(separator: " ")
            DispatchQueue.main.async { [self] in
                currentVideoID = videoConnected && running ? videoID : nil
                currentAudioID = audioConnected && running ? audioID : nil
                configuring = false
                if pendingConfiguration { pendingConfiguration = false; startCapture(); return }
                status.stringValue = !running && videoConnected ? "Unable to start. Close QuickTime’s capture window if needed, then click Re-connect." : message
            }
        }
    }
    @objc func retry() { runtimeFailure = false; refreshDevices(); startCapture() }
    @objc func toggleMute() {
        muted.toggle(); defaults.set(muted, forKey: "muted"); muteButton.title = muted ? "Unmute" : "Mute"; updateVolume()
    }
    @objc func volumeChanged(_ sender: NSSlider) { volume = sender.floatValue; defaults.set(volume, forKey: "volume"); updateVolume() }
    func updateVolume() {
        let v: Float = muted ? 0 : volume
        let enabled = compressorEnabled
        let settings = compressorSettings
        queue.async {
            self.audioPreview.volume = enabled ? 0 : v
            self.meterSink.configure(enabled: enabled, settings: settings, volume: v)
        }
    }
    @objc func fullScreen() { window.toggleFullScreen(nil) }
    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "USB3 Viewer", .applicationVersion: "1.9.5", .credits: NSAttributedString(string: "Live capture preview with saved video and audio defaults.\nNo recording or files created.")])
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { DistributedNotificationCenter.default().removeObserver(self); retryTimer?.invalidate(); gainReductionTimer?.invalidate(); queue.sync { stopMeterPolling(); session.stopRunning(); meterSink.shutdown() }; if let captureActivity { ProcessInfo.processInfo.endActivity(captureActivity) } }
}

if CommandLine.arguments.contains("--test-compressor") {
    testAudioCompressor()
} else if CommandLine.arguments.contains("--test-fps-policy") {
    precondition(CaptureFPS.menuRates([(30.00003, 30.00003), (60.00024, 60.00024)]) == [60.00024, 30.00003])
    precondition(CaptureFPS.menuRates([(15, 60)]).contains(29.97))
    precondition(!CaptureFPS.menuRates([(15, 30)]).contains(60))
    precondition(!CaptureFPS.accepts(60, minimum: 30, maximum: 30))
    precondition(!CaptureFPS.accepts(.nan, minimum: 15, maximum: 60))
    precondition(CaptureFPS.label(60.00024) == "60")
    precondition(CaptureFPS.label(59.94) == "59.94")
    precondition(CaptureFPS.menuRates([(15, 60.00024)]).filter { CaptureFPS.label($0) == "60" }.count == 1)
    precondition(CaptureFPS.menuRates([(.nan, 60), (-1, 30), (60, 30)]).isEmpty)
    print("Passed 9 FPS policy checks: discrete/continuous rates, unsupported rates, exact labels, and invalid ranges.")
} else if CommandLine.arguments.contains("--test-preview-policy") {
    let hd60 = PreviewModeRank(fps: 60.00024, pixels: 1920 * 1080, nativeYUV: true)
    precondition(hd60.preferred(over: PreviewModeRank(fps: 30, pixels: 3840 * 2160, nativeYUV: true)))
    precondition(hd60.preferred(over: PreviewModeRank(fps: 60, pixels: 1920 * 1080, nativeYUV: false)))
    precondition(hd60.preferred(over: PreviewModeRank(fps: 60, pixels: 1280 * 720, nativeYUV: true)))
    precondition(PreviewModeRank(fps: 120, pixels: 1280 * 720, nativeYUV: true).preferred(over: hd60))
    print("Passed 4 preview policy checks: frame rate, native format, resolution, and high-frame-rate preference.")
} else if CommandLine.arguments.contains("--test-meters") {
    let samples: [(Float, CGFloat)] = [(-160, 0), (-60, 0), (-30, 0.5), (0, 1), (6, 1), (.nan, 0), (-.infinity, 0)]
    for (input, expected) in samples {
        precondition(StereoMeterView.Reading.position(input) == expected, "Incorrect dBFS meter position")
    }
    print("Passed 7 meter scale checks (silence, midpoint, full scale, overload, and invalid input).")
} else if CommandLine.arguments.contains("--diagnose") {
    for media in [AVMediaType.video, .audio] {
        print("\(media.rawValue) permission: \(AVCaptureDevice.authorizationStatus(for: media).rawValue)")
        for device in AVCaptureDevice.devices(for: media) { print("\(media.rawValue): \(device.localizedName) [\(device.uniqueID)]") }
    }
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
