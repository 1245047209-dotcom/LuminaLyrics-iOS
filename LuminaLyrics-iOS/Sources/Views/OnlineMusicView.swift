import SwiftUI

enum OnlineSubTab: String, CaseIterable {
    case search = "在线搜歌"
    case playlist = "网易云歌单"
}

struct OnlineMusicView: View {
    @EnvironmentObject private var playback: PlaybackEngine

    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void

    @State private var subTab: OnlineSubTab = .search
    @State private var selectedPlatform: ChkszPlatform = .netEase
    @State private var keyword = ""
    @State private var isSearching = false
    @State private var searchResults: [Track] = []
    @State private var searchError: String?
    @State private var quotaSummary: String = ""

    @State private var playlistInput = ""
    @State private var isLoadingPlaylist = false
    @State private var playlistError: String?
    @State private var loadedPlaylist: ChkszPlaylistResult?

    private let quickKeywords = ["周杰伦", "林俊杰", "邓紫棋", "陈奕迅", "晴天", "稻香"]

    private var isKeyConfigured: Bool {
        !playback.settings.chkszApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("模式", selection: $subTab) {
                    ForEach(OnlineSubTab.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if !isKeyConfigured {
                    apiKeyPromptCard
                        .padding(.horizontal, 16)
                }

                if subTab == .search {
                    searchSection
                } else {
                    playlistSection
                }
            }
            .padding(.top, 4)
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle("在线听歌")
            .onAppear {
                selectedPlatform = ChkszPlatform.parse(playback.settings.chkszDefaultPlatform)
            }
        }
    }

    private var apiKeyPromptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .foregroundColor(Color(red: 0.03, green: 0.89, blue: 0.48))
                Text("尚未填写 ChKSz API Key")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
            }
            Text("填好个人 API Key（chksz_...）后即可在线搜索网易云 / QQ / 酷狗并导入网易云歌单，纯在线流式播放不占手机存储。")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))

            Button("去「设置」填写 API Key") {
                onOpenSettings()
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color(red: 0.03, green: 0.89, blue: 0.48))
            .clipShape(Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Search Mode

    private var searchSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(ChkszPlatform.allCases) { p in
                    let active = selectedPlatform == p
                    Button {
                        selectedPlatform = p
                        playback.settings.chkszDefaultPlatform = p.rawValue
                        playback.saveSettings()
                        if !keyword.trimmingCharacters(in: .whitespaces).isEmpty {
                            performSearch()
                        }
                    } label: {
                        Text(p.displayName)
                            .font(.caption.weight(active ? .bold : .medium))
                            .foregroundColor(active ? .black : .white.opacity(0.82))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? Color(red: 0.03, green: 0.89, blue: 0.48) : Color.white.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if !quotaSummary.isEmpty {
                    Text(quotaSummary)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.white.opacity(0.5))
                    TextField("搜索歌名、歌手、专辑", text: $keyword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { performSearch() }
                    if !keyword.isEmpty {
                        Button {
                            keyword = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    performSearch()
                } label: {
                    if isSearching {
                        ProgressView()
                            .frame(width: 44, height: 36)
                    } else {
                        Text("搜索")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(red: 0.03, green: 0.89, blue: 0.48))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .disabled(isSearching)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickKeywords, id: \.self) { kw in
                        Button(kw) {
                            keyword = kw
                            performSearch()
                        }
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16)
            }

            if let err = searchError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if searchResults.isEmpty && !isSearching {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 38))
                        .foregroundColor(.white.opacity(0.32))
                    Text("输入歌名或歌手即可在线听")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                    Text("流式播放直出高音质与逐字歌词，不占用本地容量")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                }
                .padding(.bottom, 100)
            } else {
                List {
                    ForEach(searchResults) { track in
                        TrackRowView(track: track) {
                            playback.playTrack(track, inQueue: searchResults)
                            onOpenPlayer()
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color.white.opacity(0.08))
                    }
                    Color.clear
                        .frame(height: 112)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Playlist Mode

    private var playlistSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "music.note.list")
                        .foregroundColor(.white.opacity(0.5))
                    TextField("粘贴网易云歌单链接或 ID", text: $playlistInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { loadPlaylist(playlistInput) }
                    if !playlistInput.isEmpty {
                        Button {
                            playlistInput = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    loadPlaylist(playlistInput)
                } label: {
                    if isLoadingPlaylist {
                        ProgressView().frame(width: 54, height: 36)
                    } else {
                        Text("加载")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color(red: 0.03, green: 0.89, blue: 0.48))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .disabled(isLoadingPlaylist)
            }
            .padding(.horizontal, 16)

            if !playback.settings.savedPlaylists.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(playback.settings.savedPlaylists) { saved in
                            HStack(spacing: 6) {
                                Button(saved.name) {
                                    playlistInput = saved.id
                                    loadPlaylist(saved.id)
                                }
                                .font(.caption.weight(.medium))
                                .foregroundColor(.white)
                                .lineLimit(1)

                                Button {
                                    removeSavedPlaylist(saved.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white.opacity(0.55))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            if let err = playlistError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let pl = loadedPlaylist {
                List {
                    HStack(spacing: 12) {
                        if let coverStr = pl.coverUrl, let coverURL = URL(string: coverStr) {
                            AsyncImage(url: coverURL) { phase in
                                switch phase {
                                case .success(let image): image.resizable().scaledToFill()
                                default: Color.white.opacity(0.1)
                                }
                            }
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(pl.name)
                                .font(.headline)
                                .foregroundColor(.white)
                                .lineLimit(2)
                            Text("\(pl.creator.isEmpty ? "网易云歌单" : pl.creator) · \(pl.tracks.count) 首")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.62))

                            HStack(spacing: 8) {
                                Button {
                                    if let first = pl.tracks.first {
                                        playback.playTrack(first, inQueue: pl.tracks)
                                        onOpenPlayer()
                                    }
                                } label: {
                                    Label("播放全部", systemImage: "play.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Color(red: 0.03, green: 0.89, blue: 0.48))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)

                                let isSaved = playback.settings.savedPlaylists.contains { $0.id == pl.id }
                                Button(isSaved ? "已收藏歌单" : "收藏歌单") {
                                    toggleSavePlaylist(pl)
                                }
                                .font(.caption.weight(.medium))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.05))
                    .listRowSeparator(.hidden)

                    ForEach(pl.tracks) { track in
                        TrackRowView(track: track) {
                            playback.playTrack(track, inQueue: pl.tracks)
                            onOpenPlayer()
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color.white.opacity(0.08))
                    }

                    Color.clear
                        .frame(height: 112)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            } else if !isLoadingPlaylist {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 38))
                        .foregroundColor(.white.opacity(0.32))
                    Text("粘贴网易云歌单链接或纯数字 ID")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                    Text("支持收藏常用歌单，每次打开一键在线点播")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                }
                .padding(.bottom, 100)
            }
        }
    }

    // MARK: - Actions

    private func performSearch() {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isSearching else { return }
        isSearching = true
        searchError = nil
        Task {
            defer { isSearching = false }
            let (tracks, err, quota) = await ChkszService.shared.search(
                settings: playback.settings,
                platform: selectedPlatform,
                keyword: q
            )
            searchResults = tracks
            searchError = err
            if !quota.summary.isEmpty { quotaSummary = quota.summary }
            if tracks.isEmpty && err == nil {
                searchError = "未找到匹配的歌曲"
            }
        }
    }

    private func loadPlaylist(_ raw: String) {
        guard !isLoadingPlaylist else { return }
        isLoadingPlaylist = true
        playlistError = nil
        Task {
            defer { isLoadingPlaylist = false }
            let (pl, err, quota) = await ChkszService.shared.fetchNetEasePlaylist(
                settings: playback.settings,
                idOrUrl: raw
            )
            if !quota.summary.isEmpty { quotaSummary = quota.summary }
            if let pl {
                loadedPlaylist = pl
            } else {
                playlistError = err ?? "读取歌单失败"
            }
        }
    }

    private func toggleSavePlaylist(_ pl: ChkszPlaylistResult) {
        if let idx = playback.settings.savedPlaylists.firstIndex(where: { $0.id == pl.id }) {
            playback.settings.savedPlaylists.remove(at: idx)
        } else {
            playback.settings.savedPlaylists.insert(
                SavedOnlinePlaylist(
                    id: pl.id,
                    name: pl.name,
                    creator: pl.creator,
                    coverUrl: pl.coverUrl,
                    trackCount: pl.tracks.count
                ),
                at: 0
            )
        }
        playback.saveSettings()
    }

    private func removeSavedPlaylist(_ id: String) {
        playback.settings.savedPlaylists.removeAll { $0.id == id }
        playback.saveSettings()
    }
}
