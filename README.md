# BeitragPlayer

A native macOS (Apple Silicon / M-series) video player for German public-service broadcasting funded by the **Rundfunkbeitrag** — ARD (Das Erste), ZDF, ZDFneo, ZDFinfo, ARTE (DE), 3sat, phoenix, KiKA, BR, hr, MDR, NDR, rbb, SR, SWR, WDR, tagesschau24, ONE, ARD-alpha, and Deutsche Welle — powered by the public [MediathekViewWeb API](https://mediathekviewweb.de/).

## Apple M-Series Native Pipeline

Instead of wrapping a browser or generic `VideoPlayer`, `BeitragPlayer` connects Apple's media stack end-to-end in unified memory:

- **AVFoundation** (`AVPlayer`, `AVURLAsset`, `AVPlayerItemVideoOutput`) loads HD/SD/Low streams (MP4/HLS) with `kCVPixelBufferMetalCompatibilityKey` and `kCVPixelBufferIOSurfacePropertiesKey`.
- **VideoToolbox** (`VTIsHardwareDecodeSupported`, `CMFormatDescriptionGetMediaSubType`) probes the M1/M2/M3/M4 Media Engine for H.264, HEVC, ProRes 422, VP9, and AV1 hardware decoding and reports live codec/acceleration status in the HUD.
- **Metal** (`MTKView`, `CVMetalTextureCache`, `Shaders.metal`) binds NV12 luma (`r8Unorm`) and chroma (`rg8Unorm`) planes directly from the `CVPixelBuffer` with **zero CPU copies**, running a custom BT.709 YCbCr → RGB fragment shader with real-time luminance sharpening, brightness, contrast, and saturation controls.
- **MediaPlayer** (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`) integrates macOS media keys and Control Center Now Playing metadata.

## Requirements

- Mac with Apple Silicon (M1 / M2 / M3 / M4 or newer)
- macOS 14.0 (Sonoma) or later
- Xcode 15+ or Swift 5.10+ command-line tools

## Build & Run (on macOS)

Run directly with Swift Package Manager:

```bash
cd BeitragPlayer
swift run
```

Or build and package a standalone `.app` bundle:

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/BeitragPlayer.app
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Space` | Play / Pause |
| `←` / `→` | Skip backward / forward 10 seconds |
| `↑` / `↓` | Volume up / down |
| `M` | Mute / Unmute |
| `Double-click video` | Toggle fullscreen |
| `⌘I` | Toggle Apple Silicon Hardware HUD |
| `⌘E` | Toggle Metal Shader Adjustments |

## Project Layout

```text
BeitragPlayer/
├── Package.swift
├── scripts/
│   └── build-app.sh
└── Sources/BeitragPlayer/
    ├── App/
    │   ├── BeitragPlayerApp.swift
    │   └── AppState.swift
    ├── Models/
    │   ├── Broadcaster.swift
    │   └── MediathekItem.swift
    ├── Services/
    │   └── MediathekAPIClient.swift
    ├── Playback/
    │   └── AppleSiliconPlayerEngine.swift
    ├── Rendering/
    │   ├── HardwareCapabilities.swift
    │   ├── MetalVideoRenderer.swift
    │   └── Shaders.metal
    └── Views/
        ├── ContentView.swift
        ├── MetalVideoView.swift
        └── PlayerControlsView.swift
```

## Notes

- Geo-blocked broadcasts (some sports/licensed films outside Germany) are enforced by the broadcasters' CDNs.
- Some live streams or specific broadcast formats from `mediathekviewweb.de` may defer track format descriptions until buffering completes.
- This project was scaffolded on a Linux environment without Xcode/macOS SDK, so compilation and runtime testing must be performed on an Apple Silicon Mac.
