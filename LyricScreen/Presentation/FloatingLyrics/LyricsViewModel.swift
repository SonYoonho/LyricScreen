// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import Combine
import AVKit
import SwiftUI

final class LyricViewModel: ObservableObject {
    @Published var lyricsList: [(time: Int, text: String)] = []
    @Published var currentLyricIndex: Int? = nil
    @Published var formattedProgress: String = ""
    @Published private(set) var isFetching: Bool = false
    @Published var currentArtwork: NSImage? = nil
    @Published var previousArtwork: NSImage? = nil
    @Published var isArtworkTransitioning: Bool = false
    @Published private(set) var offset: CGFloat = 0
    @Published private(set) var currentTrackKey: String = ""
    @Published var isSynced: Bool = true
    @Published private(set) var currentTitle: String = ""
    @Published private(set) var currentArtist: String = ""
    @Published private(set) var lookupFailed = false
    @Published private(set) var isInstrumental = false

    var lookupStatus: String {
        if currentTitle.isEmpty { return "음악을 재생하면 가사를 표시합니다" }
        if isFetching { return "가사를 찾고 있습니다" }
        if searchIncomplete { return "일반 가사 표시 중 · 동기화 가사 조회가 중단됐습니다" }
        if lookupFailed { return "가사를 불러오지 못했습니다. 연결 상태를 확인하고 다시 시도하세요" }
        if isInstrumental { return "LRCLIB에 연주곡으로 등록된 곡입니다" }
        if lyricsList.isEmpty { return "등록된 가사 정보 없음" }
        return isSynced ? "동기화 가사 표시 중" : "일반 가사 표시 중"
    }

    /// 가사 줄 선행 표시(ms) — 부드러운 스크롤 애니메이션(0.6s)의 시각적 지연을 상쇄해
    /// 새 줄이 제 박자에 중앙에 도달하는 느낌을 준다. 표시 시간(formattedProgress)은 그대로.
    private static let lyricLeadMilliseconds = 150

    private var lineHeight: [Int: CGFloat] = [:]
    private let nowPlayingManager: NowPlayingManager
    private var cancellables = Set<AnyCancellable>()
    private var artworkTransitionCleanupWorkItem: DispatchWorkItem?

    private var lastFetchedTrack: String?
    private var lastDuration: TimeInterval?
    @Published private(set) var searchIncomplete = false
    private var fetchTask: Task<Void, Never>?
    private var lookupID = UUID()

    init(nowPlayingManager: NowPlayingManager) {
        self.nowPlayingManager = nowPlayingManager
        setupBindings()
    }

    private func setupBindings() {
        Publishers.CombineLatest(
            nowPlayingManager.$currentTime,
            nowPlayingManager.$hasAuthoritativeTime
        )
            .sink { [weak self] currentTime, hasAuthoritativeTime in
                guard let self = self else { return }

                guard hasAuthoritativeTime else {
                    self.formattedProgress = ""
                    self.resetLyricProgress()
                    return
                }

                let seconds = max(CMTimeGetSeconds(currentTime), 0)
                let milliseconds = Int(seconds * 1000)
                // currentTime은 30Hz로 발행된다. 같은 값이어도 매 틱 대입하면 objectWillChange가
                // 30Hz로 울려 오버레이 body(가사 VStack 포함)가 초당 30번 재평가된다 —
                // 문자열이 실제로 바뀔 때(초 단위)만 대입해 불필요한 재평가를 막는다
                let formatted = self.formatTime(seconds: seconds)
                if formatted != self.formattedProgress {
                    self.formattedProgress = formatted
                }
                if !self.isFetching {
                    self.updateCurrentLyricIndex(for: milliseconds + Self.lyricLeadMilliseconds)
                }
            }
            .store(in: &cancellables)

        nowPlayingManager.$currentArtWork
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newArtwork in
                self?.updateArtworkTransition(to: newArtwork)
            }
            .store(in: &cancellables)

        // 곡 전환 즉시(디바운스 없이) 이전 곡 가사를 정리한다 — 재생 시간이 새 곡의
        // 0초로 리셋되면서 이전 가사가 첫 줄로 말려 올라가는 모션이 보이는 것을 방지.
        // NowPlayingManager는 제목을 재생 시간보다 먼저 갱신하므로, 여기서 동기적으로
        // isFetching을 켜면 이후 시간 틱의 스크롤 갱신이 차단된다
        Publishers.CombineLatest(
            nowPlayingManager.$currentTitle,
            nowPlayingManager.$currentArtist
        )
        .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 }
        .sink { [weak self] title, artist in
            guard let self, let title, !title.isEmpty else { return }
            let trackKey = "\(title)-\(artist ?? "")"
            // 이 곡의 결과가 이미 화면에 확정돼 있으면(가사 표시 또는 "가사 없음" 확정)
            // 정리할 것이 없다. 로딩 중이거나 다른 곡 콘텐츠가 남아 있으면 즉시 정리
            let isSettledForTrack = trackKey == self.currentTrackKey && !self.isFetching
            guard !isSettledForTrack else { return }
            self.prepareForTrackChange(title: title, artist: artist ?? "")
        }
        .store(in: &cancellables)

        Publishers.CombineLatest3(
            nowPlayingManager.$currentTitle,
            nowPlayingManager.$currentArtist,
            nowPlayingManager.$currentDuration
        )
        // 같은 값의 재발행이 디바운스 타이머를 리셋해 fetch 시작이 늦어지지 않도록 중복 제거
        .removeDuplicates { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }
        .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
        .sink { [weak self] title, artist, duration in
            guard let self = self,
                  let title = title, !title.isEmpty else { return }
            // 아티스트 정보가 없는 곡(스트림·로컬 파일 등)도 제목만으로 조회
            // (LRCLIBService 폴백 체인이 검색까지 내려가므로 빈 아티스트도 동작)
            let artist = artist ?? ""
            self.currentTitle = title
            self.currentArtist = artist
            self.fetchLyrics(title: title, artist: artist, duration: duration)
        }
        .store(in: &cancellables)
    }

    /// 곡 전환 직후 첫 화면 정리 — 이전 가사를 보던 스크롤 위치 그대로 제자리에서
    /// 페이드아웃하고, 새 곡 정보(제목—아티스트)를 즉시 표시한다.
    /// 스크롤 인덱스는 건드리지 않는다 — 리셋하면 사라지는 동안 첫 줄이 비쳐 보이고,
    /// 새 곡 시간에 의한 갱신은 isFetching이 차단하며, 도착 시 updateViewModel이 정리한다
    private func prepareForTrackChange(title: String, artist: String) {
        // 디바운스가 끝나기 전에 이전 요청이 도착해도 새 곡 화면을 덮지 않게
        fetchTask?.cancel()
        lookupID = UUID()
        lookupFailed = false
        searchIncomplete = false
        isInstrumental = false
        // 곡 전환 애니메이션 — 제목 blurReplace 모핑·로딩 등장을 이 타이밍이 구동한다.
        // 살짝 생동감 있는 spring(고급스러운 settle)로 또렷하게.
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            lyricsList = []
            isFetching = true
            currentTitle = title
            currentArtist = artist
        }
    }

    /// 로딩(shimmer)이 너무 빨리 지나가 깜빡이지 않도록 최소 표시 시간을 보장
    private static let minimumLoadingSeconds: Double = 0.6
    private static func ensureMinimumLoading(since start: Date) async {
        let remain = minimumLoadingSeconds - Date().timeIntervalSince(start)
        if remain > 0 { try? await Task.sleep(nanoseconds: UInt64(remain * 1_000_000_000)) }
    }

    private func fetchLyrics(title: String, artist: String, duration: TimeInterval?, attempt: Int = 0) {
        let trackKey = "\(title)-\(artist)"

        // 이 곡의 결과가 이미 화면에 확정되고 재생 시간도 같으면
        // 재조회하지 않는다. lastFetchedTrack만으로 판정하면 빠른 곡 왕복(A→B→A) 때
        // A 가사가 걷힌 채로 재조회가 영영 막히므로 실제 화면 상태까지 확인한다
        let isSettledForTrack = trackKey == lastFetchedTrack
            && trackKey == currentTrackKey
            && !isFetching
        let durationChanged = duration.map { abs($0 - (lastDuration ?? -10)) > 3 } ?? false
        guard !isSettledForTrack || durationChanged else { return }

        lastDuration = duration
        lastFetchedTrack = trackKey

        fetchTask?.cancel()
        let requestID = UUID()
        lookupID = requestID

        fetchTask = Task {
            let started = Date()
            // 이전 가사 정리는 prepareForTrackChange가 곡 전환 즉시 수행함
            await MainActor.run {
                guard self.lookupID == requestID else { return }
                self.isFetching = true
                self.lookupFailed = false
                self.searchIncomplete = false
                self.isInstrumental = false
            }
            do {
                let response = try await LRCLIBService.shared.fetchLyrics(title: title, artist: artist, duration: duration)
                guard !Task.isCancelled else { return }
                await Self.ensureMinimumLoading(since: started)   // 로딩 깜빡임 방지
                guard !Task.isCancelled else { return }

                let transformedLyrics = SongDTO.parseLyrics(response.syncedLyrics ?? "")
                if !transformedLyrics.isEmpty {
                    let timeLine = SongDTO.sortTransformedLyrics(transformedLyrics)

                    let list = timeLine.compactMap { time -> (time: Int, text: String)? in
                        guard let text = transformedLyrics[time] else { return nil }
                        return (time, text)
                    }

                    await MainActor.run {
                        guard self.lookupID == requestID else { return }
                        self.updateViewModel(with: list, trackKey: trackKey, synced: true)
                    }
                } else if let plainLyrics = response.plainLyrics, !plainLyrics.isEmpty {
                    // Handle plain lyrics
                    let list = plainLyrics.components(separatedBy: "\n")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .map { (time: -1, text: $0) }

                    await MainActor.run {
                        guard self.lookupID == requestID else { return }
                        self.searchIncomplete = response.searchIncomplete
                        self.updateViewModel(with: list, trackKey: trackKey, synced: false)
                    }
                } else {
                    debugLog("No usable lyrics found")
                    await MainActor.run {
                        guard self.lookupID == requestID else { return }
                        self.isInstrumental = response.instrumental == true
                        self.clearLyrics(trackKey: trackKey)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await Self.ensureMinimumLoading(since: started)   // 실패도 로딩이 잠깐은 보이게
                guard !Task.isCancelled else { return }
                debugLog("Lyrics lookup failed: \(error)")
                let isNotFound: Bool
                if case LyricsLookupError.notFound = error { isNotFound = true } else { isNotFound = false }
                await MainActor.run {
                    guard self.lookupID == requestID else { return }
                    self.clearLyrics(trackKey: trackKey)
                    // 실패를 확정 기록하지 않는다 — 타임아웃 등 일시 오류가 곡 내내
                    // "가사 없음"으로 굳는 것을 방지 (메타데이터 재발행 시 재조회 가능)
                    self.lookupFailed = !isNotFound
                    self.lastFetchedTrack = isNotFound ? trackKey : nil
                }

                // 일시적 네트워크 오류 대비 1회 재시도 (같은 곡이 계속 재생 중일 때만)
                guard !isNotFound, attempt == 0 else { return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.lookupID == requestID else { return }
                    self.fetchLyrics(title: title, artist: artist, duration: duration, attempt: 1)
                }
            }
        }
    }

    func retryLyrics() {
        guard let title = nowPlayingManager.currentTitle, !title.isEmpty else { return }
        lastFetchedTrack = nil
        fetchLyrics(title: title, artist: nowPlayingManager.currentArtist ?? "", duration: nowPlayingManager.currentDuration)
    }

    @MainActor
    private func updateViewModel(with list: [(time: Int, text: String)], trackKey: String, synced: Bool) {
        self.lineHeight.removeAll()
        withAnimation(.easeInOut(duration: 0.6)) {
            self.lyricsList = list
            self.currentTrackKey = trackKey
            self.isFetching = false
            self.isSynced = synced
            self.currentLyricIndex = synced ? 0 : nil
            self.offset = 0
        }

    }

    @MainActor
    private func clearLyrics(trackKey: String) {
        withAnimation(.easeInOut(duration: 0.6)) {
            self.lyricsList = []
            self.currentTrackKey = trackKey
            self.isFetching = false
            self.isSynced = true
            self.currentLyricIndex = nil
            self.offset = 0
        }
    }

    private func updateCurrentLyricIndex(for milliseconds: Int) {
        let index = lyricIndex(for: milliseconds)
        let oldIndex = currentLyricIndex
        guard oldIndex != index else { return }

        let animation = transitionAnimation(from: oldIndex, to: index)

        if let animation {
            withAnimation(animation) {
                currentLyricIndex = index
            }
        } else {
            currentLyricIndex = index
        }

        updateVerticalScroll(for: index, animation: animation)
    }

    private func transitionAnimation(from oldIndex: Int?, to newIndex: Int?) -> Animation? {
        if let oldIndex, let newIndex, oldIndex == newIndex {
            return nil
        }
        return (oldIndex != nil || newIndex != nil) ? .spring : nil
    }

    private func lyricIndex(for milliseconds: Int) -> Int? {
        guard !lyricsList.isEmpty else { return nil }
        guard milliseconds >= lyricsList[0].time else { return nil }

        var lowerBound = 0
        var upperBound = lyricsList.count - 1
        var resolvedIndex = 0

        while lowerBound <= upperBound {
            let midpoint = (lowerBound + upperBound) / 2

            if lyricsList[midpoint].time <= milliseconds {
                resolvedIndex = midpoint
                lowerBound = midpoint + 1
            } else {
                upperBound = midpoint - 1
            }
        }

        return resolvedIndex
    }

    private func updateVerticalScroll(for index: Int?, animation: Animation?) {
        let applyOffset: (CGFloat) -> Void = { [weak self] nextOffset in
            guard let self = self else { return }
            if let animation {
                withAnimation(animation) {
                    self.offset = nextOffset
                }
            } else {
                self.offset = nextOffset
            }
        }

        guard let index else {
            applyOffset(0)
            return
        }

        let accumulatedHeight = (0..<index).reduce(0) { total, index in
            (total + (lineHeight[index] ?? 0) + 20)
        }

        applyOffset(-accumulatedHeight)
    }

    func getOffset(for index: Int) -> CGFloat {
        return offset
    }

    private func resetLyricProgress() {
        guard !isFetching else { return }
        withAnimation(.spring) {
            currentLyricIndex = nil
            offset = 0
        }
    }

    private func formatTime(seconds: Double) -> String {
        let totalSeconds = max(Int(seconds.rounded()), 0)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    func updateLineHeight(for index: Int, height: CGFloat) {
        lineHeight[index] = height
    }

    private func updateArtworkTransition(to newArtwork: NSImage?) {
        guard artworkIdentity(for: currentArtwork) != artworkIdentity(for: newArtwork) else { return }

        artworkTransitionCleanupWorkItem?.cancel()

        guard let newArtwork else {
            previousArtwork = nil
            currentArtwork = nil
            isArtworkTransitioning = false
            return
        }

        guard let currentArtwork else {
            previousArtwork = nil
            self.currentArtwork = newArtwork
            isArtworkTransitioning = false
            return
        }

        previousArtwork = currentArtwork
        self.currentArtwork = newArtwork
        isArtworkTransitioning = true

        DispatchQueue.main.async { [weak self] in
            self?.isArtworkTransitioning = false
        }

        let cleanupWorkItem = DispatchWorkItem { [weak self] in
            self?.previousArtwork = nil
        }
        artworkTransitionCleanupWorkItem = cleanupWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: cleanupWorkItem)
    }

    private func artworkIdentity(for artwork: NSImage?) -> Data? {
        artwork?.tiffRepresentation
    }

    deinit {
        artworkTransitionCleanupWorkItem?.cancel()
    }
}
