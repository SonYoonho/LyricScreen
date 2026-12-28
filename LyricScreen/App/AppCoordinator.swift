// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import SwiftUI
import Combine

/// 앱 전체의 디스플레이 모드와 공유 리소스를 관리하는 코디네이터
final class AppCoordinator: ObservableObject {
    // MARK: - 공유 리소스
    let nowPlayingManager = NowPlayingManager()
    private(set) var lyricViewModel: LyricViewModel!

    // MARK: - 설정 (Published로 관리, UserDefaults와 동기화)
    @Published var currentDisplayMode: DisplayMode {
        didSet {
            UserDefaults.standard.set(currentDisplayMode.rawValue, forKey: SettingsKey.displayMode)
            applyDisplayMode()
        }
    }

    /// 가사 배치 (왼쪽/오른쪽/전체)
    @Published var currentLyricPlacement: LyricPlacement {
        didSet {
            UserDefaults.standard.set(currentLyricPlacement.rawValue, forKey: SettingsKey.lyricPlacement)

            // 배치 방향에 맞는 정렬을 자동 선택 (왼쪽→왼쪽 맞춤, 오른쪽→오른쪽 맞춤)
            // alignment didSet이 applyOverlayLayout을 호출하므로 여기선 중복 호출하지 않음
            switch currentLyricPlacement {
            case .left where currentLyricAlignment != .leading:
                currentLyricAlignment = .leading
                return
            case .right where currentLyricAlignment != .trailing:
                currentLyricAlignment = .trailing
                return
            default:
                break
            }

            applyOverlayLayout()
        }
    }

    @Published var currentLyricAlignment: LyricAlignment {
        didSet {
            UserDefaults.standard.set(currentLyricAlignment.rawValue, forKey: SettingsKey.lyricAlignment)
            applyOverlayLayout()   // full 모드 그라데이션 방향이 정렬에 의존 → 재적용
        }
    }

    @Published var overlayTargetScreen: OverlayScreen {
        didSet {
            UserDefaults.standard.set(overlayTargetScreen.rawValue, forKey: SettingsKey.overlayTargetScreen)
            applyDisplayMode()
            dockBackgroundManager.hide()   // 대상 화면 변경 → 새 화면에서 다시 계산
            syncDockBackground()
        }
    }

    /// 하단 Dock에 앨범 배경을 확장 표시 (재생 중일 때만)
    @Published var enableDockBackground: Bool {
        didSet {
            UserDefaults.standard.set(enableDockBackground, forKey: SettingsKey.enableDockBackground)
            syncDockBackground()
        }
    }

    /// Dock 배경 빛 번짐(0~1) — 위로 새어 올라가는 거리
    @Published var dockBackgroundSpread: Double {
        didSet {
            UserDefaults.standard.set(dockBackgroundSpread, forKey: SettingsKey.dockBackgroundSpread)
            dockBackgroundManager.setSpread(CGFloat(dockBackgroundSpread))
        }
    }

    // MARK: - Floating View
    private let floatingPanelManager = FloatingPanelManager()

    // MARK: - Menu Bar Overlay
    private let menuBarOverlayManager = MenuBarOverlayManager()
    /// 하단 Dock 배경 오버레이
    private let dockBackgroundManager = DockBackgroundManager()

    // MARK: - 웰컴 애니메이션 / 재생 연동
    private let welcomeController = WelcomeAnimationController()
    /// 웰컴 애니메이션이 끝나기 전에는 오버레이를 띄우지 않는다
    private var isOverlayGateOpen = false
    private var cancellables = Set<AnyCancellable>()
    /// 재생 중지 후 지연 숨김 예약 (재생 재개 시 취소)
    private var hideWorkItem: DispatchWorkItem?

    init() {
        // UserDefaults에서 저장된 값 복원
        self.currentDisplayMode = UserDefaults.standard.string(forKey: SettingsKey.displayMode)
            .flatMap(DisplayMode.init(rawValue:)) ?? .menuBarOverlay

        self.currentLyricPlacement = Self.restorePlacement()

        let savedAlignment = UserDefaults.standard.string(forKey: SettingsKey.lyricAlignment) ?? LyricAlignment.center.rawValue
        self.currentLyricAlignment = LyricAlignment(rawValue: savedAlignment) ?? .center

        let savedScreen = UserDefaults.standard.string(forKey: SettingsKey.overlayTargetScreen) ?? OverlayScreen.builtIn.rawValue
        self.overlayTargetScreen = OverlayScreen(rawValue: savedScreen) ?? .builtIn

        self.enableDockBackground = UserDefaults.standard.object(forKey: SettingsKey.enableDockBackground) as? Bool ?? SettingsDefault.enableDockBackground
        self.dockBackgroundSpread = UserDefaults.standard.object(forKey: SettingsKey.dockBackgroundSpread) as? Double ?? SettingsDefault.dockBackgroundSpread

        self.lyricViewModel = LyricViewModel(nowPlayingManager: nowPlayingManager)

        // 초기 모드 적용을 약간 지연 (윈도우 초기화 후)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.startUp()
        }
    }

    private func startUp() {
        observePlayback()

        guard currentDisplayMode == .menuBarOverlay, !isOverlayGateOpen,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            isOverlayGateOpen = true
            applyDisplayMode(isAppLaunch: true)
            syncDockBackground()
            return
        }
        welcomeController.play(on: overlayTargetScreen.screen) { [weak self] in
            self?.finishWelcome()
        }
    }

    private func finishWelcome() {
        isOverlayGateOpen = true
        syncOverlayVisibility()
        syncDockBackground()
    }

    /// 재생 상태에 따라 오버레이 표시/숨김 동기화
    /// 재생 시작 → 즉시 표시, 재생 중지 → 설정된 지연 후 페이드아웃
    private func observePlayback() {
        nowPlayingManager.$isPlaying
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isPlaying in
                self?.handlePlaybackChange(isPlaying: isPlaying)
            }
            .store(in: &cancellables)
    }

    private func handlePlaybackChange(isPlaying: Bool) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        guard isOverlayGateOpen else { return }

        if isPlaying {
            // 재생 시작/재개 → 즉시 표시 (페이드 중이면 취소하고 복귀)
            if currentDisplayMode == .menuBarOverlay { syncOverlayVisibility() }
            syncDockBackground()
            dockBackgroundManager.cancelHide()
        } else {
            // 재생 중지 → 설정된 지연(기본 5초) 후 페이드아웃 (메뉴바·Dock 배경 동일 방식). -1 = 계속 표시
            let delay = UserDefaults.standard.object(forKey: SettingsKey.overlayHideDelay) as? Double ?? SettingsDefault.overlayHideDelay
            guard delay >= 0 else { return }

            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.nowPlayingManager.isPlaying else { return }
                if self.currentDisplayMode == .menuBarOverlay {
                    self.menuBarOverlayManager.hide(animated: true)
                }
                self.dockBackgroundManager.hide(animated: true)
            }
            hideWorkItem = work
            // 곡 전환 순간의 깜빡임 방지를 위해 최소 0.8초 유예
            DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, 0.8), execute: work)
        }
    }

    private func syncOverlayVisibility() {
        guard currentDisplayMode == .menuBarOverlay, isOverlayGateOpen else { return }

        if nowPlayingManager.isPlaying {
            guard !menuBarOverlayManager.isVisible else {
                // 페이드아웃 진행 중이었다면 취소하고 복귀 (없으면 no-op)
                menuBarOverlayManager.cancelHide()
                return
            }
            menuBarOverlayManager.show(
                lyricViewModel: lyricViewModel,
                placement: currentLyricPlacement,
                alignment: currentLyricAlignment,
                targetScreen: overlayTargetScreen
            )
        } else {
            menuBarOverlayManager.hide()
        }
    }

    /// Dock 배경은 "설정 ON + 재생 중"일 때만 표시 (디스플레이 모드 무관)
    private func syncDockBackground() {
        guard isOverlayGateOpen else { return }
        if enableDockBackground && nowPlayingManager.isPlaying {
            guard !dockBackgroundManager.isVisible else { return }
            dockBackgroundManager.setSpread(CGFloat(dockBackgroundSpread))
            dockBackgroundManager.show(lyricViewModel: lyricViewModel, targetScreen: overlayTargetScreen)
        } else {
            dockBackgroundManager.hide()
        }
    }

    /// 신규 키 우선, 없으면 구버전 설정(overlayLayout/overlayPosition)에서 배치를 마이그레이션
    private static func restorePlacement() -> LyricPlacement {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: SettingsKey.lyricPlacement),
           let placement = LyricPlacement(rawValue: raw) {
            return placement
        }
        if defaults.string(forKey: "overlayLayout") == "fullLyrics" {
            return .full
        }
        if let position = defaults.string(forKey: "overlayPosition") {
            return position == "left" ? .left : .right
        }
        return .right
    }

    // MARK: - 모드 전환

    func showSettings() {
        NSApp.activate()
    }

    private func applyDisplayMode(isAppLaunch: Bool = false) {
        switch currentDisplayMode {
        case .floatingView:
            welcomeController.cancel()
            if !isOverlayGateOpen { finishWelcome() }
            menuBarOverlayManager.hide()
            floatingPanelManager.show(viewModel: lyricViewModel, isAppLaunch: isAppLaunch)

        case .menuBarOverlay:
            floatingPanelManager.hide()
            guard isOverlayGateOpen else { return }   // 웰컴 애니메이션 진행 중

            if nowPlayingManager.isPlaying {
                menuBarOverlayManager.show(
                    lyricViewModel: lyricViewModel,
                    placement: currentLyricPlacement,
                    alignment: currentLyricAlignment,
                    targetScreen: overlayTargetScreen
                )
            } else {
                menuBarOverlayManager.hide()   // 재생 중이 아니면 표시하지 않음
            }
        }
    }

    /// 배치/정렬 변경을 오버레이에 실시간 반영 (창 재생성 없이 spring 갱신)
    private func applyOverlayLayout() {
        guard currentDisplayMode == .menuBarOverlay else { return }
        menuBarOverlayManager.update(
            placement: currentLyricPlacement,
            alignment: currentLyricAlignment
        )
    }

    deinit {
        menuBarOverlayManager.hide()
        dockBackgroundManager.hide()
        floatingPanelManager.close()
    }
}
