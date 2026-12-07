import SwiftUI
import UniformTypeIdentifiers

enum LibraryFilter: String, CaseIterable {
    case all = "全部"
    case favorites = "喜欢"
    case navidrome = "Navidrome"
}

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackEngine

    let onOpenPlayer: () -> Void

    @State private var searchText = ""
    @State private var filter: LibraryFilter = .all
    @State private var showImporter = false
    @State private var lyricTargetTrack: Track?
    @State private var showLyricPicker = false
    @State private var isSyncingSubsonic = false

    private var filteredTracks: [Track] {
        let base: [Track]
        switch filter {
        case .all:
            base = library.allTracks
        case .favorites:
            let favs = Set(playback.settings.favoriteTrackIds)
            base = library.allTracks.filter { favs.contains($0.id) }
        case .navidrome:
            base = library.subsonicTracks
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q) ||
            $0.artist.lowercased().contains(q) ||
            $0.album.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("筛选", selection: $filter) {
                    ForEach(LibraryFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                if filteredTracks.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "music.quarternote.3")
                            .font(.system(size: 42))
                            .foregroundColor(.white.opacity(0.35))
                        Text(filter == .favorites ? "还没有收藏歌曲" : "暂无曲目")
                            .font(.headline)
                            .foregroundColor(.white.opacity(0.75))
                        Text("点击右上角 + 从「文件」App 导入，或用爱思助手传歌到“文件共享”目录")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                        Spacer()
                    }
                    .padding(.bottom, 100)
                } else {
                    List {
                        ForEach(filteredTracks) { track in
                            TrackRowView(track: track) {
                                playback.playTrack(track, inQueue: filteredTracks)
                                onOpenPlayer()
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(Color.white.opacity(0.08))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if track.source == .local {
                                    Button(role: .destructive) {
                                        library.deleteLocalTrack(track)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                                Button {
                                    lyricTargetTrack = track
                                    showLyricPicker = true
                                } label: {
                                    Label("关联歌词", systemImage: "captions.bubble")
                                }
                                .tint(.indigo)
                            }
                        }
                        Color.clear
                            .frame(height: 112)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await library.scanDocumentsDirectory()
                    }
                }
            }
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle("曲库")
            .searchable(text: $searchText, prompt: "搜索歌名、歌手、专辑")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if playback.settings.subsonicEnabled {
                        Button {
                            syncSubsonic()
                        } label: {
                            if isSyncingSubsonic {
                                ProgressView()
                            } else {
                                Image(systemName: "cloud.fill")
                            }
                        }
                    }

                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(Color(red: 0.03, green: 0.89, blue: 0.48))
                    }
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.audio, .plainText, .xml, .item],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task {
                        if let imported = await library.importFiles(urls: urls) {
                            playback.playTrack(imported, inQueue: library.allTracks)
                            onOpenPlayer()
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showLyricPicker,
                allowedContentTypes: [.plainText, .xml, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result,
                   let first = urls.first,
                   let target = lyricTargetTrack {
                    if library.attachLyricFile(url: first, toTrackId: target.id),
                       playback.currentTrack?.id == target.id {
                        playback.reloadLyricsForCurrentTrack()
                    }
                }
            }
        }
    }

    private func syncSubsonic() {
        guard !isSyncingSubsonic else { return }
        isSyncingSubsonic = true
        Task {
            defer { isSyncingSubsonic = false }
            if let remote = try? await SubsonicService.shared.fetchTracks(settings: playback.settings) {
                library.subsonicTracks = remote
            }
        }
    }
}

struct TrackRowView: View {
    @EnvironmentObject private var playback: PlaybackEngine

    let track: Track
    let onTap: () -> Void

    private var isActive: Bool {
        playback.currentTrack?.id == track.id
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                ArtworkImageView(track: track, size: 48, cornerRadius: 9)

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.subheadline.weight(isActive ? .bold : .semibold))
                        .foregroundColor(isActive ? Color(red: 0.03, green: 0.89, blue: 0.48) : .white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text("\(track.artist) · \(track.album)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                            .lineLimit(1)

                        Text(track.formatBadge)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.7))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Capsule())
                    }
                }

                Spacer(minLength: 8)

                Button {
                    playback.toggleFavorite(track)
                } label: {
                    Image(systemName: playback.isFavorite(track) ? "heart.fill" : "heart")
                        .font(.system(size: 14))
                        .foregroundColor(playback.isFavorite(track) ? .pink : .white.opacity(0.35))
                        .padding(6)
                }
                .buttonStyle(.plain)

                Text(track.durationFormatted)
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.48))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
