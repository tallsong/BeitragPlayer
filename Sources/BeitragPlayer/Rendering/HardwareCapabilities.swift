import Foundation
import CoreMedia
import Metal
import VideoToolbox

struct CodecCapability: Identifiable, Sendable {
    let id: String
    let name: String
    let hardwareSupported: Bool
}

struct HardwareCapabilities: Sendable {
    let chipName: String
    let metalDeviceName: String
    let hasUnifiedMemory: Bool
    let codecs: [CodecCapability]

    static func probe() -> HardwareCapabilities {
        let chip = readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let device = MTLCreateSystemDefaultDevice()

        var capabilities: [CodecCapability] = [
            CodecCapability(
                id: "avc1",
                name: "H.264 / AVC",
                hardwareSupported: VTIsHardwareDecodeSupported(kCMVideoCodecType_H264)
            ),
            CodecCapability(
                id: "hvc1",
                name: "HEVC / H.265",
                hardwareSupported: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
            ),
            CodecCapability(
                id: "apcn",
                name: "Apple ProRes",
                hardwareSupported: VTIsHardwareDecodeSupported(kCMVideoCodecType_AppleProRes422)
            ),
            CodecCapability(
                id: "vp09",
                name: "VP9",
                hardwareSupported: VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9)
            )
        ]

        // AV1 hardware decode is available on M3 and newer Media Engines (macOS 14+).
        capabilities.append(
            CodecCapability(
                id: "av01",
                name: "AV1",
                hardwareSupported: VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
            )
        )

        return HardwareCapabilities(
            chipName: chip,
            metalDeviceName: device?.name ?? "Unavailable",
            hasUnifiedMemory: device?.hasUnifiedMemory ?? false,
            codecs: capabilities
        )
    }

    private static func readSysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        return String(cString: buffer)
    }
}

struct VideoAdjustments: Equatable, Sendable {
    var brightness: Float = 0.0      // -0.25 ... +0.25
    var contrast: Float = 1.0        //  0.75 ...  1.35
    var saturation: Float = 1.0      //  0.0  ...  1.8
    var sharpness: Float = 0.15      //  0.0  ...  1.0

    var isDefault: Bool {
        abs(brightness) < 0.001
            && abs(contrast - 1.0) < 0.001
            && abs(saturation - 1.0) < 0.001
            && abs(sharpness) < 0.001
    }
}

struct PlaybackTelemetry: Sendable {
    var codecName: String = "—"
    var fourCC: String = "—"
    var width: Int = 0
    var height: Int = 0
    var nominalFPS: Float = 0
    var renderedFPS: Double = 0
    var isHardwareDecoded: Bool = false
    var isZeroCopyMetal: Bool = true
    var bitrateMbps: Double = 0

    var resolutionLabel: String {
        guard width > 0 && height > 0 else { return "—" }
        return "\(width)×\(height)"
    }
}
