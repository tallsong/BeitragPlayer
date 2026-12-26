import SwiftUI
import MetalKit

/// SwiftUI bridge hosting a zero-copy `MTKView` driven by `MetalVideoRenderer`.
struct MetalVideoView: NSViewRepresentable {
    let engine: AppleSiliconPlayerEngine

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MTKView {
        let mtkView = MTKView(frame: .zero)
        mtkView.wantsLayer = true
        mtkView.layer?.backgroundColor = NSColor.black.cgColor
        mtkView.layer?.isOpaque = true

        if let renderer = MetalVideoRenderer(metalView: mtkView) {
            context.coordinator.renderer = renderer
            engine.attach(renderer: renderer)
        }
        return mtkView
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        if let renderer = context.coordinator.renderer {
            renderer.attach(videoOutput: engine.videoOutput)
        }
    }

    final class Coordinator {
        var renderer: MetalVideoRenderer?
    }
}
