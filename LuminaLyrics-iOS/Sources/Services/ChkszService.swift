import Foundation

enum ChkszPlatform: String, CaseIterable, Identifiable {
    case netEase = "163"
    case qq = "qq"
    case kugou = "kugou"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .netEase: return "网易云"
        case .qq: return "QQ 音乐"
        case .kugou: return "酷狗"
        }
    }

    static func parse(_ key: String?) -> ChkszPlatform {
        switch (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "qq": return .qq
        case "kugou": return .kugou
        default: return .netEase
        }
    }
}

struct ChkszQuotaInfo {
    var rateLimitPerMinute: Int?
    var freeRemaining: Int?
    var paidRemaining: Int?
    var retryAfterSeconds: Int?

    var summary: String {
        var parts: [String] = []
        if let freeRemaining {
            parts.append("免费剩余 \(freeRemaining)")
        }
        if let paidRemaining {
            parts.append("付费剩余 \(paidRemaining)")
        }
        return parts.joined(separator: " · ")
    }
}

struct ChkszResolvedStream {
    let audioUrl: String
    let title: String
    let artist: String
    let album: String
    let coverUrl: String?
    let rawLrc: String?
    let duration: TimeInterval
    let bitrate: Int
    let format: String
}

struct ChkszPlaylistResult {
    let id: String
    let name: String
    let creator: String
    let coverUrl: String?
    let trackCount: Int
    let tracks: [Track]
}

final class ChkszService {
    static let shared = ChkszService()

    static let validNetEaseLevels = ["jymaster", "sky", "jyeffect", "hires", "lossless", "exhigh", "standard"]
    static let validQqKugouSizes = ["master", "hires", "flac", "320k", "128k"]

    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private static let digitsRegex = try! NSRegularExpression(pattern: #"^\d+$"#)
    private static let playlistIdRegex = try! NSRegularExpression(pattern: #"(?:[?#&/]|^)playlist/(\d+)|(?:[?#&]|^)id=(\d+)"#, options: .caseInsensitive)

    private let apiSession: URLSession
    private let playlistSession: URLSession

    private init() {
        let apiCfg = URLSessionConfiguration.default
        apiCfg.timeoutIntervalForRequest = 20
        apiCfg.timeoutIntervalForResource = 25
        self.apiSession = URLSession(configuration: apiCfg)

        let plCfg = URLSessionConfiguration.default
        plCfg.timeoutIntervalForRequest = 45
        plCfg.timeoutIntervalForResource = 55
        self.playlistSession = URLSession(configuration: plCfg)
    }

    static func normalizeBaseUrl(_ raw: String?) -> String {
        var trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.isEmpty { return "https://api.chksz.com" }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }
        return trimmed
    }

    static func encodeQueryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? value
    }

    static func parseNetEasePlaylistId(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let ns = trimmed as NSString
        if digitsRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) != nil {
            return trimmed
        }
        if let m = playlistIdRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
            if m.range(at: 1).location != NSNotFound { return ns.substring(with: m.range(at: 1)) }
            if m.range(at: 2).location != NSNotFound { return ns.substring(with: m.range(at: 2)) }
        }
        return nil
    }

    // MARK: - Connection Test

    func testConnection(baseUrl: String?, apiKey: String?) async -> (Bool, String, ChkszQuotaInfo) {
        let cleanKey = (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            return (false, "请填写以 chksz_ 开头的个人 API Key", ChkszQuotaInfo())
        }

        let resp = await sendApiGet(
            session: apiSession,
            rawBaseUrl: baseUrl,
            pathAndQuery: "/api/163_search?keyword=%E6%99%B4%E5%A4%A9&limit=1&offset=0",
            apiKey: cleanKey
        )

        guard resp.ok else {
            let hint = cleanKey.hasPrefix("chksz_") ? "" : "（提示：API Key 通常以 chksz_ 开头）"
            return (false, "\(resp.error ?? "连接失败")\(hint)", resp.quota)
        }

        let msg = resp.quota.summary.isEmpty
            ? "连接成功！API Key 有效"
            : "连接成功！\(resp.quota.summary)"
        return (true, msg, resp.quota)
    }

    // MARK: - Search

    func search(
        settings: AppSettings,
        platform: ChkszPlatform,
        keyword: String,
        limit: Int = 20
    ) async -> (tracks: [Track], error: String?, quota: ChkszQuotaInfo) {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return ([], nil, ChkszQuotaInfo()) }

        let key = settings.chkszApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return ([], "未配置 ChKSz API Key，请先在「设置」中填写", ChkszQuotaInfo())
        }

        let clamped = max(1, min(40, limit))
        let encodedKw = Self.encodeQueryValue(kw)
        let path: String
        switch platform {
        case .qq:
            path = "/api/qq_music?msg=\(encodedKw)&num=\(clamped)"
        case .kugou:
            path = "/api/kugou_music?msg=\(encodedKw)"
        case .netEase:
            path = "/api/163_search?keyword=\(encodedKw)&limit=\(clamped)&offset=0"
        }

        let resp = await sendApiGet(session: apiSession, rawBaseUrl: settings.chkszBaseUrl, pathAndQuery: path, apiKey: key)
        guard resp.ok, let json = resp.json else {
            return ([], resp.error ?? "搜索失败", resp.quota)
        }

        if let bizError = businessError(from: json) {
            return ([], bizError, resp.quota)
        }

        let parsed: [Track]
        switch platform {
        case .qq:
            parsed = parseQqSearchResults(json, keyword: kw)
        case .kugou:
            parsed = parseKugouSearchResults(json, keyword: kw)
        case .netEase:
            parsed = parseNetEaseSearchResults(json, keyword: kw)
        }

        return (parsed, nil, resp.quota)
    }

    // MARK: - Resolve Online Audio Stream (No Local Save)

    func resolveTrack(
        settings: AppSettings,
        track: Track
    ) async -> (resolved: ChkszResolvedStream?, error: String?, quota: ChkszQuotaInfo) {
        let key = settings.chkszApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return (nil, "未配置 ChKSz API Key，请先在「设置」中填写", ChkszQuotaInfo())
        }

        let platform = ChkszPlatform.parse(track.chkszPlatform)
        let songId = (track.chkszSongId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kw = Self.encodeQueryValue(track.chkszSearchKeyword ?? track.title)
        let idx = max(1, track.chkszSearchIndex ?? 1)

        let path: String
        switch platform {
        case .netEase:
            let level = Self.validNetEaseLevels.contains(settings.chkszNetEaseLevel.lowercased())
                ? settings.chkszNetEaseLevel.lowercased()
                : "lossless"
            path = "/api/163_music?id=\(Self.encodeQueryValue(songId))&level=\(level)&type=json"
        case .qq:
            let size = Self.validQqKugouSizes.contains(settings.chkszQqKugouSize.lowercased())
                ? settings.chkszQqKugouSize.lowercased()
                : "flac"
            path = !songId.isEmpty
                ? "/api/qq_music?mid=\(Self.encodeQueryValue(songId))&size=\(size)"
                : "/api/qq_music?msg=\(kw)&n=\(idx)&size=\(size)"
        case .kugou:
            let size = Self.validQqKugouSizes.contains(settings.chkszQqKugouSize.lowercased())
                ? settings.chkszQqKugouSize.lowercased()
                : "flac"
            path = !songId.isEmpty
                ? "/api/kugou_music?id=\(Self.encodeQueryValue(songId))&size=\(size)"
                : "/api/kugou_music?msg=\(kw)&n=\(idx)&size=\(size)"
        }

        let resp = await sendApiGet(session: apiSession, rawBaseUrl: settings.chkszBaseUrl, pathAndQuery: path, apiKey: key)
        guard resp.ok, let json = resp.json else {
            return (nil, resp.error ?? "解析歌曲地址失败", resp.quota)
        }

        if let bizError = businessError(from: json) {
            return (nil, bizError, resp.quota)
        }

        let resolved: ChkszResolvedStream? = platform == .netEase
            ? parseNetEaseResolved(json, track: track)
            : parseQqOrKugouResolved(json, track: track)

        guard let resolved, !resolved.audioUrl.isEmpty else {
            let msg = nonEmptyString(json, keys: ["msg", "message"]) ?? "未返回可用的在线播放地址"
            return (nil, msg, resp.quota)
        }

        return (resolved, nil, resp.quota)
    }

    // MARK: - NetEase Lyrics (Word-by-Word + Translation)

    func fetchNetEaseLyrics(settings: AppSettings, songId: String) async -> LyricDocument? {
        let key = settings.chkszApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanId = songId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !cleanId.isEmpty else { return nil }

        let path = "/api/163_lyric?id=\(Self.encodeQueryValue(cleanId))"
        let resp = await sendApiGet(session: apiSession, rawBaseUrl: settings.chkszBaseUrl, pathAndQuery: path, apiKey: key)
        guard resp.ok, let json = resp.json, businessError(from: json) == nil else { return nil }

        let dataObj = (json["data"] as? [String: Any]) ?? json
        let yrc = dataObj["yrc"] as? String ?? ""
        let ytlrc = dataObj["ytlrc"] as? String ?? ""
        let yromalrc = dataObj["yromalrc"] as? String ?? ""
        let lrc = dataObj["lrc"] as? String ?? ""
        let tlyric = dataObj["tlyric"] as? String ?? ""
        let romalrc = dataObj["romalrc"] as? String ?? ""

        if !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var yrcDoc = LyricParser.parseYRC(yrc)
            if yrcDoc.lines.contains(where: { $0.hasWordTiming }) {
                let transLines = parseAuxTimedLines(!ytlrc.isEmpty ? ytlrc : tlyric)
                attachAuxiliaryLines(to: &yrcDoc.lines, aux: transLines, toleranceSec: 0.6, isTranslation: true)
                let romanLines = parseAuxTimedLines(!yromalrc.isEmpty ? yromalrc : romalrc)
                attachAuxiliaryLines(to: &yrcDoc.lines, aux: romanLines, toleranceSec: 0.6, isTranslation: false)
                return yrcDoc
            }
        }

        var lrcDoc = LyricParser.parseLRC(lrc)
        guard !lrcDoc.lines.isEmpty else { return nil }
        let transLines = parseAuxTimedLines(tlyric)
        attachAuxiliaryLines(to: &lrcDoc.lines, aux: transLines, toleranceSec: 0.4, isTranslation: true)
        let romanLines = parseAuxTimedLines(romalrc)
        attachAuxiliaryLines(to: &lrcDoc.lines, aux: romanLines, toleranceSec: 0.4, isTranslation: false)
        return lrcDoc
    }

    // MARK: - NetEase Playlist

    func fetchNetEasePlaylist(settings: AppSettings, idOrUrl: String) async -> (playlist: ChkszPlaylistResult?, error: String?, quota: ChkszQuotaInfo) {
        let key = settings.chkszApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return (nil, "未配置 ChKSz API Key，请先在「设置」中填写", ChkszQuotaInfo())
        }
        guard let playlistId = Self.parseNetEasePlaylistId(idOrUrl) else {
            return (nil, "请输入有效的网易云歌单 ID 或歌单链接", ChkszQuotaInfo())
        }

        let path = "/api/163_playlist?id=\(Self.encodeQueryValue(playlistId))"
        let resp = await sendApiGet(session: playlistSession, rawBaseUrl: settings.chkszBaseUrl, pathAndQuery: path, apiKey: key)
        guard resp.ok, let json = resp.json else {
            return (nil, resp.error ?? "读取歌单失败", resp.quota)
        }
        if let bizError = businessError(from: json) {
            return (nil, bizError, resp.quota)
        }

        let plObj = locatePlaylistObject(json)
        let name = nonEmptyString(plObj, keys: ["name", "title"]) ?? "网易云歌单 \(playlistId)"
        let cover = normalizeImageURL(nonEmptyString(plObj, keys: ["coverImgUrl", "cover", "pic", "picUrl"]))

        var creator = ""
        if let cObj = plObj["creator"] as? [String: Any] {
            creator = nonEmptyString(cObj, keys: ["nickname", "name"]) ?? ""
        } else if let cStr = plObj["creator"] as? String {
            creator = cStr
        }

        let trackArray = findArray(plObj, keys: ["tracks", "songs", "list"])
            ?? findArray(json, keys: ["tracks", "songs", "list"])
            ?? []
        var tracks: [Track] = []
        for (i, item) in trackArray.enumerated() {
            if let mapped = parseNetEaseTrackItem(item, index: i + 1, keyword: "") {
                tracks.append(mapped)
            }
        }

        let rawCount = intValue(plObj, keys: ["trackCount", "count"])
        let result = ChkszPlaylistResult(
            id: playlistId,
            name: name,
            creator: creator,
            coverUrl: cover,
            trackCount: rawCount > 0 ? rawCount : tracks.count,
            tracks: tracks
        )
        return (result, nil, resp.quota)
    }

    // MARK: - HTTP Transport

    private func sendApiGet(
        session: URLSession,
        rawBaseUrl: String?,
        pathAndQuery: String,
        apiKey: String
    ) async -> (ok: Bool, json: [String: Any]?, statusCode: Int, error: String?, quota: ChkszQuotaInfo) {
        let baseUrl = Self.normalizeBaseUrl(rawBaseUrl)
        let sep = pathAndQuery.contains("?") ? "&" : "?"
        let fullUrlStr = "\(baseUrl)\(pathAndQuery)\(sep)apikey=\(Self.encodeQueryValue(apiKey))"
        guard let url = URL(string: fullUrlStr) else {
            return (false, nil, 0, "无效的 API 地址：\(baseUrl)", ChkszQuotaInfo())
        }

        var lastQuota = ChkszQuotaInfo()
        for attempt in 0..<2 {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("LuminaLyrics-iOS/1.1", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await session.data(for: request)
                let httpResp = response as? HTTPURLResponse
                let code = httpResp?.statusCode ?? 0
                let quota = extractQuotaHeaders(httpResp)
                lastQuota = quota

                if code == 429, attempt == 0, let retry = quota.retryAfterSeconds, retry >= 1, retry <= 10 {
                    try? await Task.sleep(nanoseconds: UInt64(retry) * 1_000_000_000)
                    continue
                }

                let parsedJson = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                guard (200..<300).contains(code) else {
                    let apiMsg = parsedJson.flatMap { nonEmptyString($0, keys: ["msg", "message", "error"]) }
                        ?? String(data: data.prefix(180), encoding: .utf8)
                        ?? ""
                    return (false, parsedJson, code, formatHttpError(code: code, apiMsg: apiMsg, retry: quota.retryAfterSeconds), quota)
                }

                return (true, parsedJson, code, nil, quota)
            } catch {
                return (false, nil, 0, "网络请求失败：\(error.localizedDescription)", lastQuota)
            }
        }
        return (false, nil, 429, "触发速率限制 (429)，请稍后再试", lastQuota)
    }

    private func extractQuotaHeaders(_ resp: HTTPURLResponse?) -> ChkszQuotaInfo {
        guard let headers = resp?.allHeaderFields else { return ChkszQuotaInfo() }
        func headerInt(_ target: String) -> Int? {
            for (k, v) in headers {
                if "\(k)".caseInsensitiveCompare(target) == .orderedSame {
                    return Int("\(v)".trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
            return nil
        }
        return ChkszQuotaInfo(
            rateLimitPerMinute: headerInt("X-RateLimit-Limit"),
            freeRemaining: headerInt("X-Quota-Free-Remaining"),
            paidRemaining: headerInt("X-Quota-Paid-Remaining"),
            retryAfterSeconds: headerInt("Retry-After")
        )
    }

    private func formatHttpError(code: Int, apiMsg: String, retry: Int?) -> String {
        let detail = apiMsg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "无详细信息" : apiMsg
        switch code {
        case 400: return "请求参数错误 (400)：\(detail)"
        case 401: return "API Key 无效或未登录 (401)：\(detail)"
        case 402: return "今日额度已用尽 (402)：\(detail)"
        case 403: return "账户或 IP 受限 (403)：\(detail)"
        case 404: return "接口或资源不存在 (404)：\(detail)"
        case 429:
            let wait = (retry ?? 0) > 0 ? "（请 \(retry!) 秒后重试）" : ""
            return "触发速率限制 (429)：\(detail)\(wait)"
        case 503: return "服务暂时不可用 (503)：\(detail)"
        default: return "接口异常 (\(code))：\(detail)"
        }
    }

    private func businessError(from root: [String: Any]) -> String? {
        if let codeVal = root["code"] {
            let codeInt = (codeVal as? Int) ?? Int("\(codeVal)".trimmingCharacters(in: .whitespaces))
            if let codeInt, codeInt != 200 && codeInt != 0 {
                return nonEmptyString(root, keys: ["msg", "message", "error"]) ?? "服务端返回错误码 \(codeInt)"
            }
        }
        return nil
    }

    // MARK: - JSON Parsing Helpers

    private func parseNetEaseSearchResults(_ root: [String: Any], keyword: String) -> [Track] {
        var array: [[String: Any]]?
        if let arr = root["data"] as? [[String: Any]] {
            array = arr
        } else if let dataObj = root["data"] as? [String: Any] {
            array = findArray(dataObj, keys: ["songs", "list", "tracks"])
        } else if let resultObj = root["result"] as? [String: Any] {
            array = findArray(resultObj, keys: ["songs", "list"])
        }
        if array == nil {
            array = findArray(root, keys: ["songs", "list", "tracks"])
        }
        guard let songs = array else { return [] }
        return songs.enumerated().compactMap { parseNetEaseTrackItem($0.element, index: $0.offset + 1, keyword: keyword) }
    }

    private func parseNetEaseTrackItem(_ item: [String: Any], index: Int, keyword: String) -> Track? {
        let id = stringValue(item, keys: ["id"])
        guard !id.isEmpty else { return nil }

        let title = nonEmptyString(item, keys: ["name", "title"]) ?? "未知曲目"
        let artist = extractNetEaseArtists(item)
        let album = extractNetEaseAlbum(item)
        let cover = normalizeImageURL(extractNetEaseCover(item))
        var duration = doubleValue(item, keys: ["dt", "duration"])
        if duration > 10000 { duration /= 1000.0 }

        return Track(
            id: "chksz_163_\(id)",
            source: .chksz,
            chkszPlatform: "163",
            chkszSongId: id,
            chkszSearchKeyword: keyword,
            chkszSearchIndex: index,
            remoteCoverUrl: cover,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            formatBadge: "网易云"
        )
    }

    private func extractNetEaseArtists(_ item: [String: Any]) -> String {
        for key in ["ar", "artists"] {
            if let arr = item[key] as? [[String: Any]] {
                let names = arr.compactMap { nonEmptyString($0, keys: ["name", "title"]) }
                if !names.isEmpty { return names.joined(separator: " / ") }
            } else if let strArr = item[key] as? [String], !strArr.isEmpty {
                return strArr.joined(separator: " / ")
            }
        }
        return nonEmptyString(item, keys: ["artist", "singer", "ar_name", "artists"]) ?? "未知歌手"
    }

    private func extractNetEaseAlbum(_ item: [String: Any]) -> String {
        for key in ["al", "album"] {
            if let alObj = item[key] as? [String: Any],
               let name = nonEmptyString(alObj, keys: ["name", "title"]) {
                return name
            } else if let s = item[key] as? String, !s.isEmpty {
                return s
            }
        }
        return nonEmptyString(item, keys: ["al_name", "albumName"]) ?? "未知专辑"
    }

    private func extractNetEaseCover(_ item: [String: Any]) -> String? {
        for key in ["al", "album"] {
            if let alObj = item[key] as? [String: Any],
               let pic = nonEmptyString(alObj, keys: ["picUrl", "cover", "pic"]) {
                return pic
            }
        }
        return nonEmptyString(item, keys: ["picUrl", "cover", "pic"])
    }

    private func parseQqSearchResults(_ root: [String: Any], keyword: String) -> [Track] {
        guard let list = findArray(root, keys: ["list", "data"]) else { return [] }
        return list.enumerated().map { idx, item in
            let n = max(1, intValue(item, keys: ["n"]) > 0 ? intValue(item, keys: ["n"]) : (idx + 1))
            let mid = stringValue(item, keys: ["mid", "id"])
            let title = nonEmptyString(item, keys: ["name", "title"]) ?? "未知曲目"
            let singer = nonEmptyString(item, keys: ["singer", "artist"]) ?? "未知歌手"
            let album = nonEmptyString(item, keys: ["album"]) ?? "未知专辑"
            let cover = normalizeImageURL(nonEmptyString(item, keys: ["cover", "pic", "picUrl"]))
            let trackId = mid.isEmpty ? "chksz_qq_\(keyword.hashValue)_\(n)" : "chksz_qq_\(mid)"

            return Track(
                id: trackId,
                source: .chksz,
                chkszPlatform: "qq",
                chkszSongId: mid,
                chkszSearchKeyword: keyword,
                chkszSearchIndex: n,
                remoteCoverUrl: cover,
                title: title,
                artist: singer,
                album: album,
                duration: 0,
                formatBadge: "QQ音乐"
            )
        }
    }

    private func parseKugouSearchResults(_ root: [String: Any], keyword: String) -> [Track] {
        guard let list = findArray(root, keys: ["list", "data"]) else { return [] }
        return list.enumerated().map { idx, item in
            let n = max(1, intValue(item, keys: ["n"]) > 0 ? intValue(item, keys: ["n"]) : (idx + 1))
            let sid = stringValue(item, keys: ["id"])
            let title = nonEmptyString(item, keys: ["name", "title"]) ?? "未知曲目"
            let singer = nonEmptyString(item, keys: ["singer", "artist"]) ?? "未知歌手"
            let album = nonEmptyString(item, keys: ["album"]) ?? "未知专辑"
            let dur = parseDurationValue(item, keys: ["duration", "interval"])
            let cover = normalizeImageURL(nonEmptyString(item, keys: ["cover", "pic", "picUrl"]))
            let trackId = sid.isEmpty ? "chksz_kg_\(keyword.hashValue)_\(n)" : "chksz_kg_\(sid)"

            return Track(
                id: trackId,
                source: .chksz,
                chkszPlatform: "kugou",
                chkszSongId: sid,
                chkszSearchKeyword: keyword,
                chkszSearchIndex: n,
                remoteCoverUrl: cover,
                title: title,
                artist: singer,
                album: album,
                duration: dur,
                formatBadge: "酷狗"
            )
        }
    }

    private func parseNetEaseResolved(_ root: [String: Any], track: Track) -> ChkszResolvedStream? {
        var obj = root
        if let arr = root["data"] as? [[String: Any]], let first = arr.first {
            obj = first
        } else if let dataObj = root["data"] as? [String: Any] {
            obj = dataObj
        }
        guard let url = nonEmptyString(obj, keys: ["url"]) else { return nil }
        var br = intValue(obj, keys: ["br", "bitrate"])
        if br > 10000 { br /= 1000 }
        var dur = doubleValue(obj, keys: ["duration", "dt", "interval"])
        if dur > 10000 { dur /= 1000.0 }

        return ChkszResolvedStream(
            audioUrl: url,
            title: nonEmptyString(obj, keys: ["name", "title"]) ?? track.title,
            artist: nonEmptyString(obj, keys: ["ar_name", "artist", "singer"]) ?? track.artist,
            album: nonEmptyString(obj, keys: ["al_name", "album"]) ?? track.album,
            coverUrl: normalizeImageURL(nonEmptyString(obj, keys: ["pic", "cover", "picUrl"])) ?? track.remoteCoverUrl,
            rawLrc: nil,
            duration: dur > 0 ? dur : track.duration,
            bitrate: br,
            format: nonEmptyString(obj, keys: ["type", "format", "level"]) ?? ""
        )
    }

    private func parseQqOrKugouResolved(_ root: [String: Any], track: Track) -> ChkszResolvedStream? {
        var obj = root
        if nonEmptyString(obj, keys: ["url"]) == nil, let dataObj = root["data"] as? [String: Any] {
            obj = dataObj
        }
        guard let url = nonEmptyString(obj, keys: ["url"]) else { return nil }
        var br = intValue(obj, keys: ["bitrate", "br"])
        if br > 10000 { br /= 1000 }
        let dur = parseDurationValue(obj, keys: ["interval", "duration"])

        return ChkszResolvedStream(
            audioUrl: url,
            title: nonEmptyString(obj, keys: ["name", "title"]) ?? track.title,
            artist: nonEmptyString(obj, keys: ["singer", "artist"]) ?? track.artist,
            album: nonEmptyString(obj, keys: ["album"]) ?? track.album,
            coverUrl: normalizeImageURL(nonEmptyString(obj, keys: ["cover", "pic", "picUrl"])) ?? track.remoteCoverUrl,
            rawLrc: nonEmptyString(obj, keys: ["lrc"]),
            duration: dur > 0 ? dur : track.duration,
            bitrate: br,
            format: nonEmptyString(obj, keys: ["format", "type"]) ?? ""
        )
    }

    private func locatePlaylistObject(_ root: [String: Any]) -> [String: Any] {
        if let pl = root["playlist"] as? [String: Any] { return pl }
        if let dataObj = root["data"] as? [String: Any] {
            if let nested = dataObj["playlist"] as? [String: Any] { return nested }
            return dataObj
        }
        return root
    }

    // MARK: - Auxiliary Bilingual Lyric Attaching

    private static let yrcLineTagRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
    private static let yrcWordStripRegex = try! NSRegularExpression(pattern: #"\(\d+,\d+(?:,\d+)?\)"#)

    private func parseAuxTimedLines(_ raw: String) -> [(time: TimeInterval, text: String)] {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let doc = LyricParser.parseLRC(raw)
        if doc.isSynced && !doc.lines.isEmpty {
            return doc.lines.compactMap { line in
                let t = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : (line.startTime, t)
            }
        }

        var results: [(TimeInterval, String)] = []
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("{") else { continue }
            let ns = trimmed as NSString
            guard let m = Self.yrcLineTagRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                  let ms = Double(ns.substring(with: m.range(at: 1))) else { continue }
            let rawBody = ns.substring(with: m.range(at: 3))
            let cleanBody = Self.yrcWordStripRegex.stringByReplacingMatches(
                in: rawBody,
                range: NSRange(location: 0, length: (rawBody as NSString).length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanBody.isEmpty {
                results.append((max(0, ms / 1000.0), cleanBody))
            }
        }
        return results.sorted { $0.0 < $1.0 }
    }

    private func attachAuxiliaryLines(
        to targetLines: inout [LyricLine],
        aux: [(time: TimeInterval, text: String)],
        toleranceSec: Double,
        isTranslation: Bool
    ) {
        guard !targetLines.isEmpty, !aux.isEmpty else { return }
        for (auxTime, auxText) in aux {
            var bestIdx = -1
            var bestDiff = Double.greatestFiniteMagnitude
            for i in targetLines.indices {
                let already = isTranslation
                    ? !(targetLines[i].translation?.isEmpty ?? true)
                    : !(targetLines[i].transliteration?.isEmpty ?? true)
                if already { continue }
                let diff = abs(targetLines[i].startTime - auxTime)
                if diff <= toleranceSec && diff < bestDiff {
                    bestDiff = diff
                    bestIdx = i
                }
            }
            if bestIdx >= 0 {
                if isTranslation {
                    targetLines[bestIdx].translation = auxText
                } else {
                    targetLines[bestIdx].transliteration = auxText
                }
            }
        }
    }

    // MARK: - Primitive JSON Extractors

    private func findArray(_ obj: [String: Any], keys: [String]) -> [[String: Any]]? {
        for key in keys {
            if let arr = obj[key] as? [[String: Any]] {
                return arr
            }
        }
        return nil
    }

    private func stringValue(_ obj: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let val = obj[key] {
                if let s = val as? String { return s }
                if let n = val as? NSNumber { return n.stringValue }
            }
        }
        return ""
    }

    private func nonEmptyString(_ obj: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let val = obj[key] {
                let str: String?
                if let s = val as? String { str = s }
                else if let n = val as? NSNumber { str = n.stringValue }
                else { str = nil }
                if let trimmed = str?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }

    private func intValue(_ obj: [String: Any], keys: [String]) -> Int {
        for key in keys {
            if let n = obj[key] as? Int { return n }
            if let s = obj[key] as? String, let parsed = Int(s.trimmingCharacters(in: .whitespaces)) { return parsed }
        }
        return 0
    }

    private func doubleValue(_ obj: [String: Any], keys: [String]) -> Double {
        for key in keys {
            if let d = obj[key] as? Double { return d }
            if let i = obj[key] as? Int { return Double(i) }
            if let s = obj[key] as? String, let parsed = Double(s.trimmingCharacters(in: .whitespaces)) { return parsed }
        }
        return 0
    }

    private func parseDurationValue(_ obj: [String: Any], keys: [String]) -> TimeInterval {
        for key in keys {
            guard let val = obj[key] else { continue }
            if let d = val as? Double { return d > 10000 ? d / 1000.0 : d }
            if let i = val as? Int {
                let d = Double(i)
                return d > 10000 ? d / 1000.0 : d
            }
            if let s = val as? String {
                let trimmed = s.trimmingCharacters(in: .whitespaces)
                if let d = Double(trimmed) { return d > 10000 ? d / 1000.0 : d }
                let parts = trimmed.split(separator: ":").compactMap { Double($0) }
                if parts.count == 2 { return parts[0] * 60 + parts[1] }
                if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
            }
        }
        return 0
    }

    private func normalizeImageURL(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("http://") {
            s = "https://" + s.dropFirst(7)
        }
        return s
    }
}
