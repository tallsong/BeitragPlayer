import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        } content: {
            catalogList
                .navigationSplitViewColumnWidth(min: 310, ideal: 360, max: 460)
        } detail: {
            playerPane
        }
        .navigationTitle(appState.navigationTitle)
        .searchable(text: $state.searchText, placement: .toolbar, prompt: "Search ARD, ZDF, ARTE, Tagesschau…")
        .onSubmit(of: .search) {
            appState.refresh()
        }
        .task {
            if appState.items.isEmpty {
                appState.refresh()
            }
        }
        .onChange(of: appState.selectedSection) { _, newValue in
            if newValue != .favorites {
                appState.refresh()
            }
        }
        .onChange(of: appState.sortOrder) { _, _ in
            appState.refresh()
        }
        .onChange(of: appState.minDurationMinutes) { _, _ in
            appState.refresh()
        }
        .onChange(of: appState.rundfunkbeitragOnly) { _, _ in
            appState.refresh()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        @Bindable var state = appState

        return List(selection: $state.selectedSection) {
            Section("Library") {
                Label("All Public Broadcasting", systemImage: "tv.and.mediabox")
                    .tag(SidebarSection.discover)
                Label {
                    HStack {
                        Text("Favorites")
                        Spacer()
                        if !appState.favorites.isEmpty {
                            Text("\(appState.favorites.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "star")
                }
                .tag(SidebarSection.favorites)
            }

            ForEach(Broadcaster.BroadcasterGroup.allCases) { group in
                Section(group.rawValue) {
                    ForEach(Broadcaster.allFunded.filter { $0.group == group }) { broadcaster in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(broadcaster.accentColor)
                                .frame(width: 8, height: 8)
                            Text(broadcaster.displayName)
                        }
                        .tag(SidebarSection.broadcaster(broadcaster.id))
                    }
                }
            }

            Section("Media Engine") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(appState.hardwareCapabilities.chipName)
                        .font(.caption.weight(.semibold))
                    ForEach(appState.hardwareCapabilities.codecs) { codec in
                        HStack {
                            Text(codec.name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: codec.hardwareSupported ? "checkmark.circle.fill" : "minus.circle")
                                .font(.caption2)
                                .foregroundStyle(codec.hardwareSupported ? .green : .secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: - Catalog List

    private var catalogList: some View {
        @Bindable var state = appState

        return VStack(spacing: 0) {
            // Compact filter bar
            HStack(spacing: 8) {
                Picker("Sort", selection: $state.sortOrder) {
                    ForEach(MediathekSort.allCases) { sort in
                        Text(sort.label).tag(sort)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 145)

                Spacer()

                Picker("Min Length", selection: $state.minDurationMinutes) {
                    Text("Any").tag(0)
                    Text("15m+").tag(15)
                    Text("30m+").tag(30)
                    Text("60m+").tag(60)
                }
                .controlSize(.small)
                .fixedSize()

                Toggle(isOn: $state.rundfunkbeitragOnly) {
                    Text("DE")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Limit results to Rundfunkbeitrag-funded broadcasters")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if appState.isLoading && appState.displayedItems.isEmpty {
                Spacer()
                ProgressView("Loading Mediathek…")
                Spacer()
            } else if let error = appState.errorMessage, appState.displayedItems.isEmpty {
                ContentUnavailableView {
                    Label("Unable to Load Streams", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { appState.refresh() }
                }
            } else if appState.displayedItems.isEmpty {
                ContentUnavailableView(
                    appState.selectedSection == .favorites ? "No Favorites Yet" : "No Matching Videos",
                    systemImage: appState.selectedSection == .favorites ? "star" : "magnifyingglass",
                    description: Text(
                        appState.selectedSection == .favorites
                            ? "Star any broadcast to save it here."
                            : "Try another search query or broadcaster filter."
                    )
                )
            } else {
                List(selection: Binding(
                    get: { appState.selectedItem },
                    set: { item in
                        if let item {
                            appState.play(item)
                        }
                    }
                )) {
                    ForEach(appState.displayedItems) { item in
                        MediathekRowView(
                            item: item,
                            isFavorite: appState.isFavorite(item)
                        )
                        .tag(item)
                        .onAppear {
                            if item.id == appState.displayedItems.last?.id && appState.canLoadMore {
                                appState.loadMore()
                            }
                        }
                    }

                    if appState.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.inset)
            }

            if let total = appState.totalResults, appState.selectedSection != .favorites {
                Divider()
                HStack {
                    Text("\(total.formatted()) indexed broadcasts")
                    Spacer()
                    if let engineTime = appState.searchEngineTime {
                        Text("\(engineTime) ms")
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }
        }
    }

    // MARK: - Player Pane

    private var playerPane: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let item = appState.selectedItem {
                VStack(spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        MetalVideoView(engine: appState.playerEngine)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .onTapGesture(count: 2) {
                                NSApp.keyWindow?.toggleFullScreen(nil)
                            }
                            .onTapGesture(count: 1) {
                                appState.playerEngine.togglePlayPause()
                            }

                        if appState.playerEngine.isBuffering {
                            ProgressView()
                                .scaleEffect(1.2)
                                .tint(.white)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .allowsHitTesting(false)
                        }

                        if appState.showHardwareHUD {
                            HardwareHUDView(
                                capabilities: appState.hardwareCapabilities,
                                telemetry: appState.playerEngine.telemetry
                            )
                            .padding(14)
                            .allowsHitTesting(false)
                        }

                        if let err = appState.playerEngine.errorMessage {
                            VStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.title)
                                    .foregroundStyle(.yellow)
                                Text(err)
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.white)
                            }
                            .padding(20)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        VStack {
                            Spacer()
                            PlayerControlsView(item: item)
                                .padding(14)
                        }
                    }

                    // Metadata footer
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            broadcasterBadge(item.channel)
                            Text(item.topic)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(item.formattedDate) · \(item.formattedDuration)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Text(item.title)
                            .font(.title3.weight(.semibold))
                            .lineLimit(2)

                        if !item.description.isEmpty {
                            Text(item.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "play.tv")
                        .font(.system(size: 54))
                        .foregroundStyle(.secondary)
                    Text("Select a broadcast to play")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Hardware-decoded with VideoToolbox & zero-copy Metal on \(appState.hardwareCapabilities.chipName)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
        }
    }

    private func broadcasterBadge(_ channel: String) -> some View {
        let color = Broadcaster.match(channel)?.accentColor ?? .accentColor
        return Text(channel)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.22), in: Capsule())
            .foregroundStyle(color)
    }
}

struct MediathekRowView: View {
    let item: MediathekItem
    let isFavorite: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                let color = Broadcaster.match(item.channel)?.accentColor ?? .accentColor
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)

                Text(item.channel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)

                if !item.topic.isEmpty {
                    Text("· \(item.topic)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if isFavorite {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(.yellow)
                }

                if item.hasHD {
                    Text("HD")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                }
            }

            Text(item.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)

            HStack {
                Text(item.formattedDate)
                Spacer()
                Text(item.formattedDuration)
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
