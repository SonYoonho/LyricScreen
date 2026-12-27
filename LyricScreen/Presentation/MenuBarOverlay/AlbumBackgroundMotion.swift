// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import Combine

@MainActor
final class AlbumBackgroundMotion {
    static let shared = AlbumBackgroundMotion()
    static let frameInterval: TimeInterval = 1.0 / 20.0

    struct Blob: Equatable {
        let x: CGFloat
        let radius: CGFloat
        let opacity: Double

        init(x: Double, radius: Double, opacity: Double) {
            self.x = x - floor(x)
            self.radius = radius
            self.opacity = opacity
        }

        // 복제본은 투명한 끝이 화면에 닿을 때만 추가한다.
        func center(for offset: Int) -> CGFloat? {
            let center = x + CGFloat(offset)
            return center + radius > 0 && center - radius < 1 ? center : nil
        }
    }

    struct Frame {
        let tick: Double
        let blobs: [Blob]
    }

    private let phaseOffset = Double.random(in: 0...1000)
    private var phase = 0.0
    private var pulse = 0.0
    private var frame: Frame?
    private var visibleBackgrounds: Set<UUID> = []
    private var observing: AnyCancellable?
    private var speed = SettingsDefault.ambientMotionSpeed
    private var reduceMotion = false
    private var reactsToAudio = false
    private var capturesAudio = false

    private init() {
        readSettings()
        observing = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.readSettings() }
    }

    func setVisible(_ visible: Bool, id: UUID) {
        if visible {
            visibleBackgrounds.insert(id)
        } else {
            visibleBackgrounds.remove(id)
        }
        updateAudioCapture()
    }

    private func readSettings() {
        let defaults = UserDefaults.standard
        let mode = defaults.string(forKey: SettingsKey.backgroundMotionMode) ?? SettingsDefault.backgroundMotionMode.rawValue
        reactsToAudio = mode == BackgroundMotionMode.reactive.rawValue
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let ambientSpeed = defaults.object(forKey: SettingsKey.ambientMotionSpeed) as? Double ?? SettingsDefault.ambientMotionSpeed
        speed = reactsToAudio ? 1 : min(max(ambientSpeed, 0.3), 2.5)
        updateAudioCapture()
    }

    private func updateAudioCapture() {
        let shouldCapture = reactsToAudio && !reduceMotion && !visibleBackgrounds.isEmpty
        guard shouldCapture != capturesAudio else { return }
        capturesAudio = shouldCapture
        if shouldCapture {
            AudioLevelService.shared.start()
        } else {
            AudioLevelService.shared.stop()
        }
    }

    // 두 렌더러가 같은 틱을 요청해도 위상과 오디오 레벨은 한 번만 갱신한다.
    func currentFrame() -> Frame {
        let tick = floor(CACurrentMediaTime() / Self.frameInterval)
        if let frame, frame.tick == tick { return frame }

        let gap = frame.map { (tick - $0.tick) * Self.frameInterval } ?? 0
        // 화면 갱신이 밀려도 누락된 움직임을 한 프레임에 몰아 그리지 않는다.
        let dt = min(gap, Self.frameInterval * 1.5)
        if reduceMotion {
            pulse = 0
        } else {
            phase += dt * speed
            let target = capturesAudio ? Double(AudioLevelService.shared.level) : 0
            pulse += (target - pulse) * (1 - exp(-dt / 0.12))
        }

        let newFrame = Frame(tick: tick, blobs: blobs())
        frame = newFrame
        return newFrame
    }

    private func blobs() -> [Blob] {
        let t = phaseOffset + phase
        let ramp = min(phase / 20, 1)
        let w1 = sin(phase * 0.085) * 0.25 * ramp
        let w2 = sin(phase * 0.068) * 0.22 * ramp
        let w3 = -sin(phase * 0.060) * 0.22 * ramp
        let w4 = -sin(phase * 0.076) * 0.25 * ramp
        let radius = 0.45 * (1 + pulse * 0.4)
        let brightness = 1 + pulse * 0.12
        let spread = 1 + pulse * 0.08

        func swelled(_ x: Double) -> Double { 0.5 + (x - 0.5) * spread }

        return [
            Blob(x: swelled(0.15 + w1 + sin(t * 0.55) * 0.15 + cos(t * 0.173) * 0.09),
                 radius: radius * (1 + sin(t * 0.117) * 0.12),
                 opacity: min((0.93 + 0.07 * sin(phase * 0.043 + 0.9)) * brightness, 1)),
            Blob(x: swelled(0.38 + w2 + cos(t * 0.75) * 0.13 + sin(t * 0.211) * 0.08),
                 radius: radius * 0.8 * (1 + cos(t * 0.143) * 0.12),
                 opacity: min(0.85 * (0.92 + 0.08 * sin(phase * 0.051 + 2.1)) * brightness, 1)),
            Blob(x: swelled(0.62 + w3 + sin(t * 0.42) * 0.11 + cos(t * 0.68) * 0.06 + sin(t * 0.137) * 0.06),
                 radius: radius * 0.85,
                 opacity: min(0.85 * (0.92 + 0.08 * sin(phase * 0.039 + 4.2)) * brightness, 1)),
            Blob(x: swelled(0.85 + w4 + cos(t * 0.48) * 0.13 + sin(t * 0.191) * 0.08),
                 radius: radius * (1 + cos(t * 0.127) * 0.12),
                 opacity: min((0.93 + 0.07 * sin(phase * 0.047 + 5.4)) * brightness, 1))
        ]
    }
}
