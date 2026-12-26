import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import MediaPlayer
import Observation
import VideoToolbox

/// Manages AVFoundation playback, VideoToolbox hardware-decode telemetry,
/// zero-copy `AVPlayerItemVideoOutput` delivery to Metal, and macOS Now Playing controls.
@Observable
@MainActor
final class AppleSiliconPlayerEngine {
    let player = AVPlayer()

    var currentItem: MediathekItem?
    var currentQuality: VideoQuality = .hd
    var isPlaying: Bool = false
    var isBuffering: Bool = false
    var isMuted: Bool = false
    var volume: Float = 1.0
    var currentTime: Double = 0
    var duration: Double = 0
    var errorMessage: String?
    var telemetry = PlaybackTelemetry()

    private(set) var videoOutput: AVPlayerItemVideoOutput?
    private weak var renderer: MetalVideoRenderer?

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var accessLogObserver: NSObjectProtocol?
    private var metadataTask: Task<Void, Never>?

    init() {
        player.allowsExternalPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true
        setupObservers()
        setupRemoteCommands()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        if let accessLogObserver {
            NotificationCenter.default.removeObserver(accessLogObserver)
        }
    }

    func attach(renderer: MetalVideoRenderer) {
        self.renderer = renderer
        renderer.attach(videoOutput: videoOutput)
        renderer.onTelemetryUpdate = { [weak self] width, height, fps in
            Task { @MainActor in
                guard let self else { return }
                self.telemetry.width = width
                self.telemetry.height = height
                self.telemetry.renderedFPS = fps
            }
        }
    }

    func onAdjustmentsChanged(_ adjustments: VideoAdjustments) {
        renderer?.update(adjustments: adjustments)
    }

    func load(item: MediathekItem, url: URL, quality: VideoQuality, startTime: Double = 0) {
        metadataTask?.cancel()
        errorMessage = nil
        currentItem = item
        currentQuality = quality
        duration = item.duration
        currentTime = startTime
        isBuffering = true
        telemetry = PlaybackTelemetry()

        let asset = AVURLAsset(url: url, options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: false
        ])
        let playerItem = AVPlayerItem(asset: asset)

        // Zero-copy IOSurface-backed NV12 pixel buffers for Apple Silicon Metal.
        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: outputSettings)
        output.suppressesPlayerRendering = true
        playerItem.add(output)
        self.videoOutput = output
        self.renderer?.attach(videoOutput: output)

        observeItemStatus(playerItem)
        player.replaceCurrentItem(with: playerItem)
        player.volume = isMuted ? 0 : volume

        if startTime > 0 {
            let target = CMTime(seconds: startTime, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        player.play()
        updateNowPlayingInfo()

        metadataTask = Task {
            await inspectVideoTrack(asset: asset)
        }
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        updateNowPlayingInfo()
    }

    func seek(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            player.isMuted = false
        }
        player.volume = clamped
    }

    func adjustVolume(by delta: Float) {
        setVolume(volume + delta)
    }

    private func setupObservers() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            let seconds = time.seconds
            if seconds.isFinite {
                self.currentTime = seconds
            }
            if let itemDuration = self.player.currentItem?.duration.seconds,
               itemDuration.isFinite && itemDuration > 0 {
                self.duration = itemDuration
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                switch player.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.updateNowPlayingInfo()
            }
        }

        accessLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewAccessLogEntry,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let item = note.object as? AVPlayerItem,
                  let event = item.accessLog()?.events.last else { return }
            Task { @MainActor in
                if event.indicatedBitrate > 0 {
                    self.telemetry.bitrateMbps = event.indicatedBitrate / 1_000_000.0
                }
            }
        }
    }

    private func observeItemStatus(_ item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                if item.status == .failed {
                    self.errorMessage = item.error?.localizedDescription ?? "Playback failed."
                    self.isBuffering = false
                    self.isPlaying = false
                }
            }
        }
    }

    private func inspectVideoTrack(asset: AVURLAsset) async {
        do {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { return }

            let descriptions = try await track.load(.formatDescriptions)
            let fps = try await track.load(.nominalFrameRate)
            let naturalSize = try await track.load(.naturalSize)

            guard let formatDesc = descriptions.first else { return }
            let subType = CMFormatDescriptionGetMediaSubType(formatDesc)
            let fourCC = Self.fourCCString(subType)
            let hwSupported = VTIsHardwareDecodeSupported(subType)

            await MainActor.run {
                self.telemetry.fourCC = fourCC
                self.telemetry.codecName = Self.humanReadableCodec(subType)
                self.telemetry.nominalFPS = fps
                self.telemetry.isHardwareDecoded = hwSupported
                if self.telemetry.width == 0 {
                    self.telemetry.width = Int(naturalSize.width)
                    self.telemetry.height = Int(naturalSize.height)
                }
            }
        } catch {
            // Non-fatal: HLS streams occasionally defer format descriptions until buffering finishes.
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(by: 10) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(by: -10) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let item = currentItem else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.channel,
            MPMediaItemPropertyAlbumTitle: item.topic,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(bytes: bytes, encoding: .macOSRoman) ?? "????"
    }

    private static func humanReadableCodec(_ code: FourCharCode) -> String {
        switch code {
        case kCMVideoCodecType_H264: return "H.264 / AVC"
        case kCMVideoCodecType_HEVC: return "HEVC / H.265"
        case kCMVideoCodecType_VP9: return "VP9"
        case kCMVideoCodecType_AV1: return "AV1"
        case kCMVideoCodecType_AppleProRes422: return "ProRes 422"
        default: return fourCCString(code)
        }
    }
}
