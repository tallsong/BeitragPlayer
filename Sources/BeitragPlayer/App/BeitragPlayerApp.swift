import SwiftUI
import AppKit

@main
struct BeitragPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("BeitragPlayer") {
            ContentView()
                .environment(appState)
                .frame(minWidth: 1020, minHeight: 640)
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Playback") {
                Button(appState.playerEngine.isPlaying ? "Pause" : "Play") {
                    appState.playerEngine.togglePlayPause()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Skip Backward 10s") {
                    appState.playerEngine.seek(by: -10)
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Skip Forward 10s") {
                    appState.playerEngine.seek(by: 10)
                }
                .keyboardShortcut(.rightArrow, modifiers: [])

                Divider()

                Button(appState.playerEngine.isMuted ? "Unmute" : "Mute") {
                    appState.playerEngine.toggleMute()
                }
                .keyboardShortcut("m", modifiers: [])

                Button("Volume Up") {
                    appState.playerEngine.adjustVolume(by: 0.1)
                }
                .keyboardShortcut(.upArrow, modifiers: [])

                Button("Volume Down") {
                    appState.playerEngine.adjustVolume(by: -0.1)
                }
                .keyboardShortcut(.downArrow, modifiers: [])

                Divider()

                Toggle("Show Hardware HUD", isOn: Bindable(appState).showHardwareHUD)
                    .keyboardShortcut("i", modifiers: [.command])

                Toggle("Show Video Adjustments", isOn: Bindable(appState).showAdjustments)
                    .keyboardShortcut("e", modifiers: [.command])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
