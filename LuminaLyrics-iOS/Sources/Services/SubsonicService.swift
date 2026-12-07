import CryptoKit
import Foundation

final class SubsonicService {
    static let shared = SubsonicService()

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: cfg)
    }

    static func normalizeBaseUrl(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty else { return "" }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        return trimmed
    }

    private func buildAuthQuery(username: String, password: String) -> String {
        let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let rawToken = password + salt
        let digest = Insecure.MD5.hash(data: Data(rawToken.utf8))
        let token = digest.map { String(format: "%02x", $0) }.joined()
        let encodedUser = username.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? username
        return "u=\(encodedUser)&t=\(token)&s=\(salt)&v=1.16.1&c=LuminaLyricsIOS&f=json"
    }

    private func endpointURL(serverUrl: String, username: String, password: String, endpoint: String, extra: String = "") -> URL? {
        let base = Self.normalizeBaseUrl(serverUrl)
        guard !base.isEmpty, !username.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let auth = buildAuthQuery(username: username, password: password)
        let suffix = extra.isEmpty ? auth : "\(auth)&\(extra)"
        return URL(string: "\(base)/rest/\(endpoint)?\(suffix)")
    }

    func testConnection(serverUrl: String, username: String, password: String) async -> (Bool, String) {
        guard let url = endpointURL(serverUrl: serverUrl, username: username, password: password, endpoint: "ping.view") else {
            return (false, "请填写有效的服务器地址和用户名")
        }
        do {
            let (data, _) = try await session.data(from: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let root = json["subsonic-response"] as? [String: Any] else {
                return (false, "服务器响应格式非标准 Subsonic 接口")
            }
            let status = (root["status"] as? String ?? "").lowercased()
            if status == "ok" {
                let type = root["type"] as? String ?? "Subsonic"
                let ver = root["serverVersion"] as? String ?? ""
                return (true, ver.isEmpty ? "连接成功（\(type)）" : "连接成功（\(type) \(ver)）")
            }
            if let err = root["error"] as? [String: Any], let msg = err["message"] as? String {
                return (false, "认证失败：\(msg)")
            }
            return (false, "服务器返回异常状态")
        } catch {
            return (false, "连接失败：\(error.localizedDescription)")
        }
    }

    func fetchTracks(settings: AppSettings, limit: Int = 200) async throws -> [Track] {
        guard let url = endpointURL(
            serverUrl: settings.subsonicServerUrl,
            username: settings.subsonicUsername,
            password: settings.subsonicPassword,
            endpoint: "search3.view",
            extra: "query=&artistCount=0&albumCount=0&songCount=\(limit)"
        ) else {
            return []
        }

        let (data, _) = try await session.data(from: url)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = json["subsonic-response"] as? [String: Any],
              let searchResult = root["searchResult3"] as? [String: Any],
              let songs = searchResult["song"] as? [[String: Any]] else {
            return []
        }

        return songs.compactMap { dict in
            guard let id = dict["id"] as? String else { return nil }
            let title = dict["title"] as? String ?? "未知歌曲"
            let artist = dict["artist"] as? String ?? "未知歌手"
            let album = dict["album"] as? String ?? "未知专辑"
            let duration = (dict["duration"] as? Double) ?? Double(dict["duration"] as? Int ?? 0)
            let suffix = (dict["suffix"] as? String ?? "MP3").uppercased()
            let bitRate = dict["bitRate"] as? Int ?? 0
            let badge = bitRate > 0 ? "\(suffix) · \(bitRate)k" : suffix
            let coverId = dict["coverArt"] as? String

            return Track(
                id: "subsonic_\(id)",
                source: .subsonic,
                subsonicId: id,
                coverArtId: coverId,
                title: title,
                artist: artist,
                album: album,
                duration: duration,
                formatBadge: badge
            )
        }
    }

    func streamURL(for track: Track, settings: AppSettings) -> URL? {
        guard let id = track.subsonicId else { return nil }
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? id
        return endpointURL(
            serverUrl: settings.subsonicServerUrl,
            username: settings.subsonicUsername,
            password: settings.subsonicPassword,
            endpoint: "stream.view",
            extra: "id=\(encodedId)"
        )
    }

    func coverArtURL(coverId: String, settings: AppSettings, size: Int = 512) -> URL? {
        let encodedId = coverId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? coverId
        return endpointURL(
            serverUrl: settings.subsonicServerUrl,
            username: settings.subsonicUsername,
            password: settings.subsonicPassword,
            endpoint: "getCoverArt.view",
            extra: "id=\(encodedId)&size=\(size)"
        )
    }

    func fetchLyrics(for track: Track, settings: AppSettings) async -> LyricDocument? {
        if let id = track.subsonicId,
           let url = endpointURL(
               serverUrl: settings.subsonicServerUrl,
               username: settings.subsonicUsername,
               password: settings.subsonicPassword,
               endpoint: "getLyricsBySongId.view",
               extra: "id=\(id)"
           ) {
            if let (data, _) = try? await session.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let root = json["subsonic-response"] as? [String: Any],
               let list = root["lyricsList"] as? [String: Any],
               let structured = (list["structuredLyrics"] as? [[String: Any]])?.first,
               let lineObjs = structured["line"] as? [[String: Any]], !lineObjs.isEmpty {
                var parsed: [LyricLine] = []
                for idx in lineObjs.indices {
                    let obj = lineObjs[idx]
                    let start = Double(obj["start"] as? Int ?? 0) / 1000.0
                    let nextStart = idx + 1 < lineObjs.count ? Double(lineObjs[idx + 1]["start"] as? Int ?? 0) / 1000.0 : start + 5.0
                    let text = (obj["value"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        parsed.append(LyricLine(startTime: start, endTime: max(start + 0.5, nextStart), text: text))
                    }
                }
                if !parsed.isEmpty {
                    let synced = structured["synced"] as? Bool ?? true
                    return LyricDocument(lines: parsed, sourceType: .lrc, isSynced: synced, embeddedOffsetMs: 0)
                }
            }
        }

        let artist = track.artist.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let title = track.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = endpointURL(
            serverUrl: settings.subsonicServerUrl,
            username: settings.subsonicUsername,
            password: settings.subsonicPassword,
            endpoint: "getLyrics.view",
            extra: "artist=\(artist)&title=\(title)"
        ),
           let (data, _) = try? await session.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let root = json["subsonic-response"] as? [String: Any],
           let lyricsObj = root["lyrics"] as? [String: Any],
           let value = lyricsObj["value"] as? String, !value.isEmpty {
            return LyricParser.parseAuto(value)
        }

        return nil
    }
}
