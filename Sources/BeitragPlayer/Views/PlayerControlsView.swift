import SwiftUI
import AppKit

struct PlayerControlsView: View {
    @Environment(AppState.self) private var appState
    let item: MediathekItem

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0

    private var engine: AppleSiliconPlayerEngine { appState.playerEngine }

    var body: some View {
        VStack(spacing: 10) {
            // Scrub bar
            HStack(spacing: 10) {
                Text(formatTime(isScrubbing ? scrubTime : engine.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)

                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubTime : engine.currentTime },
                        set: { newValue in
                            scrubTime = newValue
                        }
                    ),
                    in: 0...max(1, engine.duration),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            engine.seek(to: scrubTime)
                        }
                    }
                )
                .controlSize(.small)

                Text(formatTime(engine.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .leading)
            }

            HStack(spacing: 14) {
                // Playback controls
                Button {
                    engine.seek(by: -10)
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .help("Back 10s (←)")

                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                }
                .buttonStyle(.plain)
                .help("Play / Pause (Space)")

                Button {
                    engine.seek(by: 10)
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .help("Forward 10s (→)")

                Divider()
                    .frame(height: 18)

                // Volume
                Button {
                    engine.toggleMute()
                } label: {
                    Image(systemName: engine.isMuted || engine.volume < 0.01
                          ? "speaker.slash.fill"
                          : "speaker.wave.2.fill")
                        .frame(width: 18)
                }
                .buttonStyle(.plain)
                .help("Mute (M)")

                Slider(
                    value: Binding(
                        get: { Double(engine.isMuted ? 0 : engine.volume) },
                        set: { engine.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
                .frame(width: 84)
                .controlSize(.small)

                Spacer()

                // Quality switcher
                let qualities = item.availableQualities()
                if qualities.count > 1 {
                    Menu {
                        ForEach(qualities) { quality in
                            Button {
                                appState.switchQuality(to: quality)
                            } label: {
                                HStack {
                                    Text(quality.rawValue)
                                    if appState.preferredQuality == quality {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Text(engine.currentQuality.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Button {
                    appState.toggleFavorite(item)
                } label: {
                    Image(systemName: appState.isFavorite(item) ? "star.fill" : "star")
                        .foregroundStyle(appState.isFavorite(item) ? .yellow : .primary)
                }
                .buttonStyle(.plain)
                .help("Toggle Favorite")

                Button {
                    copyStreamURL(item)
                } label: {
                    Image(systemName: "link")
                }
                .buttonStyle(.plain)
                .help("Copy Direct Stream URL")

                if let webURL = item.websiteURL {
                    Link(destination: webURL) {
                        Image(systemName: "safari")
                    }
                    .buttonStyle(.plain)
                    .help("Open Broadcaster Page")
                }

                Button {
                    appState.showAdjustments.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(appState.showAdjustments ? .accentColor : .primary)
                }
                .buttonStyle(.plain)
                .help("Metal Video Adjustments (⌘E)")
                .popover(isPresented: Bindable(appState).showAdjustments, arrowEdge: .top) {
                    VideoAdjustmentsView()
                        .environment(appState)
                }

                Button {
                    appState.showHardwareHUD.toggle()
                } label: {
                    Image(systemName: "cpu")
                        .foregroundStyle(appState.showHardwareHUD ? .accentColor : .primary)
                }
                .buttonStyle(.plain)
                .help("Toggle Apple Silicon HUD (⌘I)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
    }

    private func copyStreamURL(_ item: MediathekItem) {
        guard let url = item.bestStreamURL(preferred: engine.currentQuality) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}

struct HardwareHUDView: View {
    let capabilities: HardwareCapabilities
    let telemetry: PlaybackTelemetry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "cpu.fill")
                    .foregroundStyle(.green)
                Text(capabilities.chipName)
                    .font(.caption.weight(.semibold))
            }

            Divider().opacity(0.3)

            row("Decode", telemetry.isHardwareDecoded ? "VideoToolbox HW" : "Software / Pending")
            row("Render", telemetry.isZeroCopyMetal ? "Metal Zero-Copy (NV12)" : "Metal")
            row("Codec", telemetry.codecName == "—" ? "Probing…" : "\(telemetry.codecName) (\(telemetry.fourCC))")
            row("Output", "\(telemetry.resolutionLabel) · \(String(format: "%.1f", telemetry.renderedFPS)) fps")
            if telemetry.bitrateMbps > 0 {
                row("Bitrate", String(format: "%.2f Mbps", telemetry.bitrateMbps))
            }
        }
        .font(.caption2.monospaced())
        .padding(10)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.15), lineWidth: 1)
        )
        .foregroundStyle(.white.opacity(0.92))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 52, alignment: .leading)
            Text(value)
                .lineLimit(1)
        }
    }
}

struct VideoAdjustmentsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Metal Shader Pipeline", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button("Reset") {
                    appState.resetAdjustments()
                }
                .disabled(appState.adjustments.isDefault)
            }

            sliderRow(
                title: "Sharpness",
                value: Binding(
                    get: { Double(appState.adjustments.sharpness) },
                    set: {
                        var adj = appState.adjustments
                        adj.sharpness = Float($0)
                        appState.updateAdjustments(adj)
                    }
                ),
                range: 0...1.0
            )
            sliderRow(
                title: "Brightness",
                value: Binding(
                    get: { Double(appState.adjustments.brightness) },
                    set: {
                        var adj = appState.adjustments
                        adj.brightness = Float($0)
                        appState.updateAdjustments(adj)
                    }
                ),
                range: -0.25...0.25
            )
            sliderRow(
                title: "Contrast",
                value: Binding(
                    get: { Double(appState.adjustments.contrast) },
                    set: {
                        var adj = appState.adjustments
                        adj.contrast = Float($0)
                        appState.updateAdjustments(adj)
                    }
                ),
                range: 0.75...1.35
            )
            sliderRow(
                title: "Saturation",
                value: Binding(
                    get: { Double(appState.adjustments.saturation) },
                    set: {
                        var adj = appState.adjustments
                        adj.saturation = Float($0)
                        appState.updateAdjustments(adj)
                    }
                ),
                range: 0.0...1.8
            )
        }
        .padding(16)
        .frame(width: 280)
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}
