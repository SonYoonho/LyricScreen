// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation

enum LyricsLookupError: Error {
    case notFound
    case unavailable
}

actor LRCLIBService {
    static let shared = LRCLIBService()
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    private var nextRequest = Date.distantPast
    private static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "LyricScreen/\(version) (https://github.com/SonYoonho/LyricScreen; https://github.com/SonYoonho)"
    }()

    private func requestData(_ url: URL) async throws -> Data {
        // 곡을 넘겨도 같은 서비스의 요청 간격과 서버가 지정한 대기 시간을 지킨다
        while nextRequest.timeIntervalSinceNow > 0 {
            try await Task.sleep(for: .seconds(min(30, max(0, nextRequest.timeIntervalSinceNow))))
        }
        try Task.checkCancellation()
        nextRequest = Date().addingTimeInterval(0.3)
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        nextRequest = max(nextRequest, Date().addingTimeInterval(0.25))
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            guard http.mimeType == "application/json" else { throw URLError(.badServerResponse) }
            return data
        case 404: throw LyricsLookupError.notFound
        case 429, 503:
            let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 5
            let resume = Date().addingTimeInterval(max(0, delay) + Double.random(in: 0.2...0.5))
            nextRequest = max(nextRequest, resume)
            throw LyricsLookupError.unavailable
        default: throw URLError(.badServerResponse)
        }
    }

    func fetchLyrics(title: String, artist: String, duration: TimeInterval? = nil) async throws -> LRCLIBResponse {
        let base = canonicalTitle(title)
        let cleanTitle = base.isEmpty ? title : base
        let artists = artistQueryCandidates(from: artist)
        let titles = comparisonKey(title) == cleanTitle ? [title] : [title, cleanTitle]
        var plain: LRCLIBResponse?
        var instrumental: LRCLIBResponse?
        var incomplete = false

        // 정확한 동기화 가사가 나오면 남은 후보에 대한 요청은 보내지 않는다
        lookup: for candidate in artists.isEmpty ? [""] : artists {
            let exactTitles = candidate.isEmpty ? [] : titles
            for index in 0...exactTitles.count {
                try Task.checkCancellation()
                do {
                    let result: LRCLIBResponse
                    if index < exactTitles.count {
                        result = try await _fetch(title: exactTitles[index], artist: candidate, duration: duration)
                    } else {
                        let query = "\(cleanTitle) \(candidate)".trimmingCharacters(in: .whitespaces)
                        result = try await _search(query: query, duration: duration,
                                                   titleMustContain: cleanTitle, artistMustMatch: artist)
                    }
                    try Task.checkCancellation()
                    if hasSynced(result) { return result }
                    if hasLyrics(result) {
                        if plain == nil { plain = result }
                    } else if result.instrumental == true && index == 0 && candidate == artists.first {
                        instrumental = result
                    }
                } catch LyricsLookupError.notFound {
                    continue
                } catch {
                    try Task.checkCancellation()
                    incomplete = true
                    if error is LyricsLookupError { break lookup }
                    if let networkError = error as? URLError, networkError.code != .badServerResponse {
                        break lookup
                    }
                }
            }
        }
        try Task.checkCancellation()
        if var plain {
            plain.searchIncomplete = incomplete
            return plain
        }
        if !incomplete, let instrumental { return instrumental }
        throw incomplete ? LyricsLookupError.unavailable : LyricsLookupError.notFound
    }

    // MARK: - 문자열 정규화

    /// 다중 아티스트 표기에서 대표(첫 번째) 아티스트만 추출
    /// 예: "BE′O 및 Paul Blanco" → "BE'O", "A, B" → "A", "A & B" → "A"
    private func primaryArtist(from artist: String) -> String {
        var result = normalizeApostrophes(artist)
        let joiners = [" 및 ", ",", " & ", " x ", " feat", " ft.", " with "]
        for joiner in joiners {
            if let range = result.range(of: joiner, options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// GET·search 조회에 쓸 아티스트 후보 목록 (순서 유지·중복 제거).
    /// 대표 아티스트를 기준으로 원본 / 괄호 밖(한글) / 괄호 안(로마자) 세 형태를 뽑는다.
    /// 예: "코드 쿤스트(CODE KUNST)" → ["코드 쿤스트(CODE KUNST)", "코드 쿤스트", "CODE KUNST"].
    /// LRCLIB 등록 표기가 한글일 수도 로마자일 수도 있어 모두 후보로 둬야 놓치지 않는다.
    private func artistQueryCandidates(from artist: String) -> [String] {
        let primary = primaryArtist(from: artist)
        var candidates = [primary]

        let outside = primary
            .replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !outside.isEmpty { candidates.append(outside) }

        if let range = primary.range(of: "\\(([^)]*)\\)", options: .regularExpression) {
            let inside = primary[range].trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            if !inside.isEmpty { candidates.append(inside) }
        }

        var seen = Set<String>()
        return candidates.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 플레이어 메타데이터의 특수 어퍼스트로피(′ ’ ‘)를 표준 문자로 통일
    private func normalizeApostrophes(_ value: String) -> String {
        value.replacingOccurrences(of: "′", with: "'")
             .replacingOccurrences(of: "’", with: "'")
             .replacingOccurrences(of: "‘", with: "'")
    }

    /// 제목 비교용 키 (대소문자·어퍼스트로피 차이 무시)
    private func comparisonKey(_ value: String) -> String {
        normalizeApostrophes(value).lowercased()
    }

    /// 실제로 표시할 가사(싱크 또는 일반)가 들어있는 응답인지.
    /// LRCLIB에는 같은 곡이 가사 없는 버전(미등록·연주곡)으로도 등록돼 있어,
    /// 정확 매치가 성공해도 가사가 없으면 다음 경로로 넘어가야 한다.
    private func hasLyrics(_ response: LRCLIBResponse) -> Bool {
        hasSynced(response) || !(response.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// 동기화(싱크) 가사가 들어있는 응답인지 — plain만 있는 버전보다 우선 채택하는 기준
    private func hasSynced(_ response: LRCLIBResponse) -> Bool {
        response.syncedLyrics.map { !SongDTO.parseLyrics($0).isEmpty } ?? false
    }

    /// 제목을 비교용으로 정규화 — 괄호·대괄호 부가정보와 대시 이후를 떼고 소문자화.
    /// 부분 포함(contains)이 아니라 이 정규화 제목이 정확히 일치할 때만 같은 곡으로 본다.
    /// (예: "PEOPLE" ↔ "PEOPLE (feat. X)"는 일치, "Most People Are Good"은 불일치)
    private func canonicalTitle(_ title: String) -> String {
        let stripped = normalizeApostrophes(title)
            .replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\[[^]]*\\]", with: "", options: .regularExpression)
        let base = stripped.components(separatedBy: " - ").first ?? stripped
        return base.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// 아티스트 비교용 키 목록 — 원본·괄호 밖·괄호 안(로마자 병기)을 각각 뽑는다.
    /// "코드 쿤스트(CODE KUNST)"는 LRCLIB에 "코드 쿤스트" 또는 "CODE KUNST"로 등록될 수
    /// 있으므로 세 형태를 모두 후보로 둔다.
    private func artistKeys(_ artist: String) -> [String] {
        let norm = normalizeApostrophes(artist).lowercased()
        var keys = [norm.trimmingCharacters(in: .whitespaces)]
        let outside = norm.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !outside.isEmpty { keys.append(outside) }
        if let range = norm.range(of: "\\(([^)]*)\\)", options: .regularExpression) {
            let inside = norm[range].trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            if !inside.isEmpty { keys.append(inside) }
        }
        return keys.filter { !$0.isEmpty }
    }

    /// 결과 아티스트가 원하는 아티스트와 같은지 (표기 차이 허용 — 양방향 부분 일치)
    private func artistMatches(_ resultArtist: String, wanted: [String]) -> Bool {
        let result = normalizeApostrophes(resultArtist).lowercased().trimmingCharacters(in: .whitespaces)
        guard !result.isEmpty else { return false }
        return wanted.contains { key in result.contains(key) || key.contains(result) }
    }

    // MARK: - API 호출

    /// - Parameters:
    ///   - titleMustContain: 결과 제목이 반드시 포함해야 할 곡 제목. 검색은 아티스트가
    ///     같은 다른 곡도 반환하므로(예: "PEOPLE" 검색에 같은 가수의 "Xii"가 섞임),
    ///     실제 제목을 포함하지 않는 결과를 걸러 오매칭을 막는다.
    ///   - artistMustMatch: 결과 아티스트가 이 아티스트와 일치해야 함 (검색은 아티스트를
    ///     무시하고 동명 제목의 다른 가수 곡을 반환하므로 필수 검증)
    ///   - strict: 재생 시간 ±3초 이내만 인정하고 미달 시 전체 폴백 없이 실패 처리
    private func _search(query: String, duration: TimeInterval?, titleMustContain: String? = nil, artistMustMatch: String? = nil, strict: Bool = false) async throws -> LRCLIBResponse {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]

        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw URLError(.badURL) }

        let data = try await requestData(url)

        var pool = try JSONDecoder().decode([LRCLIBResponse].self, from: data)

        // 결과 제목의 정규화형이 실제 곡 제목과 정확히 일치하는 것만 인정
        // (같은 아티스트의 다른 곡, "PEOPLE"→"Most People Are Good" 같은 부분일치 오매칭 방지)
        if let titleMustContain {
            let wantKey = canonicalTitle(titleMustContain)
            if !wantKey.isEmpty {
                pool = pool.filter { canonicalTitle($0.trackName ?? "") == wantKey }
            }
        }

        // 결과 아티스트가 재생 곡 아티스트와 일치하는 것만 인정 (다른 가수의 동명 곡 차단)
        if let artistMustMatch {
            let keys = artistKeys(artistMustMatch)
            if !keys.isEmpty {
                pool = pool.filter { artistMatches($0.artistName ?? "", wanted: keys) }
            }
        }

        // 재생 시간이 비슷한 결과만 남기고 가장 가까운 순으로 정렬해 동명이곡 오매칭을
        // 방지. 길이가 맞는 결과가 없으면 미등록으로 처리
        let tolerance: TimeInterval = strict ? 3 : 10
        let candidates: [LRCLIBResponse]
        if let duration {
            let close = pool.filter { result in
                guard let resultDuration = result.duration else { return false }
                return abs(resultDuration - duration) <= tolerance
            }.sorted { lhs, rhs in
                abs((lhs.duration ?? .infinity) - duration) < abs((rhs.duration ?? .infinity) - duration)
            }
            candidates = close
        } else {
            candidates = pool
        }

        // 1. 싱크 가사가 있는 최적의 매칭을 먼저 찾음
        if let bestMatch = candidates.first(where: { hasSynced($0) }) {
            return bestMatch
        }

        // 2. 싱크 가사가 없다면 일반 가사가 있는 첫 번째 결과를 반환
        if let plainMatch = candidates.first(where: { hasLyrics($0) }) {
            return plainMatch
        }

        throw LyricsLookupError.notFound
    }

    private func _fetch(title: String, artist: String, duration: TimeInterval?) async throws -> LRCLIBResponse {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if let duration, (1...3600).contains(duration) {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        components.queryItems = queryItems

        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw URLError(.badURL) }

        let data = try await requestData(url)

        let result = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
        if let duration, let actual = result.duration, abs(duration - actual) > 10 {
            throw LyricsLookupError.notFound
        }
        // 정확 매치라도 가사가 없는 버전이면 실패로 취급해 검색 경로로 넘긴다
        guard hasLyrics(result) || result.instrumental == true else { throw LyricsLookupError.notFound }
        return result
    }
}
