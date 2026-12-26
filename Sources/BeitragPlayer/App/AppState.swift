import Foundation
import Observation

enum SidebarSection: Hashable, Sendable {
    case discover
    case favorites
    case broadcaster(String)
}

@Observable
@MainActor
final class AppState {
    let apiClient = MediathekAPIClient()
    let playerEngine = AppleSiliconPlayerEngine()
    let hardwareCapabilities = HardwareCapabilities.probe()

    var selectedSection: SidebarSection = .discover
    var searchText: String = ""
    var sortOrder: MediathekSort = .newest
    var minDurationMinutes: Int = 0
    var rundfunkbeitragOnly: Bool = true
    var preferredQuality: VideoQuality = .hd

    var items: [MediathekItem] = []
    var totalResults: Int?
    var searchEngineTime: String?
    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String?

    var selectedItem: MediathekItem?
    var favorites: [MediathekItem] = []

    var showHardwareHUD: Bool = true
    var showAdjustments: Bool = false
    var adjustments = VideoAdjustments()

    private var currentOffset: Int = 0
    private let pageSize: Int = 40
    private var fetchTask: Task<Void, Never>?
    private let favoritesKey = "BeitragPlayer.Favorites.v1"

    init() {
        loadFavorites()
        playerEngine.onAdjustmentsChanged(adjustments)
    }

    var displayedItems: [MediathekItem] {
        switch selectedSection {
        case .favorites:
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if query.isEmpty { return favorites }
            return favorites.filter {
                $0.title.lowercased().contains(query)
                    || $0.topic.lowercased().contains(query)
                    || $0.channel.lowercased().contains(query)
            }
        case .discover, .broadcaster:
            return items
        }
    }

    var activeChannelFilter: String? {
        if case .broadcaster(let id) = selectedSection {
            return id
        }
        return nil
    }

    var canLoadMore: Bool {
        guard selectedSection != .favorites, let total = totalResults else { return false }
        return currentOffset < total && !isLoadingMore && !isLoading
    }

    var navigationTitle: String {
        switch selectedSection {
        case .discover:
            "All Public Broadcasting"
        case .favorites:
            "Favorites"
        case .broadcaster(let id):
            Broadcaster.match(id)?.displayName ?? id
        }
    }

    func refresh() {
        guard selectedSection != .favorites else { return }
        fetchTask?.cancel()
        currentOffset = 0
        errorMessage = nil
        isLoading = true

        let query = searchText
        let channel = activeChannelFilter
        let sort = sortOrder
        let minDur = minDurationMinutes
        let beitragOnly = rundfunkbeitragOnly
        let size = pageSize

        fetchTask = Task {
            do {
                let page = try await apiClient.fetch(
                    searchText: query,
                    channel: channel,
                    sort: sort,
                    offset: 0,
                    pageSize: size,
                    minDurationMinutes: minDur,
                    rundfunkbeitragOnly: beitragOnly
                )
                guard !Task.isCancelled else { return }
                self.items = page.items
                self.totalResults = page.totalResults
                self.searchEngineTime = page.searchEngineTime
                self.currentOffset = size
                self.isLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func loadMore() {
        guard canLoadMore else { return }
        isLoadingMore = true

        let query = searchText
        let channel = activeChannelFilter
        let sort = sortOrder
        let minDur = minDurationMinutes
        let beitragOnly = rundfunkbeitragOnly
        let offset = currentOffset
        let size = pageSize

        Task {
            do {
                let page = try await apiClient.fetch(
                    searchText: query,
                    channel: channel,
                    sort: sort,
                    offset: offset,
                    pageSize: size,
                    minDurationMinutes: minDur,
                    rundfunkbeitragOnly: beitragOnly
                )
                self.items.append(contentsOf: page.items)
                self.totalResults = page.totalResults
                self.currentOffset += size
                self.isLoadingMore = false
            } catch {
                self.errorMessage = error.localizedDescription
                self.isLoadingMore = false
            }
        }
    }

    func play(_ item: MediathekItem, quality: VideoQuality? = nil) {
        let chosenQuality = quality ?? preferredQuality
        guard let streamURL = item.bestStreamURL(preferred: chosenQuality) else {
            errorMessage = "No playable stream URL found for \"\(item.title)\"."
            return
        }
        selectedItem = item
        preferredQuality = chosenQuality
        playerEngine.load(item: item, url: streamURL, quality: chosenQuality)
    }

    func switchQuality(to quality: VideoQuality) {
        preferredQuality = quality
        guard let item = selectedItem,
              let url = item.bestStreamURL(preferred: quality) else { return }
        let resumeTime = playerEngine.currentTime
        playerEngine.load(item: item, url: url, quality: quality, startTime: resumeTime)
    }

    func updateAdjustments(_ newAdjustments: VideoAdjustments) {
        adjustments = newAdjustments
        playerEngine.onAdjustmentsChanged(newAdjustments)
    }

    func resetAdjustments() {
        updateAdjustments(VideoAdjustments())
    }

    func isFavorite(_ item: MediathekItem) -> Bool {
        favorites.contains(where: { $0.id == item.id })
    }

    func toggleFavorite(_ item: MediathekItem) {
        if let index = favorites.firstIndex(where: { $0.id == item.id }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(item, at: 0)
        }
        saveFavorites()
    }

    private func loadFavorites() {
        guard let data = UserDefaults.standard.data(forKey: favoritesKey),
              let saved = try? JSONDecoder().decode([MediathekItem].self, from: data) else {
            return
        }
        favorites = saved
    }

    private func saveFavorites() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: favoritesKey)
    }
}
