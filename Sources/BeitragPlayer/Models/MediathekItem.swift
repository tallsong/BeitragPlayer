import Foundation

enum VideoQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case hd = "HD"
    case standard = "Standard"
    case low = "Low"

    var id: String { rawValue }
}

enum MediathekSort: String, CaseIterable, Identifiable, Sendable {
    case newest = "timestamp"
    case duration = "duration"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .newest: "Newest"
        case .duration: "Longest"
        }
    }
}

struct MediathekItem: Identifiable, Codable, Hashable, Sendable {
    let channel: String
    let topic: String
    let title: String
    let description: String
    let timestamp: TimeInterval
    let duration: TimeInterval
    let size: Int64?
    let urlVideo: String
    let urlVideoLow: String?
    let urlVideoHD: String?
    let urlSubtitle: String?
    let urlWebsite: String?
    let filmlisteTimestamp: TimeInterval?

    var id: String {
        "\(channel)|\(topic)|\(title)|\(Int(timestamp))|\(urlVideo)"
    }

    enum CodingKeys: String, CodingKey {
        case channel
        case topic
        case title
        case description
        case timestamp
        case duration
        case size
        case urlVideo = "url_video"
        case urlVideoLow = "url_video_low"
        case urlVideoHD = "url_video_hd"
        case urlSubtitle = "url_subtitle"
        case urlWebsite = "url_website"
        case filmlisteTimestamp
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        channel = try container.decodeIfPresent(String.self, forKey: .channel) ?? ""
        topic = try container.decodeIfPresent(String.self, forKey: .topic) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Untitled"
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        timestamp = try container.decodeIfPresent(TimeInterval.self, forKey: .timestamp) ?? 0
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 0
        size = try container.decodeIfPresent(Int64.self, forKey: .size)
        urlVideo = try container.decodeIfPresent(String.self, forKey: .urlVideo) ?? ""
        urlVideoLow = try container.decodeIfPresent(String.self, forKey: .urlVideoLow)
        urlVideoHD = try container.decodeIfPresent(String.self, forKey: .urlVideoHD)
        urlSubtitle = try container.decodeIfPresent(String.self, forKey: .urlSubtitle)
        urlWebsite = try container.decodeIfPresent(String.self, forKey: .urlWebsite)
        filmlisteTimestamp = try container.decodeIfPresent(TimeInterval.self, forKey: .filmlisteTimestamp)
    }

    func bestStreamURL(preferred quality: VideoQuality) -> URL? {
        let candidates: [String?]
        switch quality {
        case .hd:
            candidates = [urlVideoHD, urlVideo, urlVideoLow]
        case .standard:
            candidates = [urlVideo, urlVideoHD, urlVideoLow]
        case .low:
            candidates = [urlVideoLow, urlVideo, urlVideoHD]
        }

        for candidate in candidates {
            guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let url = URL(string: raw) else {
                continue
            }
            return url
        }
        return nil
    }

    func availableQualities() -> [VideoQuality] {
        var list: [VideoQuality] = []
        if let hd = urlVideoHD, !hd.isEmpty { list.append(.hd) }
        if !urlVideo.isEmpty { list.append(.standard) }
        if let low = urlVideoLow, !low.isEmpty { list.append(.low) }
        return list
    }

    var subtitleURL: URL? {
        guard let raw = urlSubtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return URL(string: raw)
    }

    var websiteURL: URL? {
        guard let raw = urlWebsite?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return URL(string: raw)
    }

    var broadcastDate: Date {
        Date(timeIntervalSince1970: timestamp)
    }

    var formattedDuration: String {
        let total = max(0, Int(duration))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: broadcastDate)
    }

    var hasHD: Bool {
        guard let hd = urlVideoHD else { return false }
        return !hd.isEmpty
    }
}

struct MediathekAPIResponse: Decodable, Sendable {
    let result: MediathekQueryResult?
    let err: String?
}

struct MediathekQueryResult: Decodable, Sendable {
    let results: [MediathekItem]
    let queryInfo: MediathekQueryInfo?
}

struct MediathekQueryInfo: Decodable, Sendable {
    let totalResults: Int?
    let resultCount: Int?
    let filmlisteTimestamp: TimeInterval?
    let searchEngineTime: String?
}
