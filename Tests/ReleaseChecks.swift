// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation

// 실제 서비스와 앱 실행 없이 가사 조회 응답을 재현
final class LyricsFixtureProtocol: URLProtocol {
    static var response: (URLRequest) -> (Int, String) = { _ in (404, "{}") }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let agent = request.value(forHTTPHeaderField: "User-Agent") ?? ""
        precondition(agent.hasPrefix("LyricScreen/") && agent.contains("https://github.com/SonYoonho/LyricScreen"))
        let (code, body) = Self.response(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "Retry-After": "1"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func debugLog(_ message: String) {}

@main
struct ReleaseChecks {
    static func expect(_ value: Bool, _ message: String) {
        precondition(value, message)
    }

    static func main() async throws {
        let bar = CGRect(x: 3360, y: 655, width: 1512, height: 33)
        let other = CGRect(x: 2593, y: 3.5, width: 29, height: 24)
        let icon = CGRect(x: 4500, y: 657, width: 26, height: 25)
        expect(MenuBarIconBounds.reservedWidth(in: bar, icons: [bar, other], fallback: 420) == 420, "Wrong display or overlay cannot override the fallback")
        expect(MenuBarIconBounds.reservedWidth(in: bar, icons: [other, icon], fallback: 420) == 420, "A partial scan cannot reduce the safe inset")
        let crowdedIcon = CGRect(x: 3990, y: 657, width: 26, height: 25)
        expect(MenuBarIconBounds.reservedWidth(in: bar, icons: [icon, crowdedIcon], fallback: 420) == 894, "Crowded menu bars can need more than half the screen")
        expect(SongDTO.parseLyrics("\u{FEFF}  [00:02]Hello")[2000] == "Hello", "Ignore BOM and leading spaces")
        let repeated = SongDTO.parseLyrics("[ar: Singer]\r\n[00:01.25][00:02.500]Hello [again]\r\n[00:03]Bye")
        expect(repeated.count == 3, "Repeated timestamps must expand into separate lines")
        expect(repeated[1250] == "Hello [again]" && repeated[2500] == "Hello [again]", "Lyric brackets must remain intact")
        expect(repeated[3000] == "Bye", "Whole-second LRC must parse")
        for input in ["00:01.x", "-1:01", "00:60", "00:01.1234", "ar: Singer", "999999999999999999:59", "00:01."] {
            expect(SongDTO.convertTimeToMilliseconds(input) == nil, "Invalid timestamp accepted: \(input)")
        }
        expect(SongDTO.convertTimeToMilliseconds("01:02.3") == 62300, "Tenths must convert to milliseconds")

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LyricsFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let service = LRCLIBService(session: session)

        LyricsFixtureProtocol.response = { request in
            request.url?.path == "/api/get" ? (404, "{}") : (200, "[]")
        }
        do {
            _ = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
            preconditionFailure("Missing lyrics must fail")
        } catch LyricsLookupError.notFound {}

        LyricsFixtureProtocol.response = { _ in (503, "{}") }
        do {
            _ = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
            preconditionFailure("An unavailable server must fail")
        } catch LyricsLookupError.unavailable {}

        let limitedAt = Date()
        let distant = #"[{"trackName":"Example","artistName":"Singer","duration":800,"syncedLyrics":"[00:01]Wrong version"}]"#
        LyricsFixtureProtocol.response = { request in
            request.url?.path == "/api/get" ? (404, "{}") : (200, distant)
        }
        do {
            _ = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
            preconditionFailure("A search result outside the duration tolerance must be rejected")
        } catch LyricsLookupError.notFound {}

        expect(Date().timeIntervalSince(limitedAt) >= 1, "Retry-After must apply across lookups")
        let plain = #"{"trackName":"Example","artistName":"Singer","duration":200,"plainLyrics":"A plain line"}"#
        let synced = #"[{"trackName":"Example","artistName":"Singer","duration":200,"syncedLyrics":"[00:01]A synced line"}]"#
        LyricsFixtureProtocol.response = { request in
            request.url?.path == "/api/get" ? (200, plain) : (200, synced)
        }
        let preferred = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
        expect(preferred.syncedLyrics == "[00:01]A synced line", "Synced search must beat a plain exact match")
        let noArtist = try await service.fetchLyrics(title: "Example", artist: "", duration: 200)
        expect(noArtist.syncedLyrics != nil, "An empty artist must still allow title search")

        let malformed = #"{"trackName":"Example","artistName":"Singer","duration":200,"syncedLyrics":"[00:01.x]Invalid","plainLyrics":"Fallback text"}"#
        LyricsFixtureProtocol.response = { request in
            request.url?.path == "/api/get" ? (200, malformed) : (200, "[]")
        }
        let fallback = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
        expect(fallback.plainLyrics == "Fallback text", "Malformed LRC should preserve the plain fallback")

        LyricsFixtureProtocol.response = { request in
            request.url?.path == "/api/get" ? (200, plain) : (429, "{}")
        }
        let partial = try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
        expect(partial.searchIncomplete && partial.plainLyrics != nil, "Rate limit is not proof of missing synced lyrics")

        LyricsFixtureProtocol.response = { request in
            expect(request.url?.absoluteString.contains("%2B") == true, "Keep plus signs in song names")
            return request.url?.path == "/api/get" ? (200, #"{"instrumental":true}"#) : (200, "[]")
        }
        let instrumental = try await service.fetchLyrics(title: "A+B", artist: "Singer", duration: 200)
        expect(instrumental.instrumental == true, "Distinguish instrumentals from missing records")

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.fetchLyrics(title: "Example", artist: "Singer", duration: 200)
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancellation must propagate")
        } catch is CancellationError {}

        print("PASS: icon bounds, User-Agent, Retry-After, partial outage, LRC validation, repeated timestamps, lookup errors, duration filtering, synced preference, empty artist, plain fallback, cancellation")
    }
}
