import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackEngine

    @State private var selectedTab = 0
    @State private var showImmersive = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeView(onSwitchTab: { tab in selectedTab = tab }, onOpenPlayer: { showImmersive = true })
                    .tabItem {
                        Label("首页", systemImage: "house.fill")
                    }
                    .tag(0)

                OnlineMusicView(onOpenPlayer: { showImmersive = true }, onOpenSettings: { selectedTab = 3 })
                    .tabItem {
                        Label("在线", systemImage: "globe.asia.australia.fill")
                    }
                    .tag(1)

                LibraryView(onOpenPlayer: { showImmersive = true })
                    .tabItem {
                        Label("曲库", systemImage: "music.note.list")
                    }
                    .tag(2)

                SettingsView()
                    .tabItem {
                        Label("设置", systemImage: "gearshape.fill")
                    }
                    .tag(3)
            }
            .tint(Color(red: 0.03, green: 0.89, blue: 0.48))

            if playback.currentTrack != nil || !library.allTracks.isEmpty {
                MiniDockBar(onTap: { showImmersive = true })
                    .padding(.horizontal, 12)
                    .padding(.bottom, 56)
            }
        }
        .fullScreenCover(isPresented: $showImmersive) {
            ImmersivePlayerView()
                .environmentObject(library)
                .environmentObject(playback)
        }
    }
}

private struct MiniDockBar: View {
    @EnvironmentObject private var playback: PlaybackEngine
    let onTap: () -> Void

    private var liveLyricPreview: String {
        guard playback.currentTrack != nil else { return "轻触选择一首歌曲开始" }
        let doc = playback.currentLyrics
        guard doc.isSynced, !doc.lines.isEmpty else {
            return playback.currentTrack?.artist ?? "LuminaLyrics"
        }
        let idx = doc.activeLineIndex(at: playback.effectiveLyricTime)
        if idx >= 0, idx < doc.lines.count {
            return doc.lines[idx].text
        }
        return doc.lines.first?.text ?? (playback.currentTrack?.artist ?? "")
    }

    private var progressRatio: Double {
        guard playback.duration > 0.1 else { return 0 }
        return min(1, max(0, playback.currentTime / playback.duration))
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkImageView(track: playback.currentTrack, size: 42, cornerRadius: 9)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(playback.currentTrack?.title ?? "未在播放")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        Text(playback.isResolvingStream ? "正在解析在线音源..." : (playback.errorMessage ?? liveLyricPreview))
                            .font(.caption)
                            .foregroundColor(playback.errorMessage != nil ? .orange : playback.currentPalette.accent.swiftUIColor)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 6) {
                        Button {
                            playback.togglePlayPause()
                        } label: {
                            Group {
                                if playback.isResolvingStream {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.black)
                                }
                            }
                            .frame(width: 34, height: 34)
                            .background(Color(red: 0.03, green: 0.89, blue: 0.48))
                            .clipShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            playback.nextTrack()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                        Rectangle()
                            .fill(playback.currentPalette.accent.swiftUIColor)
                            .frame(width: geo.size.width * progressRatio)
                    }
                }
                .frame(height: 2.5)
            }
            .background(.ultraThinMaterial)
            .background(playback.currentPalette.primary.swiftUIColor.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }
}
