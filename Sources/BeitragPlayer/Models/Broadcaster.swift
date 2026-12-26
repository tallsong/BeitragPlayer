import SwiftUI

/// German public-service broadcasters indexed by MediathekViewWeb.
/// Includes ARD, ZDF, and their joint/regional networks funded by the Rundfunkbeitrag.
struct Broadcaster: Identifiable, Hashable, Sendable {
    let id: String          // MediathekViewWeb "channel" identifier
    let displayName: String
    let group: BroadcasterGroup
    let accentHex: UInt32

    var accentColor: Color {
        Color(
            red: Double((accentHex >> 16) & 0xFF) / 255.0,
            green: Double((accentHex >> 8) & 0xFF) / 255.0,
            blue: Double(accentHex & 0xFF) / 255.0
        )
    }

    enum BroadcasterGroup: String, CaseIterable, Identifiable, Sendable {
        case national = "National"
        case regional = "ARD Regional"
        case thematic = "Culture & Specialty"

        var id: String { rawValue }
    }

    static let allFunded: [Broadcaster] = [
        // National
        Broadcaster(id: "ARD", displayName: "Das Erste / ARD", group: .national, accentHex: 0x004B96),
        Broadcaster(id: "ZDF", displayName: "ZDF", group: .national, accentHex: 0xFA7D19),
        Broadcaster(id: "ZDFneo", displayName: "ZDFneo", group: .national, accentHex: 0xFF5A00),
        Broadcaster(id: "ZDFinfo", displayName: "ZDFinfo", group: .national, accentHex: 0x009EE0),
        Broadcaster(id: "ONE", displayName: "ONE", group: .national, accentHex: 0x8C3DFF),
        Broadcaster(id: "tagesschau24", displayName: "tagesschau24", group: .national, accentHex: 0x0071BC),

        // ARD Regional (Landesrundfunkanstalten)
        Broadcaster(id: "BR", displayName: "BR", group: .regional, accentHex: 0x0094D4),
        Broadcaster(id: "HR", displayName: "hr", group: .regional, accentHex: 0x005CA9),
        Broadcaster(id: "MDR", displayName: "MDR", group: .regional, accentHex: 0x007BC0),
        Broadcaster(id: "NDR", displayName: "NDR", group: .regional, accentHex: 0x0C3A78),
        Broadcaster(id: "rbb", displayName: "rbb", group: .regional, accentHex: 0xE2001A),
        Broadcaster(id: "SR", displayName: "SR", group: .regional, accentHex: 0x004B96),
        Broadcaster(id: "SWR", displayName: "SWR", group: .regional, accentHex: 0x0055A4),
        Broadcaster(id: "WDR", displayName: "WDR", group: .regional, accentHex: 0x003D7A),

        // Joint / Culture / Specialty
        Broadcaster(id: "ARTE.DE", displayName: "ARTE (DE)", group: .thematic, accentHex: 0xFA481C),
        Broadcaster(id: "3sat", displayName: "3sat", group: .thematic, accentHex: 0xE60000),
        Broadcaster(id: "PHOENIX", displayName: "phoenix", group: .thematic, accentHex: 0x008A8A),
        Broadcaster(id: "KiKA", displayName: "KiKA", group: .thematic, accentHex: 0x39B54A),
        Broadcaster(id: "ARD-alpha", displayName: "ARD-alpha", group: .thematic, accentHex: 0x006699),
        Broadcaster(id: "DW", displayName: "Deutsche Welle", group: .thematic, accentHex: 0x00A5FF)
    ]

    static let fundedIDs: Set<String> = Set(allFunded.map { $0.id.lowercased() })

    static func match(_ channelName: String) -> Broadcaster? {
        let lower = channelName.lowercased()
        return allFunded.first { $0.id.lowercased() == lower }
    }

    static func isRundfunkbeitragFunded(_ channelName: String) -> Bool {
        let lower = channelName.lowercased()
        // Include common ARD/ZDF sub-labels while excluding non-German ORF/SRF when filtering strictly.
        if fundedIDs.contains(lower) {
            return true
        }
        return lower.contains("ard") || lower.contains("zdf") || lower == "arte" || lower == "phoenix" || lower == "kika" || lower == "3sat"
    }
}
