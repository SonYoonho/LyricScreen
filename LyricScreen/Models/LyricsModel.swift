// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation

struct SongDTO: Codable {
    let singer: String
    let album: String
    let title: String
    let duration: Int
    let image: String
    let file: String
    let lyrics: String
    let transformedLyrics: [Int: String]
    let timeLine: [Int]

    enum CodingKeys: String, CodingKey {
        case singer, album, title, duration, image, file, lyrics
    }

    // MARK: - 초기화 메서드
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.singer = try container.decode(String.self, forKey: .singer)
        self.album = try container.decode(String.self, forKey: .album)
        self.title = try container.decode(String.self, forKey: .title)
        self.duration = try container.decode(Int.self, forKey: .duration)
        self.image = try container.decode(String.self, forKey: .image)
        self.file = try container.decode(String.self, forKey: .file)
        self.lyrics = try container.decode(String.self, forKey: .lyrics)
        self.transformedLyrics = SongDTO.parseLyrics(self.lyrics)
        self.timeLine = SongDTO.sortTransformedLyrics(transformedLyrics)
    }
}

extension SongDTO {
    // MARK: - 가사 파싱
    /// 한 줄에 여러 타임스탬프가 있는 후렴도 각 시각에 표시
    static func parseLyrics(_ lyrics: String) -> [Int: String] {
        var lyricsDict = [Int: String]()
        for line in lyrics.components(separatedBy: .newlines) {
            var remainder = line.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" })
            var timestamps: [Int] = []
            while remainder.first == "[", let end = remainder.firstIndex(of: "]") {
                let tag = String(remainder[remainder.index(after: remainder.startIndex)..<end])
                guard let milliseconds = convertTimeToMilliseconds(tag) else { break }
                timestamps.append(milliseconds)
                remainder = remainder[remainder.index(after: end)...]
            }
            for timestamp in timestamps {
                lyricsDict[timestamp] = String(remainder).trimmingCharacters(in: .whitespaces)
            }
        }
        return lyricsDict
    }

    // MARK: - 시간 포맷 변환
    /// 초는 0~59, 소수는 최대 세 자리까지만 허용
    static func convertTimeToMilliseconds(_ timeString: String) -> Int? {
        let timeComponents = timeString.components(separatedBy: CharacterSet(charactersIn: ":."))
        guard timeComponents.count == 2 || timeComponents.count == 3 else { return nil }

        // 분·초가 실제 숫자일 때만 시간으로 인정한다 — [ar: Artist] 같은 메타데이터
        // 태그(2조각)가 시간 0으로 잘못 파싱돼 가사에 섞이는 것을 막는다
        guard timeComponents[0].utf8.allSatisfy({ (48...57).contains($0) }),
              timeComponents[1].utf8.allSatisfy({ (48...57).contains($0) }),
              let minutes = Int(timeComponents[0]), minutes >= 0,
              minutes <= (Int.max - 59_999) / 60_000,
              let seconds = Int(timeComponents[1]), (0..<60).contains(seconds) else { return nil }

        var milliseconds = 0
        if timeComponents.count == 3 {
            let fraction = timeComponents[2]
            guard (1...3).contains(fraction.count),
                  fraction.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(fraction) else { return nil }
            milliseconds = value
            if fraction.count == 2 {
                milliseconds *= 10       // 센티초(2자리) → 밀리초
            } else if fraction.count == 1 {
                milliseconds *= 100      // 1자리 → 밀리초
            }
            // 3자리는 이미 밀리초
        }
        return (minutes * 60000) + (seconds * 1000) + milliseconds
    }

    // MARK: - 타임라인 정렬
    /// 파싱된 가사를 시간순으로 정렬합니다.
    static func sortTransformedLyrics(_ transformedLyrics: [Int: String]) -> [Int] {
        return transformedLyrics.keys.sorted()
    }
}
// MARK: - Json Structure
/*
 {
   "lyrics": {
     "syncType": "LINE_SYNCED",  // 가사가 시간에 맞춰 싱크된 유형을 나타냅니다.
     "lines": [  // 각 가사 라인의 배열
       {
         "startTimeMs": 2760,  // 가사가 시작되는 시간(밀리초)
         "words": "La-la-la-la-la-la"  // 해당 시간에 표시되는 가사
       },
       {
         "startTimeMs": 4510,
         "words": "La-la-la-la-la-la, la"
       }
       // ... 추가적인 가사 라인들
     ],
     "language": "ja"  // 가사의 언어 코드
   }
 }

 */

struct LRCLIBResponse: Decodable {
    var searchIncomplete = false
    enum CodingKeys: String, CodingKey {
        case trackName, artistName, duration, plainLyrics, syncedLyrics, instrumental
    }
    let instrumental: Bool?
    let trackName: String?
    let artistName: String?
    let duration: Double?
    let plainLyrics: String?
    let syncedLyrics: String?
}
