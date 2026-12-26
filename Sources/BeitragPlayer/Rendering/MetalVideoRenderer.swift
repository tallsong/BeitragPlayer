import Foundation
import AVFoundation
import CoreVideo
import Metal
import MetalKit
import simd

/// GPU uniforms layout matching `ColorUniforms` in `Shaders.metal`.
struct ColorUniforms {
    var colorMatrix: simd_float3x3
    var yOffset: simd_float3
    var brightness: Float
    var contrast: Float
    var saturation: Float
    var sharpness: Float
    var texelSize: simd_float2
    var quadScale: simd_float2
}

/// Zero-copy Metal renderer consuming IOSurface-backed `CVPixelBuffer` frames
/// directly from Apple Silicon's hardware VideoToolbox decoder via `AVPlayerItemVideoOutput`.
final class MetalVideoRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?

    private weak var videoOutput: AVPlayerItemVideoOutput?
    private var lastPixelBuffer: CVPixelBuffer?

    private var adjustments = VideoAdjustments()
    private let stateLock = NSLock()

    // FPS tracking for hardware HUD.
    private var frameCount = 0
    private var lastFPSTimestamp = CACurrentMediaTime()
    var onTelemetryUpdate: ((_ width: Int, _ height: Int, _ fps: Double) -> Void)?

    // BT.709 video-range matrix (standard for German HD public broadcasts).
    private static let bt709VideoMatrix = simd_float3x3(columns: (
        simd_float3(1.16438356,  1.16438356, 1.16438356),
        simd_float3(0.0,        -0.21324861, 2.11240179),
        simd_float3(1.79274107, -0.53290933, 0.0)
    ))
    private static let videoRangeOffset = simd_float3(-16.0 / 255.0, -128.0 / 255.0, -128.0 / 255.0)

    // BT.709 full-range matrix fallback.
    private static let bt709FullMatrix = simd_float3x3(columns: (
        simd_float3(1.0,  1.0,        1.0),
        simd_float3(0.0, -0.18732427, 1.8556),
        simd_float3(1.5748, -0.46812427, 0.0)
    ))
    private static let fullRangeOffset = simd_float3(0.0, -128.0 / 255.0, -128.0 / 255.0)

    init?(metalView: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
        super.init()

        metalView.device = device
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.framebufferOnly = true
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        metalView.preferredFramesPerSecond = 60
        metalView.enableSetNeedsDisplay = false
        metalView.isPaused = false
        metalView.delegate = self

        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        if status == kCVReturnSuccess {
            self.textureCache = cache
        }

        self.pipelineState = Self.buildPipeline(device: device, pixelFormat: metalView.colorPixelFormat)
    }

    func attach(videoOutput: AVPlayerItemVideoOutput?) {
        stateLock.lock()
        self.videoOutput = videoOutput
        self.lastPixelBuffer = nil
        stateLock.unlock()
    }

    func update(adjustments: VideoAdjustments) {
        stateLock.lock()
        self.adjustments = adjustments
        stateLock.unlock()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Aspect ratio scaling is recomputed dynamically per frame from drawableSize.
    }

    func draw(in view: MTKView) {
        guard let pipelineState,
              let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        stateLock.lock()
        let output = videoOutput
        let currentAdjustments = adjustments
        var pixelBuffer = lastPixelBuffer
        stateLock.unlock()

        if let output {
            let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
            if itemTime.isValid && output.hasNewPixelBuffer(forItemTime: itemTime),
               let nextBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                pixelBuffer = nextBuffer
                stateLock.lock()
                lastPixelBuffer = nextBuffer
                stateLock.unlock()
                recordFrame(width: CVPixelBufferGetWidth(nextBuffer), height: CVPixelBufferGetHeight(nextBuffer))
            }
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        if let pixelBuffer, let textureCache,
           let (lumaCV, chromaCV) = makeNV12Textures(from: pixelBuffer, cache: textureCache),
           let lumaTex = CVMetalTextureGetTexture(lumaCV),
           let chromaTex = CVMetalTextureGetTexture(chromaCV) {

            let width = CVPixelBufferGetWidth(pixelBuffer)
            let height = CVPixelBufferGetHeight(pixelBuffer)
            let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
            let isFullRange = (format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)

            let quadScale = aspectFitScale(
                videoSize: CGSize(width: width, height: height),
                drawableSize: view.drawableSize
            )

            var uniforms = ColorUniforms(
                colorMatrix: isFullRange ? Self.bt709FullMatrix : Self.bt709VideoMatrix,
                yOffset: isFullRange ? Self.fullRangeOffset : Self.videoRangeOffset,
                brightness: currentAdjustments.brightness,
                contrast: currentAdjustments.contrast,
                saturation: currentAdjustments.saturation,
                sharpness: currentAdjustments.sharpness,
                texelSize: simd_float2(1.0 / Float(max(1, width)), 1.0 / Float(max(1, height))),
                quadScale: quadScale
            )

            encoder.setRenderPipelineState(pipelineState)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<ColorUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ColorUniforms>.stride, index: 0)
            encoder.setFragmentTexture(lumaTex, index: 0)
            encoder.setFragmentTexture(chromaTex, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func makeNV12Textures(
        from pixelBuffer: CVPixelBuffer,
        cache: CVMetalTextureCache
    ) -> (CVMetalTexture, CVMetalTexture)? {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 2 else { return nil }

        let lumaWidth = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let lumaHeight = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        var lumaTexture: CVMetalTexture?
        let lumaStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            pixelBuffer,
            nil,
            .r8Unorm,
            lumaWidth,
            lumaHeight,
            0,
            &lumaTexture
        )

        let chromaWidth = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1)
        let chromaHeight = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)
        var chromaTexture: CVMetalTexture?
        let chromaStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            pixelBuffer,
            nil,
            .rg8Unorm,
            chromaWidth,
            chromaHeight,
            1,
            &chromaTexture
        )

        guard lumaStatus == kCVReturnSuccess,
              chromaStatus == kCVReturnSuccess,
              let luma = lumaTexture,
              let chroma = chromaTexture else {
            return nil
        }

        return (luma, chroma)
    }

    private func aspectFitScale(videoSize: CGSize, drawableSize: CGSize) -> simd_float2 {
        guard videoSize.width > 0, videoSize.height > 0,
              drawableSize.width > 0, drawableSize.height > 0 else {
            return simd_float2(1, 1)
        }
        let videoAspect = videoSize.width / videoSize.height
        let viewAspect = drawableSize.width / drawableSize.height
        if videoAspect > viewAspect {
            return simd_float2(1.0, Float(viewAspect / videoAspect))
        } else {
            return simd_float2(Float(videoAspect / viewAspect), 1.0)
        }
    }

    private func recordFrame(width: Int, height: Int) {
        frameCount += 1
        let now = CACurrentMediaTime()
        let elapsed = now - lastFPSTimestamp
        if elapsed >= 0.5 {
            let fps = Double(frameCount) / elapsed
            frameCount = 0
            lastFPSTimestamp = now
            onTelemetryUpdate?(width, height, fps)
        }
    }

    private static func buildPipeline(device: MTLDevice, pixelFormat: MTLPixelFormat) -> MTLRenderPipelineState? {
        let library: MTLLibrary?
        if let shaderURL = Bundle.module.url(forResource: "Shaders", withExtension: "metal"),
           let source = try? String(contentsOf: shaderURL, encoding: .utf8) {
            do {
                library = try device.makeLibrary(source: source, options: nil)
            } catch {
                print("BeitragPlayer: Failed to compile Shaders.metal: \(error)")
                library = nil
            }
        } else if let defaultLib = try? device.makeDefaultLibrary(bundle: .module) {
            library = defaultLib
        } else {
            library = device.makeDefaultLibrary()
        }

        guard let library,
              let vertexFunc = library.makeFunction(name: "videoVertex"),
              let fragmentFunc = library.makeFunction(name: "videoFragment") else {
            return nil
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunc
        descriptor.fragmentFunction = fragmentFunc
        descriptor.colorAttachments[0].pixelFormat = pixelFormat

        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }
}
