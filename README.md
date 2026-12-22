<p align="center"><img src="Assets/USB3Viewer.png" width="180" alt="USB3 Viewer icon"></p>

# USB3 Viewer

A lightweight native macOS app for watching a live USB capture feed without selecting the video and audio inputs every time you open it.

Select your devices once, click **Save Defaults**, and launch directly into the same setup next time. Built with Swift, AppKit, and AVFoundation.

## Features

- Direct native video preview and audio monitoring through the Mac’s system audio output.
- FPS selector with device-supported choices and a saved preference per video device. Auto selects the fastest suitable mode.
- Explicit fast capture mode: highest supported frame rate within 1080p, preferring native YUV formats. The tested USB3 card runs at 1080p60.
- Saved video and audio input selections, including USB3 Video and USB3 Digital Audio capture devices.
- Automatic USB3 input selection on first launch when available.
- Side-by-side input and output stereo meters with dBFS readings, colored level bars, and held peak markers.
- Volume and mute controls that persist between launches.
- Optional stereo-linked audio compressor with saved threshold, ratio, and makeup-gain controls.
- Full-screen viewing and a Re-connect button for reconnecting.
- Window size and position are saved automatically and restored on launch. Save Defaults also saves the current window layout.
- Hide Meters / Show Meters button; hiding meters stops their processing and remembers your preference.
- Waits for a saved device instead of silently switching to a different camera or microphone.
- No media recording, uploads, analytics, or network service required.

## Download and run

Download **USB3-Viewer-v1.9.5-macOS-arm64.zip** from [Releases](https://github.com/ryogatwo/usb3-viewer/releases/latest), unzip it, and move **USB3 Viewer.app** to Applications or another folder of your choice.

**Requirements:** an Apple Silicon Mac running macOS 13 or later, and a capture device exposed to macOS as a video and/or audio input. Tested with an UltraSemi USB3 Video capture device on macOS 15.7.2.

Official releases from version 1.4.1 use Developer ID signing, the hardened runtime, and Apple notarization. The notarization ticket is stapled to the app.

1. Launch **USB3 Viewer** and allow Camera and Microphone access when prompted.
2. Choose the desired **Video** and **Audio** inputs.
3. Click **Save Defaults** to use both selections on future launches.

Choose **FPS** to apply a supported capture rate immediately; this choice is saved automatically for that video device. **Auto (fastest)** keeps the low-latency automatic mode. The tested card offers 10, 20, 30, 50, and 60 fps. For devices with continuous rate ranges, the selector offers standard rates inside those ranges plus their endpoints. If a saved rate is unavailable, the app uses Auto and shows a notice.

The capture feed starts automatically. Audio plays through your current macOS output device. If QuickTime or another app holds the capture device and the feed fails, close its capture window, then click **Re-connect**.

The compact bottom panel groups video, FPS, appearance, audio, playback, and compressor controls above side-by-side stereo meters. INPUT shows levels before processing; OUTPUT shows levels after compression, makeup gain, viewer volume, and mute, before macOS system volume. Both use a −60 to 0 dBFS scale. With compression bypassed, output readings are derived from input levels and viewer volume. Yellow starts at −12 dBFS and red at −3 dBFS. A white marker shows the held peak. A missing channel displays a dash, so mono devices do not appear to supply stereo.

Choose **Appearance → Light, Dark, or Match Mac** in the controls below the video. Match Mac follows macOS appearance changes automatically. Your choice is saved immediately and restored on launch.

## Audio compressor

Check **Compressor** to reduce loud playback peaks. Its controls apply immediately:

- **Threshold:** −36 to 0 dB; levels above the threshold receive compression.
- **Ratio:** 1:1 to 10:1; higher values compress loud signals more strongly.
- **Makeup:** 0 to +12 dB; raises playback level after compression.

A compact **GR** meter on the same row shows the compressor’s actual gain reduction before makeup gain. Its bar spans 0–36 dB; the numeric reading shows the reduction in dB. It reads Off when compression is bypassed and pauses updates when the bottom panel is hidden.

The initial settings are −18 dB threshold, 4:1 ratio, and 0 dB makeup, with compression off. On/off and adjustment settings are saved automatically. Left and right channels share gain reduction to preserve the stereo image. Attack is 5 ms, release is 100 ms, and the soft knee is 6 dB. Processed output is capped below full scale. INPUT continues to show the original signal; OUTPUT shows processed playback levels.

Off uses the existing direct macOS audio preview path. On routes captured PCM through a software compressor and AVAudioEngine, with a short bounded playback queue; it can add audio latency and CPU use. The queue is limited to about 40 ms or two capture packets, whichever is larger, to avoid an accumulating backlog. Volume and mute apply to both paths. If the processing engine cannot start or the capture format is unsupported, the app switches compression off and returns to original audio.

Click **Hide Controls** to hide the entire bottom panel and give the space to the video. Restore it with the **Show Controls** button over the video, **View → Show Controls**, or **Command-Shift-H**. The panel visibility is remembered between launches. Hiding the panel pauses meter UI updates while capture, audio, and compression continue.

## Controls

| Action | Shortcut |
| --- | --- |
| Show / hide bottom controls | Command-Shift-H |
| Full screen | Control-Command-F |
| Mute / unmute | Command-M |
| Re-connect capture | Command-R |
| Quit | Command-Q |

## Build from source

Install Xcode or its command line tools, then run:

```sh
git clone https://github.com/ryogatwo/usb3-viewer.git
cd usb3-viewer
./build.sh
open "USB3 Viewer.app"
```

The build script compiles the Apple Silicon executable, packages all macOS icon sizes, and signs the app locally. No third-party packages or API keys are required.

- `Sources/main.swift` — app UI and capture session.
- `Sources/AudioCompressor.swift` — stereo-linked compressor and bounded audio playback path.
- `build.sh` — app bundle builder.
- `build-icon.sh` — PNG-to-ICNS packaging.
- `Assets/` — icon artwork and its generation prompt. Artwork was created with OpenAI’s image generator.

## Privacy and limitations

Camera permission is used for the selected video input. Microphone permission is used for the selected audio input. Device preferences are stored locally with macOS UserDefaults; they are not included in this repository or the app download. The app previews media and does not save audio or video files.

Latency depends on the capture hardware and signal format. This is a live capture viewer; it does not include QuickTime’s recording, editing, or media-file playback features.

## Capture performance

Version 1.3 selects an explicit native format and its exact fastest supported frame duration instead of relying on the general-purpose high-quality preset. The selection favors frame rate within resolutions up to 1920×1080, then native YUV and resolution; if a device has no such modes, it uses its available modes. Video continues directly through AVFoundation’s preview layer without an app-maintained video frame queue. Capture configuration uses a user-initiated queue, live viewing prevents App Nap, and pending meter UI updates are bounded to one. Unrelated capture-device connections no longer restart the current feed.

On the tested UltraSemi USB3 Video card, a diagnostic capture measured **1920×1080 at 20 fps before** and **60 fps after**, with zero dropped frames in each 181-frame sample after warm-up. This measures frames delivered to the app, not full HDMI-to-display latency. Frame intervals improved from 50 ms to about 16.7 ms; source cadence, USB buffering, macOS audio monitoring, and display scan-out still contribute delay. Higher frame rates can use more CPU and USB bandwidth.

For developer verification, launch the executable with `--capture-stats /absolute/path/stats.json` to sample frame delivery. This temporarily adds a diagnostic video output; it is absent during normal launches. `--test-preview-policy` and `--test-meters` run the small policy checks without opening the viewer.

## Signing and notarization

Local development builds use an ad-hoc signature by default. To make a distribution build with an installed Developer ID Application certificate:

```sh
SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
NOTARY_PROFILE="your-existing-keychain-profile" ./notarize.sh "$PWD/USB3 Viewer.app"
```

The signing step enables the hardened runtime and grants only the camera and audio-input entitlements needed by the capture viewer. The notarization script uses credentials stored in macOS Keychain, waits for Apple acceptance, staples the ticket, validates the signature and Gatekeeper assessment, and creates the final ZIP and SHA-256 checksum in `dist/`. Certificates, private keys, and notarization credentials are not stored in this repository.

Apple’s [notarization workflow](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) describes the signing and submission requirements.

`--test-compressor` checks compression ratio, threshold, stereo balance, attack/release, silence, invalid samples, and the output ceiling, and output metering including volume and mute without opening the viewer. The optional `--compressor-stats /absolute/path/report.json` records a one-time processing status report during live validation; it does not record audio.
