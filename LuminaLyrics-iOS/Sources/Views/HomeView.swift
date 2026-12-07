import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackEngine

    let onSwitchTab: (Int) -> Void
    let onOpenPlayer: () -> Void

    @State private var showImporter = false

    private var recentTracks: [Track] {
        let lookup = Dictionary(uniqueKeysWithValues: library.allTracks.map { ($0.id, $0) })
        return playback.settings.recentTrackIds.compactMap { lookup[$0] }
    }

    private var favoriteTracks: [Track] {
        let favSet = Set(playback.settings.favoriteTrackIds)
        return library.allTracks.filter { favSet.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    heroBanner

                    if !recentTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            sectionTitle("最近播放")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(recentTracks.prefix(10)) { track in
                                        Button {
                                            playback.playTrack(track, inQueue: library.allTracks)
                                            onOpenPlayer()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                ArtworkImageView(track: track, size: 116, cornerRadius: 14)
                                                Text(track.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(.white)
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.caption)
                                                    .foregroundColor(.white.opacity(0.62))
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 116)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    quickCards

                    if !library.allTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                sectionTitle("曲库速览")
                                Spacer()
                                Button("查看全部") { onSwitchTab(2) }
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(Color(red: 0.03, green: 0.89, blue: 0.48))
                            }

                            VStack(spacing: 8) {
                                ForEach(library.allTracks.prefix(6)) { track in
                                    TrackRowView(track: track) {
                                        playback.playTrack(track, inQueue: library.allTracks)
                                        onOpenPlayer()
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 128)
            }
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle("LuminaLyrics")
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
        }
    }

    private var heroBanner: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 36))
                    .foregroundColor(Color(red: 0.03, green: 0.89, blue: 0.48))

                VStack(alignment: .leading, spacing: 3) {
                    Text("流光声景 · iPhone 随身版")
                        .font(.headline.weight(.bold))
                        .foregroundColor(.white)
                    Text("支持逐字歌词、6 种律动预设、爱思助手传歌与 Navidrome")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.72))
                }
            }

            HStack(spacing: 10) {
                Button {
                    showImporter = true
                } label: {
                    Label("导入音乐 / 歌词", systemImage: "folder.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(red: 0.03, green: 0.89, blue: 0.48))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    Task {
                        if let demo = await library.createDemoTrack() {
                            playback.playTrack(demo, inQueue: library.allTracks)
                            onOpenPlayer()
                        }
                    }
                } label: {
                    Label("试听演示", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [
                    playback.currentPalette.primary.swiftUIColor.opacity(0.55),
                    Color.white.opacity(0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private var quickCards: some View {
        HStack(spacing: 12) {
            Button {
                if !favoriteTracks.isEmpty {
                    playback.playTrack(favoriteTracks[0], inQueue: favoriteTracks)
                    onOpenPlayer()
                } else {
                    onSwitchTab(1)
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.title3)
                        .foregroundColor(.pink)
                    Text("我喜欢的音乐")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text(favoriteTracks.isEmpty ? "去在线搜歌" : "\(favoriteTracks.count) 首收藏")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                Task { await library.scanDocumentsDirectory() }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.title3)
                        .foregroundColor(Color(red: 0.03, green: 0.89, blue: 0.48))
                    Text("扫描文件共享")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text("本地共 \(library.localTracks.count) 首")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.bold))
            .foregroundColor(.white)
    }
}
