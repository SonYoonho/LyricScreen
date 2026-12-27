// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import Combine
import AVKit
import SwiftUI

private struct AdapterStreamEvent: Decodable {
    let type: String
    let payload: AdapterPayload
}

private struct AdapterPayload: Decodable {
    let processIdentifier: Int?
    let bundleIdentifier: String?
    let parentApplicationBundleIdentifier: String?
    let playing: Bool?
    let title: String?
    let artist: String?
    let album: String?
    let durationMicros: Double?
    let elapsedTimeMicros: Double?
    let elapsedTimeNowMicros: Double?
    let timestampEpochMicros: Double?
    let artworkData: String?
    let playbackRate: Double?
    let uniqueIdentifier: String?
}

private struct ResolvedPlaybackPosition {
    enum Source {
        case timestampProjected
        case elapsedNow
    }

    let position: TimeInterval
    let sourceTimestamp: TimeInterval
    let source: Source
}

private struct PlaybackAnchor {
    let trackSignature: String
    let position: TimeInterval
    let sourceTimestamp: TimeInterval
    let syncedAtUptime: TimeInterval
    let playbackRate: Double
    let isPlaying: Bool
    let duration: TimeInterval?
}

final class NowPlayingManager: ObservableObject {
    private enum Timing {
        static let streamDebounceMillis = 20
        static let projectionInterval: TimeInterval = 1.0 / 30.0
        static let projectionTolerance: TimeInterval = 0.008
        static let seekAdoptionThreshold: TimeInterval = 0.08
        static let sourceDivergenceSeekHint: TimeInterval = 0.08
        static let recentTimestampSeekWindow: TimeInterval = 0.35
        static let driftAdoptionThreshold: TimeInterval = 0.06
        static let backwardRollbackTolerance: TimeInterval = 0.8
        static let staleTolerance: TimeInterval = 0.5
        static let resyncThrottle: TimeInterval = 0.05
    }

    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var currentTime: CMTime = .zero
    @Published private(set) var currentArtWork: NSImage? = nil
    @Published private(set) var playbackRate: Double = 1
    @Published private(set) var hasAuthoritativeTime: Bool = false

    private var adapterProcess: Process?
    private var adapterOutputPipe: Pipe?
    private var adapterErrorPipe: Pipe?
    private var currentTimeProjectionTimer: Timer?
    private var timeResyncProcess: Process?
    private var exactPositionPoller: Timer?
    /// 앱별로 1회 컴파일한 position 질의 스크립트 캐시
    private var exactPositionScripts: [String: NSAppleScript] = [:]
    /// 이전 position 질의가 아직 응답 대기 중인지 (중복 Apple Event 방지)
    private var isExactPositionQueryInFlight = false

    private var outputBuffer = Data()
    private var errorBuffer = Data()

    private var playbackAnchor: PlaybackAnchor?
    private var currentPlaybackRate: Double = 1
    @Published private(set) var currentDuration: TimeInterval?
    private var currentTrackSignature: String?
    private var lastResyncRequestUptime: TimeInterval = 0
    private var latestAcceptedSourceTimestamp: TimeInterval = 0
    private var lastAppleScriptUpdateUptime: TimeInterval = 0
    private var pendingTimeResync = false
    private var shouldKeepStreaming = true
    private var awaitingSnapshotAnchor = true
    private var awaitingSnapshotSinceUptime: TimeInterval?
    private var startupGraceUntilUptime: TimeInterval?
    private var startupMaxPosition: TimeInterval?
    @Published private(set) var currentTitle: String?
    @Published private(set) var currentArtist: String?
    @Published private(set) var currentBundleIdentifier: String?
    private var lastPrintedSecond: Int = -1
    private var didPrintStartupRawTime = false

    init() {
        guard !isRunningForPreview else { return }
        startAdapterStream()
        setupDistributedNotifications()
    }

    private func setupDistributedNotifications() {
        let center = DistributedNotificationCenter.default()

        let observerBlock: (Notification) -> Void = { [weak self] notification in
            guard let self = self else { return }

            let name = notification.name.rawValue
            let userInfo = notification.userInfo ?? [:]

            // Check targets: com.spotify.client, com.apple.Music, com.apple.iTunes
            let isSpotify = name.contains("spotify")
            let isMusic = name.contains("Music") || name.contains("iTunes")

            guard isSpotify || isMusic else { return }

            let title = (userInfo["Track Name"] as? String) ?? (userInfo["Name"] as? String)
            let artist = (userInfo["Artist"] as? String)
            let playerState = (userInfo["Player State"] as? String)

            if let title = title, !title.isEmpty, title != self.currentTitle {
                self.currentTitle = title
                // Metadata changed from notification, force a full resync to get artwork and correct signature
                self.requestTimeResync(delay: 0, force: true)
            }
            if let artist = artist, !artist.isEmpty {
                self.currentArtist = artist
            }
            if let playerState = playerState {
                let nextPlaying = (playerState == "Playing")
                if self.isPlaying != nextPlaying {
                    self.isPlaying = nextPlaying
                }
            }
        }

        center.addObserver(forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main, using: observerBlock)
        center.addObserver(forName: NSNotification.Name("com.apple.iTunes.playerInfo"), object: nil, queue: .main, using: observerBlock)
        center.addObserver(forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main, using: observerBlock)
    }

    private func syncLog(_ message: String) {
        _ = message
    }

    private func formatSeconds(_ value: TimeInterval) -> String {
        String(format: "%.3f", value)
    }

    private func shortTrackSignature(_ value: String?) -> String {
        guard let value else { return "nil" }
        return value.count > 40 ? String(value.prefix(40)) + "..." : value
    }

    private func formattedPlaybackTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(Int(seconds.rounded()), 0)
        let minutes = totalSeconds / 60
        let remain = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, remain)
    }

    private func updateTrackMetadata(from payload: AdapterPayload, trackChanged: Bool) {
        // 같은 곡의 부분 업데이트에서 빈 값으로 되돌아가는 깜빡임은 막되,
        // 곡이 바뀐 순간에는 빈 필드도 반영해 이전 곡 값이 새 곡에 남지 않게 한다
        // (trackSignature 가드 덕분에 여기 도달하면 title은 항상 존재)
        if let title = payload.title, !title.isEmpty {
            currentTitle = title
        }

        if let artist = payload.artist, !artist.isEmpty {
            currentArtist = artist
        } else if trackChanged {
            currentArtist = nil
        }

        if let bundleId = payload.bundleIdentifier, !bundleId.isEmpty {
            currentBundleIdentifier = bundleId
        }
    }

    private func emitPlaybackTickIfNeeded(force: Bool = false) {
        guard hasAuthoritativeTime else { return }

        let seconds = max(Int(CMTimeGetSeconds(currentTime).rounded()), 0)
        if !force, seconds == lastPrintedSecond { return }

        lastPrintedSecond = seconds
        debugLog("Playback position: \(formattedPlaybackTime(TimeInterval(seconds)))")
    }

    private func rawPlaybackSeconds(from payload: AdapterPayload) -> TimeInterval? {
        if let elapsedTimeNowMicros = payload.elapsedTimeNowMicros {
            return elapsedTimeNowMicros / 1_000_000
        }

        if let elapsedTimeMicros = payload.elapsedTimeMicros {
            return elapsedTimeMicros / 1_000_000
        }

        return nil
    }

    private func rawSourceTimestamp(from payload: AdapterPayload) -> TimeInterval {
        if let timestampEpochMicros = payload.timestampEpochMicros {
            return timestampEpochMicros / 1_000_000
        }

        return Date().timeIntervalSince1970
    }

    private func printStartupRawTimeIfNeeded(payload: AdapterPayload) {
        guard !didPrintStartupRawTime,
              let rawSeconds = rawPlaybackSeconds(from: payload) else { return }

        didPrintStartupRawTime = true
        debugLog("Initial playback position: \(formattedPlaybackTime(rawSeconds))")
    }

    private var isRunningForPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    private var adapterResourcesDirectory: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("MediaRemoteAdapter", isDirectory: true)
    }

    private var adapterScriptURL: URL? {
        adapterResourcesDirectory?.appendingPathComponent("mediaremote-adapter.pl")
    }

    private var adapterFrameworkURL: URL? {
        adapterResourcesDirectory?.appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
    }

    private func startAdapterStream() {
        guard adapterProcess == nil else { return }
        guard let scriptURL = adapterScriptURL,
              let frameworkURL = adapterFrameworkURL,
              FileManager.default.fileExists(atPath: scriptURL.path),
              FileManager.default.fileExists(atPath: frameworkURL.path) else {
            return
        }

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            scriptURL.path,
            frameworkURL.path,
            "stream",
            "--no-diff",
            "--micros",
            "--debounce=\(Timing.streamDebounceMillis)"
        ]
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        outputBuffer.removeAll(keepingCapacity: true)
        errorBuffer.removeAll(keepingCapacity: true)
        adapterOutputPipe = outputPipe
        adapterErrorPipe = errorPipe
        adapterProcess = process

        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.handleAdapterOutput(handle.availableData)
        }

        errorPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.handleAdapterError(handle.availableData)
        }

        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                self?.handleAdapterTermination(process)
            }
        }

        do {
            try process.run()
            awaitingSnapshotAnchor = true
            awaitingSnapshotSinceUptime = ProcessInfo.processInfo.systemUptime
            startupGraceUntilUptime = ProcessInfo.processInfo.systemUptime + 1.0
            startupMaxPosition = nil
            requestTimeResync(delay: 0, force: true)
        } catch {
            adapterOutputPipe?.fileHandleForReading.readabilityHandler = nil
            adapterErrorPipe?.fileHandleForReading.readabilityHandler = nil
            adapterOutputPipe = nil
            adapterErrorPipe = nil
            adapterProcess = nil
        }
    }

    private func handleAdapterOutput(_ data: Data) {
        guard !data.isEmpty else { return }

        outputBuffer.append(data)

        while let newlineRange = outputBuffer.firstRange(of: Data([0x0A])) {
            let lineData = outputBuffer.subdata(in: 0..<newlineRange.lowerBound)
            outputBuffer.removeSubrange(0...newlineRange.lowerBound)

            guard !lineData.isEmpty,
                  let line = String(data: lineData, encoding: .utf8) else { continue }

            processAdapterLine(line)
        }
    }

    private func handleAdapterError(_ data: Data) {
        guard !data.isEmpty else { return }
        errorBuffer.append(data)

        // 완성된 줄은 디버그 로그로 흘려보내 어댑터 오류가 실제로 보이게 하고,
        // 버퍼에서 제거해 무한 축적을 막는다 (이전엔 쌓기만 하고 어디서도 읽지 않았음)
        while let newlineRange = errorBuffer.firstRange(of: Data([0x0A])) {
            let lineData = errorBuffer.subdata(in: 0..<newlineRange.lowerBound)
            errorBuffer.removeSubrange(0...newlineRange.lowerBound)
            if !lineData.isEmpty, let line = String(data: lineData, encoding: .utf8) {
                debugLog("Adapter stderr: \(line)")
            }
        }

        // 줄바꿈 없이 계속 흘러들어오는 병적 케이스 대비 — 마지막 4KB만 유지
        let cap = 4096
        if errorBuffer.count > cap {
            errorBuffer.removeSubrange(0..<(errorBuffer.count - cap))
        }
    }

    private func processAdapterLine(_ line: String) {
        guard let jsonData = line.data(using: .utf8) else { return }

        do {
            let event = try JSONDecoder().decode(AdapterStreamEvent.self, from: jsonData)
            guard event.type == "data" else { return }

            DispatchQueue.main.async { [weak self] in
                self?.apply(payload: event.payload)
            }
        } catch {}
    }

    private func apply(payload: AdapterPayload) {
        guard let trackSignature = trackSignature(from: payload) else {
            return
        }

        let trackChanged = currentTrackSignature != trackSignature
        updateTrackMetadata(from: payload, trackChanged: trackChanged)
        let nextIsPlaying = payload.playing ?? isPlaying
        let rate = resolvedPlaybackRate(from: payload, fallback: currentPlaybackRate, isPlaying: nextIsPlaying)
        let playbackStateChanged = isPlaying != nextIsPlaying

        if let durationMicros = payload.durationMicros {
            currentDuration = durationMicros / 1_000_000
        } else if trackChanged {
            currentDuration = nil
        }

        updateArtwork(from: payload, clearOnMissing: trackChanged)

        if trackChanged {
            syncLog("track changed from=\(shortTrackSignature(currentTrackSignature)) to=\(shortTrackSignature(trackSignature)); resetting authoritative anchor")
            currentTrackSignature = trackSignature
            playbackAnchor = nil
            hasAuthoritativeTime = false
            latestAcceptedSourceTimestamp = 0
            awaitingSnapshotAnchor = true
            awaitingSnapshotSinceUptime = ProcessInfo.processInfo.systemUptime
            startupGraceUntilUptime = ProcessInfo.processInfo.systemUptime + 0.6
            startupMaxPosition = nil
            lastPrintedSecond = -1
        } else if playbackStateChanged,
                  hasAuthoritativeTime,
                  playbackAnchor?.trackSignature == trackSignature {
            setPlaybackAnchor(
                position: currentProjectedSeconds(),
                sourceTimestamp: Date().timeIntervalSince1970,
                trackSignature: trackSignature,
                isPlaying: nextIsPlaying,
                playbackRate: rate,
                authoritative: true
            )
        }

        isPlaying = nextIsPlaying
        currentPlaybackRate = rate
        playbackRate = rate

        let resolvedPosition = preferredResolvedPosition(from: payload, playbackRate: rate)
        let rawSeconds = rawPlaybackSeconds(from: payload)

        if let deadline = startupGraceUntilUptime,
           ProcessInfo.processInfo.systemUptime < deadline,
           let resolvedPosition {
            if let currentMax = startupMaxPosition {
                if resolvedPosition.position > currentMax + 0.05 {
                    startupMaxPosition = resolvedPosition.position
                }
            } else {
                startupMaxPosition = resolvedPosition.position
            }

            if let startupMaxPosition {
                setPlaybackAnchor(
                    position: startupMaxPosition,
                    sourceTimestamp: resolvedPosition.sourceTimestamp,
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
            }

            updateCurrentTimeProjectionState()
            return
        } else if startupGraceUntilUptime != nil {
            startupGraceUntilUptime = nil
            startupMaxPosition = nil
        }

        if !trackChanged,
           hasAuthoritativeTime,
           let resolvedPosition,
           resolvedPosition.source == .elapsedNow {
            let projectedPosition = currentProjectedSeconds()
            let backwardGap = projectedPosition - resolvedPosition.position
            if backwardGap >= 1.2,
               resolvedPosition.position <= 2.5 {
                setPlaybackAnchor(
                    position: resolvedPosition.position,
                    sourceTimestamp: resolvedPosition.sourceTimestamp,
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
                requestTimeResync(delay: 0, force: true)
                updateCurrentTimeProjectionState()
                return
            }
        }

        if awaitingSnapshotAnchor {
            requestTimeResync(delay: 0, force: true)
            if let rawSeconds {
                setPlaybackAnchor(
                    position: rawSeconds,
                    sourceTimestamp: rawSourceTimestamp(from: payload),
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
                awaitingSnapshotAnchor = false
                awaitingSnapshotSinceUptime = nil
            } else if let resolvedPosition {
                setPlaybackAnchor(
                    position: resolvedPosition.position,
                    sourceTimestamp: resolvedPosition.sourceTimestamp,
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
            }
            let nowUptime = ProcessInfo.processInfo.systemUptime
            if let waitingSince = awaitingSnapshotSinceUptime,
               hasAuthoritativeTime,
               nowUptime - waitingSince >= 1.2 {
                awaitingSnapshotAnchor = false
                awaitingSnapshotSinceUptime = nil
            }
            updateCurrentTimeProjectionState()
            return
        }

        if let resolvedPosition,
           shouldAdopt(
                resolvedPosition: resolvedPosition,
               trackSignature: trackSignature,
               trackChanged: trackChanged,
               playbackStateChanged: playbackStateChanged
           ) {
            setPlaybackAnchor(
                position: resolvedPosition.position,
                sourceTimestamp: resolvedPosition.sourceTimestamp,
                trackSignature: trackSignature,
                isPlaying: nextIsPlaying,
                playbackRate: rate,
                authoritative: true
            )
            syncLog("stream adopted source=\(resolvedPosition.source) track=\(shortTrackSignature(trackSignature)) pos=\(formatSeconds(resolvedPosition.position)) rate=\(formatSeconds(rate))")
        } else if trackChanged || !hasAuthoritativeTime {
            if let resolvedPosition {
                syncLog("stream rejected source=\(resolvedPosition.source) track=\(shortTrackSignature(trackSignature)) pos=\(formatSeconds(resolvedPosition.position)); scheduling immediate resync")
            } else {
                syncLog("stream missing resolved position for track=\(shortTrackSignature(trackSignature)); scheduling immediate resync")
            }
            requestTimeResync(delay: 0, force: trackChanged)
        }

        updateCurrentTimeProjectionState()
    }

    /// 마지막으로 발행한 앨범아트의 base64 원본 — 동일 아트 재발행을 걸러내는 기준
    private var lastArtworkData: String?

    private func updateArtwork(from payload: AdapterPayload, clearOnMissing: Bool) {
        // 같은 앨범아트가 매 payload마다 재발행되면 하위(LyricViewModel)에서 무압축 TIFF
        // 바이트 비교까지 반복된다. 디코드 전에 base64 원본 문자열을 비교해 차단한다
        if let artworkData = payload.artworkData, artworkData == lastArtworkData {
            return
        }
        if let artworkData = payload.artworkData,
           let data = Data(base64Encoded: artworkData, options: [.ignoreUnknownCharacters]),
           let image = NSImage(data: data) {
            lastArtworkData = artworkData
            currentArtWork = image
        } else if clearOnMissing {
            // Only clear if explicitly track changed and we're sure there's NO new artwork coming
            lastArtworkData = nil
            currentArtWork = nil
        }
    }

    private func projectedCurrentTime() -> CMTime {
        guard let playbackAnchor else { return currentTime }

        var currentPosition = playbackAnchor.position
        if playbackAnchor.isPlaying {
            let elapsed = ProcessInfo.processInfo.systemUptime - playbackAnchor.syncedAtUptime
            currentPosition += max(0, elapsed) * max(playbackAnchor.playbackRate, 0)
        }

        if let duration = playbackAnchor.duration ?? currentDuration {
            currentPosition = min(currentPosition, duration)
        }

        return CMTime(seconds: max(0, currentPosition), preferredTimescale: 1000)
    }

    private func currentProjectedSeconds() -> TimeInterval {
        let projectedSeconds = CMTimeGetSeconds(projectedCurrentTime())
        guard projectedSeconds.isFinite else { return 0 }
        return max(0, projectedSeconds)
    }

    private func setPlaybackAnchor(
        position: TimeInterval,
        sourceTimestamp: TimeInterval,
        trackSignature: String,
        isPlaying: Bool,
        playbackRate: Double,
        authoritative: Bool
    ) {
        playbackAnchor = PlaybackAnchor(
            trackSignature: trackSignature,
            position: clamp(position: position),
            sourceTimestamp: sourceTimestamp,
            syncedAtUptime: ProcessInfo.processInfo.systemUptime,
            playbackRate: max(playbackRate, 0),
            isPlaying: isPlaying,
            duration: currentDuration
        )
        hasAuthoritativeTime = authoritative
        latestAcceptedSourceTimestamp = max(latestAcceptedSourceTimestamp, sourceTimestamp)
        currentTime = projectedCurrentTime()
        syncLog("anchor set track=\(shortTrackSignature(trackSignature)) pos=\(formatSeconds(CMTimeGetSeconds(currentTime))) srcTs=\(formatSeconds(sourceTimestamp)) playing=\(isPlaying) rate=\(formatSeconds(playbackRate)) authoritative=\(authoritative)")
    }

    private func clamp(position: TimeInterval) -> TimeInterval {
        guard let currentDuration else { return max(0, position) }
        return min(max(0, position), currentDuration)
    }

    /// 재생 속도를 최종 재생 상태(isPlaying)와 항상 일치시킨다.
    /// 일부 소스가 재생 중에도 playbackRate=0을, 정지 중에도 stale한 rate>0을 보고해
    /// "isPlaying=Y rate=0"·"isPlaying=N rate=1" 같은 모순 앵커가 생기면 시간 투영이
    /// 멈추거나 어긋난다 — 그래서 rate를 상태에서 파생시킨다.
    private func resolvedPlaybackRate(from payload: AdapterPayload, fallback: Double, isPlaying: Bool) -> Double {
        guard isPlaying else { return 0 }             // 정지면 무조건 0
        if let explicitPlaybackRate = payload.playbackRate, explicitPlaybackRate > 0 {
            return explicitPlaybackRate                // 재생 중 + 유효한 명시 속도
        }
        return 1                                       // 재생 중인데 속도 미보고/0 → 1x로 간주
    }

    private func resolvedIncomingPosition(
        rawPosition: TimeInterval,
        timestamp: TimeInterval,
        playbackRate: Double
    ) -> TimeInterval {
        let nowEpoch = Date().timeIntervalSince1970
        let deliveryDelay = max(0, nowEpoch - timestamp)
        let adjustedPosition = rawPosition + (deliveryDelay * max(playbackRate, 0))
        return clamp(position: adjustedPosition)
    }

    private func resolvedTimestampProjectedPosition(
        from payload: AdapterPayload,
        playbackRate: Double
    ) -> ResolvedPlaybackPosition? {
        guard let elapsedTimeMicros = payload.elapsedTimeMicros,
              let timestampEpochMicros = payload.timestampEpochMicros else {
            return nil
        }

        let sourceTimestamp = timestampEpochMicros / 1_000_000
        let position = resolvedIncomingPosition(
            rawPosition: elapsedTimeMicros / 1_000_000,
            timestamp: sourceTimestamp,
            playbackRate: playbackRate
        )

        return ResolvedPlaybackPosition(
            position: position,
            sourceTimestamp: sourceTimestamp,
            source: .timestampProjected
        )
    }

    private func resolvedElapsedNowPosition(from payload: AdapterPayload) -> ResolvedPlaybackPosition? {
        guard let elapsedTimeNowMicros = payload.elapsedTimeNowMicros else {
            return nil
        }

        let sourceTimestamp: TimeInterval
        if let timestampEpochMicros = payload.timestampEpochMicros {
            sourceTimestamp = timestampEpochMicros / 1_000_000
        } else {
            sourceTimestamp = Date().timeIntervalSince1970
        }

        return ResolvedPlaybackPosition(
            position: clamp(position: elapsedTimeNowMicros / 1_000_000),
            sourceTimestamp: sourceTimestamp,
            source: .elapsedNow
        )
    }

    private func preferredResolvedPosition(
        from payload: AdapterPayload,
        playbackRate: Double
    ) -> ResolvedPlaybackPosition? {
        let timestampProjected = resolvedTimestampProjectedPosition(from: payload, playbackRate: playbackRate)
        let elapsedNow = resolvedElapsedNowPosition(from: payload)

        switch (elapsedNow, timestampProjected) {
        case let (elapsedNow?, timestampProjected?):
            if isPlaying {
                return timestampProjected
            }
            return elapsedNow
        case let (elapsedNow?, nil):
            return elapsedNow
        case let (nil, timestampProjected?):
            return timestampProjected
        case (nil, nil):
            return nil
        }
    }

    private func shouldAdopt(
        resolvedPosition: ResolvedPlaybackPosition,
        trackSignature: String,
        trackChanged: Bool,
        playbackStateChanged: Bool
    ) -> Bool {
        if let deadline = startupGraceUntilUptime,
           ProcessInfo.processInfo.systemUptime < deadline,
           resolvedPosition.position + 0.1 < currentProjectedSeconds() {
            return false
        }

        // Priority logic: If AppleScript (accurate) recently updated, ignore less accurate MediaRemote stream
        // to prevent time from jumping back due to MediaRemote's inherent delay.
        if isPlaying,
           ProcessInfo.processInfo.systemUptime - lastAppleScriptUpdateUptime < 1.5 {
            return false
        }
        if trackChanged || !hasAuthoritativeTime {
            syncLog("adopt=true reason=trackChangedOrNoAuthority trackChanged=\(trackChanged) hasAuthority=\(hasAuthoritativeTime)")
            return true
        }

        guard let playbackAnchor, playbackAnchor.trackSignature == trackSignature else {
            syncLog("adopt=true reason=anchorTrackMismatchOrMissing")
            return true
        }

        if resolvedPosition.sourceTimestamp + Timing.staleTolerance < playbackAnchor.sourceTimestamp {
            syncLog("adopt=false reason=staleIncoming srcTs=\(formatSeconds(resolvedPosition.sourceTimestamp)) anchorTs=\(formatSeconds(playbackAnchor.sourceTimestamp))")
            return false
        }

        if playbackStateChanged {
            // If we just updated the anchor in apply() (line 372),
            // the anchor's sourceTimestamp will be very recent.
            // This prevents stale MediaRemote stream position data from causing a "time jump" on pause.
            if Date().timeIntervalSince1970 - playbackAnchor.sourceTimestamp < 0.15 {
                let delta = abs(resolvedPosition.position - playbackAnchor.position)
                if delta > 1.2 {
                    syncLog("adopt=false reason=preventStaleOverwriteAfterStateChange delta=\(formatSeconds(delta)) incoming=\(formatSeconds(resolvedPosition.position)) current=\(formatSeconds(playbackAnchor.position))")
                    return false
                }
            }
            syncLog("adopt=true reason=playbackStateChanged")
            return true
        }

        let projectedPosition = currentProjectedSeconds()
        let delta = abs(resolvedPosition.position - projectedPosition)
        let backwardGap = projectedPosition - resolvedPosition.position

        if backwardGap > Timing.backwardRollbackTolerance {
            let sourceAge = max(0, Date().timeIntervalSince1970 - resolvedPosition.sourceTimestamp)
            if sourceAge > Timing.recentTimestampSeekWindow {
                requestTimeResync(delay: 0, force: true)
                syncLog("adopt=false reason=staleBackwardRollback sourceAge=\(formatSeconds(sourceAge)) backwardGap=\(formatSeconds(backwardGap))")
                return false
            }
        }

        if resolvedPosition.source == .timestampProjected,
           backwardGap > Timing.backwardRollbackTolerance {
            let sourceAge = max(0, Date().timeIntervalSince1970 - resolvedPosition.sourceTimestamp)
            if sourceAge <= Timing.recentTimestampSeekWindow,
               backwardGap >= Timing.seekAdoptionThreshold {
                syncLog("adopt=true reason=recentBackwardSeek sourceAge=\(formatSeconds(sourceAge)) backwardGap=\(formatSeconds(backwardGap))")
                return true
            }

            requestTimeResync(delay: 0, force: true)
            syncLog("adopt=false reason=backwardRollbackGuard projected=\(formatSeconds(projectedPosition)) incoming=\(formatSeconds(resolvedPosition.position))")
            return false
        }

        if delta >= Timing.seekAdoptionThreshold {
            syncLog("adopt=true reason=seekDelta delta=\(formatSeconds(delta))")
            return true
        }

        if delta >= Timing.driftAdoptionThreshold,
           resolvedPosition.source == .elapsedNow {
            syncLog("adopt=true reason=driftElapsedNow delta=\(formatSeconds(delta))")
            return true
        }

        syncLog("adopt=false reason=withinTolerance delta=\(formatSeconds(delta)) source=\(resolvedPosition.source)")
        return false
    }

    private func requestTimeResync(delay: TimeInterval = 0.08, force: Bool = false) {
        let nowUptime = ProcessInfo.processInfo.systemUptime
        if !force, nowUptime - lastResyncRequestUptime < Timing.resyncThrottle {
            syncLog("resync throttled force=\(force) deltaUptime=\(formatSeconds(nowUptime - lastResyncRequestUptime))")
            return
        }

        lastResyncRequestUptime = nowUptime
        syncLog("resync requested delay=\(formatSeconds(delay)) force=\(force)")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.startTimeResync()
        }
    }

    private func startTimeResync() {
        guard timeResyncProcess == nil else {
            pendingTimeResync = true
            syncLog("resync already running; queued pending resync")
            return
        }

        guard let scriptURL = adapterScriptURL,
              let frameworkURL = adapterFrameworkURL else {
            return
        }

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            scriptURL.path,
            frameworkURL.path,
            "get",
            "--micros",
            "--now"
        ]
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        timeResyncProcess = process
        pendingTimeResync = false

        process.terminationHandler = { [weak self] _ in
            let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()

            DispatchQueue.main.async {
                self?.timeResyncProcess = nil
                self?.handleTimeResyncOutput(outputData, errorData: errorData)
                if self?.pendingTimeResync == true {
                    self?.pendingTimeResync = false
                    self?.startTimeResync()
                }
            }
        }

        do {
            try process.run()
            syncLog("resync process started")
        } catch {
            timeResyncProcess = nil
        }
    }

    private func handleTimeResyncOutput(_ outputData: Data, errorData: Data) {
        _ = errorData

        guard let output = String(data: outputData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !output.isEmpty,
              output != "null",
              let data = output.data(using: .utf8) else {
            return
        }

        do {
            let payload = try JSONDecoder().decode(AdapterPayload.self, from: data)
            guard let trackSignature = trackSignature(from: payload) else { return }

            printStartupRawTimeIfNeeded(payload: payload)

            // 다른 곡의 늦은 resync 응답이면 메타데이터를 덮어쓰지 않고 버림
            if let currentTrackSignature,
               currentTrackSignature != trackSignature {
                syncLog("resync dropped reason=trackMismatch current=\(shortTrackSignature(currentTrackSignature)) incoming=\(shortTrackSignature(trackSignature))")
                return
            }

            let trackChanged = currentTrackSignature != trackSignature
            updateTrackMetadata(from: payload, trackChanged: trackChanged)
            let nextIsPlaying = payload.playing ?? isPlaying
            let rate = resolvedPlaybackRate(from: payload, fallback: currentPlaybackRate, isPlaying: nextIsPlaying)
            let playbackStateChanged = isPlaying != nextIsPlaying

            if let durationMicros = payload.durationMicros {
                currentDuration = durationMicros / 1_000_000
            } else if trackChanged {
                currentDuration = nil
            }

            updateArtwork(from: payload, clearOnMissing: trackChanged)

            if trackChanged {
                currentTrackSignature = trackSignature
                playbackAnchor = nil
                hasAuthoritativeTime = false
                latestAcceptedSourceTimestamp = 0
                lastPrintedSecond = -1
            }

            isPlaying = nextIsPlaying
            currentPlaybackRate = rate
            playbackRate = rate

            let rawSeconds = rawPlaybackSeconds(from: payload)
            guard let resolvedPosition = preferredResolvedPosition(from: payload, playbackRate: rate) else {
                updateCurrentTimeProjectionState()
                return
            }

            if hasAuthoritativeTime,
               !trackChanged,
               !playbackStateChanged {
                let projectedPosition = currentProjectedSeconds()
                let backwardGap = projectedPosition - resolvedPosition.position
                if backwardGap > Timing.backwardRollbackTolerance,
                   backwardGap < Timing.seekAdoptionThreshold {
                    return
                }
            }

            if resolvedPosition.sourceTimestamp + Timing.staleTolerance < latestAcceptedSourceTimestamp {
                syncLog("resync dropped reason=staleSnapshot srcTs=\(formatSeconds(resolvedPosition.sourceTimestamp)) latestAcceptedTs=\(formatSeconds(latestAcceptedSourceTimestamp))")
                return
            }

            if let rawSeconds {
                setPlaybackAnchor(
                    position: rawSeconds,
                    sourceTimestamp: rawSourceTimestamp(from: payload),
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
                awaitingSnapshotAnchor = false
                awaitingSnapshotSinceUptime = nil
            } else if shouldAdopt(
                resolvedPosition: resolvedPosition,
                trackSignature: trackSignature,
                trackChanged: trackChanged,
                playbackStateChanged: playbackStateChanged
            ) {
                setPlaybackAnchor(
                    position: resolvedPosition.position,
                    sourceTimestamp: resolvedPosition.sourceTimestamp,
                    trackSignature: trackSignature,
                    isPlaying: nextIsPlaying,
                    playbackRate: rate,
                    authoritative: true
                )
                awaitingSnapshotAnchor = false
                awaitingSnapshotSinceUptime = nil
                syncLog("resync adopted source=\(resolvedPosition.source) track=\(shortTrackSignature(trackSignature)) pos=\(formatSeconds(resolvedPosition.position))")
            }

            updateCurrentTimeProjectionState()
        } catch {}
    }

    private func updateCurrentTimeProjectionState() {
        if isPlaying && hasAuthoritativeTime {
            startCurrentTimeProjectionTimer()
        } else {
            stopCurrentTimeProjectionTimer()
            if hasAuthoritativeTime {
                currentTime = projectedCurrentTime()
                emitPlaybackTickIfNeeded()
            }
        }
    }

    private func startCurrentTimeProjectionTimer() {
        guard currentTimeProjectionTimer == nil else { return }

        let timer = Timer.scheduledTimer(withTimeInterval: Timing.projectionInterval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.currentTime = self.projectedCurrentTime()
            self.emitPlaybackTickIfNeeded()
        }

        timer.tolerance = Timing.projectionTolerance
        RunLoop.main.add(timer, forMode: .common)
        currentTimeProjectionTimer = timer

        startExactPositionPoller()
    }

    private func stopCurrentTimeProjectionTimer() {
        currentTimeProjectionTimer?.invalidate()
        currentTimeProjectionTimer = nil

        exactPositionPoller?.invalidate()
        exactPositionPoller = nil
    }

    private func startExactPositionPoller() {
        guard exactPositionPoller == nil else { return }
        // 상주 앱 에너지 절약: 스크립트는 앱별 1회만 컴파일해 재사용하고,
        // 이전 질의가 응답하기 전에는 새 Apple Event를 보내지 않는다
        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isPlaying,
                  !self.isExactPositionQueryInFlight,
                  let bundleId = self.currentBundleIdentifier,
                  (bundleId == "com.spotify.client" || bundleId == "com.apple.Music") else { return }

            let appName = bundleId == "com.spotify.client" ? "Spotify" : "Music"
            guard let script = self.compiledPositionScript(for: appName) else { return }
            let trackSig = self.currentTrackSignature ?? ""

            self.isExactPositionQueryInFlight = true
            DispatchQueue.global(qos: .userInitiated).async {
                var error: NSDictionary?
                let result = script.executeAndReturnError(&error)
                let posDesc = result.atIndex(1)
                let stateDesc = result.atIndex(2)

                let accuratePosition = Double(posDesc?.stringValue ?? "0") ?? 0
                let rawState = stateDesc?.stringValue?.lowercased() ?? ""
                let isActuallyPlaying = (rawState == "playing")
                let syncedAt = ProcessInfo.processInfo.systemUptime

                DispatchQueue.main.async {
                    self.isExactPositionQueryInFlight = false
                    guard posDesc != nil, stateDesc != nil else { return }
                    // Ensure the track hasn't changed while we were querying
                    guard self.currentTrackSignature == trackSig else { return }

                    // Sync the playing state
                    if !rawState.isEmpty && self.isPlaying != isActuallyPlaying {
                        self.isPlaying = isActuallyPlaying
                    }

                    self.lastAppleScriptUpdateUptime = syncedAt
                    self.setPlaybackAnchor(
                        position: accuratePosition,
                        sourceTimestamp: Date().timeIntervalSince1970,
                        trackSignature: trackSig,
                        isPlaying: self.isPlaying,
                        playbackRate: self.isPlaying ? 1.0 : 0.0,
                        authoritative: true
                    )
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        exactPositionPoller = timer
    }

    /// 앱별 position 질의 스크립트 — 최초 1회만 컴파일해 재사용
    private func compiledPositionScript(for appName: String) -> NSAppleScript? {
        if let cached = exactPositionScripts[appName] { return cached }
        let source = "tell application \"\(appName)\" to get {(player position as string), (player state as string)}"
        guard let script = NSAppleScript(source: source) else { return nil }
        exactPositionScripts[appName] = script
        return script
    }

    private func trackSignature(from payload: AdapterPayload) -> String? {
        guard let title = payload.title, !title.isEmpty else { return nil }

        if let uniqueIdentifier = normalizedTrackComponent(payload.uniqueIdentifier),
           !uniqueIdentifier.isEmpty {
            return "id|\(uniqueIdentifier)"
        }

        return [
            "meta",
            normalizedTrackComponent(title) ?? "",
            normalizedTrackComponent(payload.artist) ?? "",
            normalizedTrackComponent(payload.album) ?? ""
        ].joined(separator: "|")
    }

    private func normalizedTrackComponent(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private func handleAdapterTermination(_ process: Process) {
        adapterOutputPipe?.fileHandleForReading.readabilityHandler = nil
        adapterErrorPipe?.fileHandleForReading.readabilityHandler = nil
        adapterOutputPipe = nil
        adapterErrorPipe = nil
        adapterProcess = nil

        if shouldKeepStreaming {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.startAdapterStream()
            }
        }
    }

    deinit {
        shouldKeepStreaming = false
        DistributedNotificationCenter.default().removeObserver(self)
        stopCurrentTimeProjectionTimer()
        adapterOutputPipe?.fileHandleForReading.readabilityHandler = nil
        adapterErrorPipe?.fileHandleForReading.readabilityHandler = nil
        adapterProcess?.terminationHandler = nil
        timeResyncProcess?.terminationHandler = nil

        if let process = adapterProcess, process.isRunning {
            process.terminate()
        }

        if let process = timeResyncProcess, process.isRunning {
            process.terminate()
        }
    }
}
