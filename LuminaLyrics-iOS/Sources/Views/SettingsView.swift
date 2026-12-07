import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackEngine

    @State private var connectionMessage: String?
    @State private var isTesting = false
    @State private var isSyncing = false

    @State private var chkszMessage: String?
    @State private var isTestingChksz = false

    var body: some View {
        NavigationStack {
            Form {
                Section("歌词与律动") {
                    Toggle("显示歌词翻译", isOn: $playback.settings.showTranslation)
                        .onChange(of: playback.settings.showTranslation) { _ in playback.saveSettings() }

                    Toggle("歌词微光特效", isOn: $playback.settings.enableLyricGlow)
                        .onChange(of: playback.settings.enableLyricGlow) { _ in playback.saveSettings() }

                    Toggle("律动火花粒子", isOn: $playback.settings.rhythmSparksEnabled)
                        .onChange(of: playback.settings.rhythmSparksEnabled) { _ in playback.saveSettings() }

                    Picker("默认律动预设", selection: $playback.settings.rhythmPreset) {
                        ForEach(RhythmPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .onChange(of: playback.settings.rhythmPreset) { _ in playback.saveSettings() }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("歌词字号")
                            Spacer()
                            Text("\(Int(playback.settings.lyricFontSize)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $playback.settings.lyricFontSize, in: 20...38, step: 1)
                            .onChange(of: playback.settings.lyricFontSize) { _ in playback.saveSettings() }
                    }
                }

                Section("Navidrome / Subsonic 私有云曲库") {
                    Toggle("启用 Subsonic 服务", isOn: $playback.settings.subsonicEnabled)
                        .onChange(of: playback.settings.subsonicEnabled) { _ in playback.saveSettings() }

                    TextField("服务器地址 (如 http://192.168.1.10:4533)", text: $playback.settings.subsonicServerUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: playback.settings.subsonicServerUrl) { _ in playback.saveSettings() }

                    TextField("用户名", text: $playback.settings.subsonicUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: playback.settings.subsonicUsername) { _ in playback.saveSettings() }

                    SecureField("密码", text: $playback.settings.subsonicPassword)
                        .onChange(of: playback.settings.subsonicPassword) { _ in playback.saveSettings() }

                    HStack(spacing: 12) {
                        Button {
                            testSubsonic()
                        } label: {
                            HStack {
                                if isTesting { ProgressView().scaleEffect(0.8) }
                                Text("测试连接")
                            }
                        }

                        Spacer()

                        Button {
                            syncSubsonic()
                        } label: {
                            HStack {
                                if isSyncing { ProgressView().scaleEffect(0.8) }
                                Text("同步曲库")
                            }
                        }
                        .disabled(!playback.settings.subsonicEnabled)
                    }

                    if let msg = connectionMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(msg.contains("成功") || msg.contains("同步") ? .green : .orange)
                    }
                }

                Section("ChKSz 在线搜歌与歌单（纯流式不落盘）") {
                    Toggle("启用在线听歌", isOn: $playback.settings.chkszEnabled)
                        .onChange(of: playback.settings.chkszEnabled) { _ in playback.saveSettings() }

                    TextField("API 地址", text: $playback.settings.chkszBaseUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: playback.settings.chkszBaseUrl) { _ in playback.saveSettings() }

                    SecureField("个人 API Key (chksz_...)", text: $playback.settings.chkszApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: playback.settings.chkszApiKey) { _ in playback.saveSettings() }

                    Picker("网易云音质", selection: $playback.settings.chkszNetEaseLevel) {
                        ForEach(ChkszService.validNetEaseLevels, id: \.self) { lv in
                            Text(lv).tag(lv)
                        }
                    }
                    .onChange(of: playback.settings.chkszNetEaseLevel) { _ in playback.saveSettings() }

                    Picker("QQ / 酷狗音质", selection: $playback.settings.chkszQqKugouSize) {
                        ForEach(ChkszService.validQqKugouSizes, id: \.self) { sz in
                            Text(sz).tag(sz)
                        }
                    }
                    .onChange(of: playback.settings.chkszQqKugouSize) { _ in playback.saveSettings() }

                    Button {
                        testChksz()
                    } label: {
                        HStack {
                            if isTestingChksz { ProgressView().scaleEffect(0.8) }
                            Text("测试 ChKSz 连接")
                        }
                    }

                    if let cMsg = chkszMessage {
                        Text(cMsg)
                            .font(.caption)
                            .foregroundColor(cMsg.contains("成功") ? .green : .orange)
                    }
                }

                Section("本地文件管理") {
                    Button {
                        Task { await library.scanDocumentsDirectory() }
                    } label: {
                        Label("立即扫描应用文件目录", systemImage: "arrow.clockwise")
                    }

                    if let status = library.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("爱思助手传歌与自签说明") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. 电脑打开爱思助手 → 应用游戏 → 找到 LuminaLyrics → 点「文件共享」。")
                        Text("2. 把 MP3 / FLAC / M4A / WAV 和同名 .lrc / .ttml / .yrc / .qrc 歌词拖入目录即可，App 会自动识别并保留。")
                        Text("3. 免费个人 Apple ID 签名有效期为 7 天，7 天后用爱思助手直接覆盖续签，曲库与收藏记录都会保留不会丢失。")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("设置")
        }
    }

    private func testSubsonic() {
        isTesting = true
        Task {
            defer { isTesting = false }
            let (_, msg) = await SubsonicService.shared.testConnection(
                serverUrl: playback.settings.subsonicServerUrl,
                username: playback.settings.subsonicUsername,
                password: playback.settings.subsonicPassword
            )
            connectionMessage = msg
        }
    }

    private func syncSubsonic() {
        isSyncing = true
        Task {
            defer { isSyncing = false }
            do {
                let tracks = try await SubsonicService.shared.fetchTracks(settings: playback.settings)
                library.subsonicTracks = tracks
                connectionMessage = "已同步云端歌曲 \(tracks.count) 首"
            } catch {
                connectionMessage = "同步失败：\(error.localizedDescription)"
            }
        }
    }

    private func testChksz() {
        isTestingChksz = true
        Task {
            defer { isTestingChksz = false }
            let (_, msg, _) = await ChkszService.shared.testConnection(
                baseUrl: playback.settings.chkszBaseUrl,
                apiKey: playback.settings.chkszApiKey
            )
            chkszMessage = msg
        }
    }
}
