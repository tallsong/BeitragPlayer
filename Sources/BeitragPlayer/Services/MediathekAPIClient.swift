import Foundation

enum MediathekAPIError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case apiMessage(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Received an invalid response from MediathekViewWeb."
        case .httpStatus(let code):
            "MediathekViewWeb returned HTTP \(code)."
        case .apiMessage(let message):
            "MediathekViewWeb API error: \(message)"
        }
    }
}

/// Async client for the public MediathekViewWeb query endpoint covering
/// German public-service broadcasting (ARD, ZDF, ARTE, 3sat, phoenix, regional broadcasters).
actor MediathekAPIClient {
    private let endpoint = URL(string: "https://mediathekviewweb.de/api/query")!
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    struct QueryClause: Encodable {
        let fields: [String]
        let query: String
    }

    struct QueryPayload: Encodable {
        let queries: [QueryClause]
        let sortBy: String
        let sortOrder: String
        let future: Bool
        let offset: Int
        let size: Int
        let durationMin: Int?
        let durationMax: Int?

        enum CodingKeys: String, CodingKey {
            case queries
            case sortBy
            case sortOrder
            case future
            case offset
            case size
            case durationMin = "duration_min"
            case durationMax = "duration_max"
        }
    }

    struct PageResult: Sendable {
        let items: [MediathekItem]
        let totalResults: Int?
        let searchEngineTime: String?
    }

    func fetch(
        searchText: String,
        channel: String?,
        sort: MediathekSort,
        offset: Int,
        pageSize: Int = 40,
        minDurationMinutes: Int = 0,
        rundfunkbeitragOnly: Bool = true
    ) async throws -> PageResult {
        var clauses: [QueryClause] = []

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            clauses.append(QueryClause(fields: ["title", "topic", "description"], query: trimmed))
        }

        if let channel, !channel.isEmpty {
            clauses.append(QueryClause(fields: ["channel"], query: channel))
        }

        let payload = QueryPayload(
            queries: clauses,
            sortBy: sort.rawValue,
            sortOrder: "desc",
            future: false,
            offset: offset,
            size: pageSize,
            durationMin: minDurationMinutes > 0 ? minDurationMinutes * 60 : nil,
            durationMax: nil
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        // MediathekViewWeb explicitly expects text/plain for its JSON body.
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("BeitragPlayer/1.0 (macOS Apple Silicon)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(payload)
        request.timeoutInterval = 15

        let (data, response) = try await session.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw MediathekAPIError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            throw MediathekAPIError.httpStatus(http.statusCode)
        }

        let decoded = try decoder.decode(MediathekAPIResponse.self, from: data)
        if let err = decoded.err, !err.isEmpty {
            throw MediathekAPIError.apiMessage(err)
        }

        guard let result = decoded.result else {
            throw MediathekAPIError.invalidResponse
        }

        let filtered = result.results.filter { item in
            let hasStream = item.bestStreamURL(preferred: .hd) != nil
            if !hasStream { return false }
            if rundfunkbeitragOnly && channel == nil {
                return Broadcaster.isRundfunkbeitragFunded(item.channel)
            }
            return true
        }

        return PageResult(
            items: filtered,
            totalResults: result.queryInfo?.totalResults,
            searchEngineTime: result.queryInfo?.searchEngineTime
        )
    }
}
