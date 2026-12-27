// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import Combine
import CoreAudio
import Accelerate

// MARK: - 시스템 오디오 레벨 (배경 "음악에 반응" 모드)

/// Core Audio process tap(macOS 14.2+)으로 시스템 오디오 레벨을 측정한다.
/// 화면 캡처가 아니라 "시스템 오디오 녹음" 권한만 사용한다 (ScreenCaptureKit 미사용).
/// 순간 레벨과 느린 평균의 차이로 비트(타격감)를 강조해 0~1의 `level`로 공급한다.
final class AudioLevelService: ObservableObject {
    static let shared = AudioLevelService()
    @Published private(set) var lastFailure: String?

    /// 0~1 — 비트가 강조된 오디오 레벨 (조용하면 0 근처, 비트마다 튀어오름)
    /// @Published가 아니다: 오디오 콜백이 ~90Hz로 값을 갱신하는데 @Published면 그때마다
    /// 구독 뷰 body가 90Hz로 재평가된다. 공용 배경 시계에서 그릴 때만 이 값을 읽는다 (main에서만 갱신).
    private(set) var level: Float = 0

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var isRunning = false
    private let sampleQueue = DispatchQueue(label: "AudioLevelService.samples")

    // 비트 강조: 빠른 추종값(fast)과 느린 평균(slow)의 차이가 순간 타격
    private var fastLevel: Float = 0
    private var slowLevel: Float = 0
    // 비트를 부드러운 곡선으로 만드는 엔벨로프 (즉시 상승, 시간 기반 지수 감쇠)
    private var envelope: Float = 0
    private var lastProcessTime: Date?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastFailure = nil

        // ① 전체 시스템 오디오 믹스다운 탭 (프라이빗 — 다른 앱에 노출 안 됨)
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &newTapID)
        guard status == noErr else {
            debugLog("AudioLevelService: 탭 생성 실패 (\(status)) — 권한 미허용일 수 있음")
            lastFailure = "시스템 오디오를 사용할 수 없습니다 (\(status)). 시스템 설정에서 화면 및 시스템 오디오 녹음 권한을 확인해주세요."
            isRunning = false
            return
        }
        tapID = newTapID

        // ② 탭을 입력으로 갖는 프라이빗 집계 오디오 장치
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "LyricScreen Audio Tap",
            kAudioAggregateDeviceUIDKey: "com.lyricscreen.audiotap",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]
        var newAggregateID = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &newAggregateID)
        guard status == noErr else {
            debugLog("AudioLevelService: 집계 장치 생성 실패 (\(status))")
            lastFailure = "오디오 장치를 준비하지 못했습니다 (\(status)). 다시 시도해주세요."
            cleanUp()
            return
        }
        aggregateID = newAggregateID

        // ③ IOProc — 탭에서 들어오는 오디오 버퍼의 RMS → 비트 강조 레벨
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, sampleQueue) { [weak self] _, inputData, _, _, _ in
            self?.process(bufferList: inputData)
        }
        guard status == noErr, let ioProcID else {
            debugLog("AudioLevelService: IOProc 생성 실패 (\(status))")
            lastFailure = "오디오 측정을 준비하지 못했습니다 (\(status)). 다시 시도해주세요."
            cleanUp()
            return
        }

        status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else {
            debugLog("AudioLevelService: 장치 시작 실패 (\(status))")
            lastFailure = "오디오 측정을 시작하지 못했습니다 (\(status)). 다시 시도해주세요."
            cleanUp()
            return
        }
    }

    func stop() {
        guard isRunning else { return }
        cleanUp()
        DispatchQueue.main.async {
            self.level = 0
        }
        // fastLevel·slowLevel·envelope·lastProcessTime은 오디오 콜백(sampleQueue)에서만
        // 접근한다. 리셋도 같은 큐로 보내 콜백과의 동시 접근(데이터 레이스)을 없애고,
        // 다음 start()가 깨끗한 상태에서 시작하도록 한다
        sampleQueue.async {
            self.fastLevel = 0
            self.slowLevel = 0
            self.envelope = 0
            self.lastProcessTime = nil
        }
    }

    private func cleanUp() {
        if let ioProcID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        }
        ioProcID = nil

        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        isRunning = false
    }

    private func process(bufferList: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
        guard let first = buffers.first, let data = first.mData else { return }

        let sampleCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        guard sampleCount > 0 else { return }

        var rms: Float = 0
        data.withMemoryRebound(to: Float.self, capacity: sampleCount) { pointer in
            vDSP_rmsqv(pointer, 1, &rms, vDSP_Length(sampleCount))
        }
        let target = min(rms * 5, 1)

        // fast: 순간 레벨 추종 (attack 빠르게 / release 중간)
        fastLevel += (target - fastLevel) * (target > fastLevel ? 0.7 : 0.25)
        // slow: 곡 전체의 평균 음량 (매우 느리게)
        slowLevel += (target - slowLevel) * 0.02

        // 비트 = 평균 대비 순간적으로 튀는 만큼
        let beat = max(0, min((fastLevel - slowLevel) * 3.0, 1))

        // 엔벨로프: 비트에 즉시 올라가고 ~0.8초에 걸쳐 지수 감쇠 —
        // 깜빡임(고주파 요동)이 아니라 부풀었다 가라앉는 부드러운 호흡 곡선을 만든다
        let now = Date()
        let dt = lastProcessTime.map { now.timeIntervalSince($0) } ?? 0.02
        lastProcessTime = now
        let decay = Float(exp(-dt / 0.35))
        envelope = max(envelope * decay, beat)

        let value = envelope
        DispatchQueue.main.async {
            self.level = value
        }
    }
}
