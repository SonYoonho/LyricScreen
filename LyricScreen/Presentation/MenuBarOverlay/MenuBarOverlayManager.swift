// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import SwiftUI
import Combine

/// 메뉴바 오버레이 윈도우(가사)의 생명주기를 관리
final class MenuBarOverlayManager {
    private var lyricWindow: MenuBarOverlayWindow?
    private var hostingView: NSHostingView<MenuBarOverlayView>?

    private var screenObserver: Any?
    private var spaceObserver: Any?
    private var presentationObserver: NSKeyValueObservation?
    private var spaceRecheck: DispatchWorkItem?
    private weak var lyricViewModel: LyricViewModel?

    /// 뷰에 주입하는 레이아웃 값 — rootView 교체 없이 값만 갱신해 뷰 내부 @State를 보존
    private let layoutModel = OverlayLayoutModel()
    private var preferredPlacement: LyricPlacement = .right
    private var currentTargetScreen: OverlayScreen = .builtIn

    private var iconRects: [CGRect] = []
    private var iconTimer: AnyCancellable?
    private var defaultsObserver: AnyCancellable?
    private var scanID: UUID?
    private var autoFit: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.fullLyricsAutoFit) as? Bool ?? SettingsDefault.fullLyricsAutoFit
    }
    private var fallbackWidth: Double {
        max(UserDefaults.standard.double(forKey: SettingsKey.iconFallbackWidth), SettingsDefault.iconFallbackWidth)
    }
    private var fillsHiddenFullscreen: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.fillWhenFullscreenMenuHidden) as? Bool
            ?? SettingsDefault.fillWhenFullscreenMenuHidden
    }

    private struct IconSettings: Equatable {
        let enabled: Bool
        let width: Double
        let fillsHiddenFullscreen: Bool
    }

    private func watchIconSettings() {
        defaultsObserver = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .compactMap { [weak self] _ -> IconSettings? in
                guard let self else { return nil }
                return IconSettings(enabled: self.autoFit, width: self.fallbackWidth,
                                    fillsHiddenFullscreen: self.fillsHiddenFullscreen)
            }
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.refreshSpaceLayout()
            }
        configureIconScan()
    }

    private func configureIconScan() {
        guard layoutModel.placement.isFull, autoFit, !layoutModel.fillsHiddenFullscreen else {
            iconTimer = nil
            scanID = nil
            iconRects = []
            return
        }
        guard iconTimer == nil else { return }
        iconTimer = Timer.publish(every: 5, tolerance: 1, on: .main, in: .common)
            .autoconnect().sink { [weak self] _ in self?.scanIcons() }
        scanIcons()
    }

    private func scanIcons() {
        guard scanID == nil, iconTimer != nil else { return }
        let id = UUID()
        scanID = id
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy != .prohibited || $0.bundleIdentifier == "com.apple.controlcenter"
        }.map(\.processIdentifier)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let rects = MenuBarIconBounds.read(apps: apps)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.scanID == id else { return }
                self.scanID = nil
                self.iconRects = rects
                self.resizeWindow()
            }
        }
    }

    private func resizeWindow(immediately: Bool = false) {
        guard let window = lyricWindow,
              let frame = calculateFrame(for: layoutModel.placement) else { return }
        if layoutModel.menuBarHeight != frame.height { layoutModel.menuBarHeight = frame.height }
        guard window.frame != frame else { return }
        if immediately {
            window.setFrame(frame, display: true)
            window.setupTrackingArea()
            return
        }
        animateFrame(window, to: frame)
    }

    private func updateEffectivePlacement() {
        let fills: Bool
        if fillsHiddenFullscreen, let screen = currentTargetScreen.screen {
            fills = screen.isMenuHiddenInFullscreen
        } else {
            fills = false
        }
        if layoutModel.fillsHiddenFullscreen != fills { layoutModel.fillsHiddenFullscreen = fills }
        let placement = fills ? .full : preferredPlacement
        if layoutModel.placement != placement { layoutModel.placement = placement }
    }

    private func refreshSpaceLayout(immediately: Bool = false) {
        let wasFillingFullscreen = layoutModel.fillsHiddenFullscreen
        updateEffectivePlacement()
        configureIconScan()
        // 전체 화면에서 나오는 순간에는 창을 먼저 줄여 아이콘 위를 지나가지 않게 한다
        resizeWindow(immediately: immediately || (wasFillingFullscreen && !layoutModel.fillsHiddenFullscreen))
    }

    /// 오버레이를 표시합니다 (전체 재구성)
    func show(
        lyricViewModel: LyricViewModel,
        placement: LyricPlacement,
        alignment: LyricAlignment,
        targetScreen: OverlayScreen = .builtIn
    ) {
        self.lyricViewModel = lyricViewModel
        preferredPlacement = placement
        layoutModel.alignment = alignment
        self.currentTargetScreen = targetScreen
        rebuildWindow()
    }

    /// 배치·정렬 변경 시 기존 창과 가사 상태를 유지
    func update(placement: LyricPlacement, alignment: LyricAlignment) {
        guard preferredPlacement != placement || layoutModel.alignment != alignment else { return }
        preferredPlacement = placement
        layoutModel.alignment = alignment
        // 숨겨진 상태에서는 설정만 보관하고 다음 표시 시 적용
        guard lyricWindow != nil else { return }
        refreshSpaceLayout()
    }

    private func animateFrame(_ window: MenuBarOverlayWindow, to frame: NSRect) {
        // 가사 정렬과 같은 곡선으로 이동해 창과 내용이 따로 튀지 않게 함
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                ? 0 : OverlayLayoutModel.transitionDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak window] in
            window?.setupTrackingArea()
        })
    }

    private func rebuildWindow() {
        hide()

        guard let viewModel = lyricViewModel else { return }
        updateEffectivePlacement()
        guard let frame = calculateFrame(for: layoutModel.placement) else { return }

        layoutModel.menuBarHeight = frame.height
        let window = MenuBarOverlayWindow(contentRect: frame)
        let hosting = NSHostingView(rootView: makeRootView(viewModel: viewModel))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = hosting
        window.setFrame(frame, display: true)
        window.setupTrackingArea()
        window.orderFrontRegardless()
        window.alphaValue = 1.0
        // 데스크탑 전환 중에도 사라지지 않도록 Space 시스템에서 분리 (실패 시 무해)
        SpaceDetachment.detach(window)

        self.hostingView = hosting
        self.lyricWindow = window
        watchIconSettings()

        // 화면 구성 변경 시 프레임 재계산
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.scanID = nil
            self.iconRects = []
            self.refreshSpaceLayout(immediately: true)
            self.scanIcons()
        }

        // 데스크탑(Space) 전환 후 창이 뒤로 밀리거나 사라져 보이는 경우 재표시
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.lyricWindow?.orderFrontRegardless()
            self.refreshSpaceLayout()
            self.scanIcons()

            // 전환 도중에는 WindowServer 정보가 이전 화면을 가리킬 수 있다
            self.spaceRecheck?.cancel()
            let recheck = DispatchWorkItem { [weak self] in self?.refreshSpaceLayout() }
            self.spaceRecheck = recheck
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: recheck)
        }
        presentationObserver = NSApp.observe(\.currentSystemPresentationOptions, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lyricWindow != nil else { return }
                self.refreshSpaceLayout()
            }
        }
    }

    private func makeRootView(viewModel: LyricViewModel) -> MenuBarOverlayView {
        MenuBarOverlayView(lyricViewModel: viewModel, layout: layoutModel)
    }

    /// 오버레이가 현재 표시 중인지
    var isVisible: Bool { lyricWindow != nil }

    /// 진행 중인 페이드아웃 식별자. nil이면 페이드아웃 중이 아님
    private var hideToken: UUID?

    /// 오버레이를 숨깁니다
    /// - Parameter animated: true면 창을 페이드아웃한 뒤 닫는다 (재생 중지 등 자연스러운 퇴장)
    func hide(animated: Bool = false) {
        guard let window = lyricWindow else { return }

        if animated {
            let token = UUID()
            hideToken = token
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.8
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak window] in
                // 취소됐거나(cancelHide) 페이드 중 새 창이 만들어졌으면 건드리지 않음
                guard let self, let window,
                      self.hideToken == token,
                      self.lyricWindow === window else { return }
                self.hideToken = nil
                self.tearDown()
            })
        } else {
            hideToken = nil
            tearDown()
        }
    }

    /// 진행 중인 페이드아웃을 취소하고 오버레이를 되살립니다 (페이드 도중 재생 재개 등)
    func cancelHide() {
        guard hideToken != nil, let window = lyricWindow else { return }
        hideToken = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }
    }

    private func tearDown() {
        // 창의 contentView 연결을 먼저 끊는다 — 이렇게 해야 NSHostingView가 창
        // 계층에서 즉시 빠지며 내부 디스플레이 링크(TimelineView 구동)가 확실히
        // 멈춘다. 이 단계가 없으면 창이 늦게 해제될 때까지 배경 blob·shimmer의
        // TimelineView가 오프스크린에서 계속 30fps로 렌더돼 유휴 CPU를 먹는다.
        lyricWindow?.contentView = nil
        lyricWindow?.close()
        lyricWindow = nil
        hostingView = nil
        defaultsObserver = nil
        presentationObserver = nil
        spaceRecheck?.cancel()
        spaceRecheck = nil
        iconTimer = nil
        scanID = nil
        iconRects = []

        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }

        if let observer = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceObserver = nil
        }
    }

    // MARK: - 프레임 계산

    /// 메뉴바 전체 너비를 덮는 프레임 (full 모드)
    private func calculateFullFrame() -> NSRect? {
        guard let screen = currentTargetScreen.screen else { return nil }
        let screenFrame = screen.frame
        let overlayHeight = screen.menuBarOverlayHeight
        let verticalPosition = screenFrame.maxY - overlayHeight + 1
        var bar = screen.quartzFrame
        bar.size.height = overlayHeight
        let inset = autoFit && !layoutModel.fillsHiddenFullscreen
            ? MenuBarIconBounds.reservedWidth(in: bar, icons: iconRects, fallback: fallbackWidth)
            : 0
        return NSRect(x: screenFrame.minX, y: verticalPosition, width: screenFrame.width - inset, height: overlayHeight)
    }

    /// 배치에 맞는 프레임을 계산합니다 (left/right는 노치 기준 한쪽, full은 전체)
    private func calculateFrame(for placement: LyricPlacement) -> NSRect? {
        if placement.isFull { return calculateFullFrame() }

        guard let screen = currentTargetScreen.screen else { return nil }

        let screenFrame = screen.frame
        let overlayHeight = screen.menuBarOverlayHeight
        let verticalPosition = screenFrame.maxY - overlayHeight + 1

        // 노치 모서리 곡률과 자연스럽게 연결하기 위한 확장값
        let notchCornerInset: CGFloat = 14

        if #available(macOS 12.0, *) {
            switch placement {
            case .right:
                if let rightArea = screen.auxiliaryTopRightArea {
                    return NSRect(
                        x: rightArea.origin.x - notchCornerInset,
                        y: verticalPosition,
                        width: rightArea.width + notchCornerInset,
                        height: overlayHeight
                    )
                }
            case .left:
                if let leftArea = screen.auxiliaryTopLeftArea {
                    return NSRect(
                        x: leftArea.origin.x,
                        y: verticalPosition,
                        width: leftArea.width + notchCornerInset,
                        height: overlayHeight
                    )
                }
            case .full:
                return calculateFullFrame()
            }
        }

        // 노치가 없는 Mac (fallback): 화면의 절반
        let halfWidth = screenFrame.width / 2
        switch placement {
        case .right:
            return NSRect(x: screenFrame.midX, y: verticalPosition, width: halfWidth, height: overlayHeight)
        case .left:
            return NSRect(x: screenFrame.minX, y: verticalPosition, width: halfWidth, height: overlayHeight)
        case .full:
            return calculateFullFrame()
        }
    }

    deinit {
        hide()
    }
}

// MARK: - 하단 Dock 배경 매니저

/// 화면 하단 Dock 띠에 앨범 배경(blob)만 까는 오버레이의 생명주기를 관리.
/// 메뉴 막대의 움직임을 공유하고, 색 전환과 번짐은 레이어에서 처리한다.
final class DockBackgroundManager {
    private var window: DockBackgroundWindow?
    private var layerView: DockBackgroundLayerView?
    private var screenObserver: Any?
    private var spaceObserver: Any?
    private var artworkObserver: AnyCancellable?
    private var styleObserver: AnyCancellable?
    private var hideToken: UUID?
    /// 지금 표시돼야 하는 상태인지 (재생 중 + 설정 ON). 전환 재구성이 이 값을 존중해
    /// 정지 후엔 데스크탑 전환이 배경을 되살리지 않게 한다.
    private var wantsVisible = false
    private weak var lyricViewModel: LyricViewModel?
    private var targetScreen: OverlayScreen = .builtIn
    /// 빛 번짐(0~1) — 설정 슬라이더 값. 창 재생성 없이 레이어 마스크만 실시간 갱신
    private var spread: CGFloat = CGFloat(SettingsDefault.dockBackgroundSpread)
    /// Dock 띠가 창 높이에서 차지하는 비율 (마스크 solid 구간)
    private var solidFraction: CGFloat = 0.36

    var isVisible: Bool { window != nil }

    /// 빛 번짐 정도를 실시간 반영 (리프레임 없이 레이어 마스크만 갱신)
    func setSpread(_ value: CGFloat) {
        spread = min(max(value, 0), 1)
        layerView?.setMask(solidFraction: solidFraction, spread: spread)
    }

    func show(lyricViewModel: LyricViewModel, targetScreen: OverlayScreen) {
        self.lyricViewModel = lyricViewModel
        self.targetScreen = targetScreen
        wantsVisible = true
        setupObservers()   // 관찰자는 show~hide 동안 유지 (창 재구성과 분리)
        rebuildWindow()
    }

    /// 숨김 — animated면 메뉴바 오버레이와 동일하게 0.8초 페이드아웃 후 제거
    func hide(animated: Bool = false) {
        wantsVisible = false
        guard let win = window else { removeObservers(); return }
        if animated {
            let token = UUID()
            hideToken = token
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.8
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                win.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak win] in
                guard let self, let win, self.hideToken == token, self.window === win else { return }
                self.hideToken = nil
                self.tearDown()
            })
        } else {
            tearDown()
        }
    }

    /// 페이드아웃 도중 재생 재개 시 되살림 (메뉴바 오버레이와 동일)
    func cancelHide() {
        guard hideToken != nil, let win = window else { return }
        hideToken = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            win.animator().alphaValue = 1
        }
    }

    /// 화면 구성·데스크탑 전환 관찰자 설정 (한 번만). 창 존재와 무관하게 유지되므로
    /// 전체화면에서 돌아왔을 때 다시 표시할 수 있다.
    private func setupObservers() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in self?.rebuildWindow() }
        }
        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // 전환 직후엔 Dock 창 상태가 아직 갱신 전이라, 정착할 시간을 준 뒤 현재 Space 기준 재구성
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    self?.rebuildWindow()
                }
            }
        }
    }

    /// 창만 재구성 (관찰자는 유지). 재생 중 + Dock 보이는 데스크탑 + Dock 띠일 때만 창을 만든다.
    /// Dock이 안 보이는 전체화면 Space면 창을 만들지 않고, 돌아오면 관찰자가 다시 호출해 표시.
    private func rebuildWindow() {
        destroyWindow()
        guard wantsVisible, let viewModel = lyricViewModel, let screen = targetScreen.screen,
              isDockVisible(on: screen), let strip = screen.bottomDockStrip else { return }

        // Dock 영역은 꽉 채우고, 위로 빛이 새어 올라갈 여유를 넉넉히 둔다 (무드등 — 도달 거리는 spread로 조절)
        let extra = strip.height * 1.8
        let full = CGRect(x: strip.minX, y: strip.minY, width: strip.width, height: strip.height + extra)
        solidFraction = strip.height / full.height

        let view = DockBackgroundLayerView(
            colors: dockColors(from: viewModel),
            solidFraction: solidFraction,
            spread: spread
        )
        view.frame = CGRect(origin: .zero, size: full.size)
        view.autoresizingMask = [.width, .height]

        let win = DockBackgroundWindow(contentRect: full)
        win.contentView = view
        win.setFrame(full, display: true)
        win.orderFrontRegardless()   // 레벨이 Dock보다 낮아 Dock 뒤에 놓임
        win.alphaValue = 1
        self.window = win
        self.layerView = view

        // 곡(앨범 아트)이 바뀌면 레이어 색만 crossfade — 매 프레임 재평가가 아니라 색 변경 1회
        styleObserver = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .map { _ in UserDefaults.standard.string(forKey: SettingsKey.albumColorMode) ?? SettingsDefault.albumColorMode.rawValue }
            .prepend(UserDefaults.standard.string(forKey: SettingsKey.albumColorMode) ?? SettingsDefault.albumColorMode.rawValue)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                guard let self, let vm = self.lyricViewModel else { return }
                self.layerView?.setColors(self.dockColors(from: vm))
            }
        artworkObserver = viewModel.$currentArtwork
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let v = self.layerView, let vm = self.lyricViewModel else { return }
                v.setColors(self.dockColors(from: vm))
            }
    }

    /// 앨범 아트에서 blob 4색 추출 (메뉴바 오버레이와 같은 방식 재사용)
    private func dockColors(from viewModel: LyricViewModel) -> [NSColor] {
        guard let art = viewModel.currentArtwork else { return [] }
        let raw = UserDefaults.standard.string(forKey: SettingsKey.albumColorMode) ?? SettingsDefault.albumColorMode.rawValue
        let mode = AlbumColorMode(rawValue: raw) ?? .dominant
        return MenuBarOverlayView.backgroundPalette(from: art, mode: mode)
    }

    private func destroyWindow() {
        artworkObserver?.cancel()
        artworkObserver = nil
        styleObserver = nil
        window?.contentView = nil
        window?.close()
        window = nil
        layerView = nil
        hideToken = nil
    }

    private func removeObservers() {
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        if let observer = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceObserver = nil
        }
    }

    private func tearDown() {
        destroyWindow()
        removeObservers()
    }

    /// 대상 화면에 "보이는 Dock"이 있는지 — 일반 데스크탑엔 Dock 창(owner "Dock", 레벨 20)이
    /// 뜨지만 전체화면 Space·Dock 자동 숨김 상태에선 사라진다(실측). 이걸로 배경 표시 여부를 가른다.
    /// CGWindowList bounds는 화면 기록 권한 없이 읽을 수 있다 (statusIconsLeadingEdge와 동일 계열).
    private func isDockVisible(on screen: NSScreen) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let sf = screen.frame
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? sf.maxY
        let cg = CGRect(x: sf.minX, y: primaryMaxY - sf.maxY, width: sf.width, height: sf.height)
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))

        for info in windows {
            guard let owner = info[kCGWindowOwnerName as String] as? String, owner == "Dock",
                  let layer = info[kCGWindowLayer as String] as? Int, layer == dockLevel,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if bounds.intersects(cg) { return true }
        }
        return false
    }

    deinit { tearDown() }
}

/// 오버레이 뷰에 주입하는 레이아웃 값. Manager가 소유하고 값만 갱신한다
/// — NSHostingView rootView 교체는 뷰 내부 @State를 리셋하므로 사용하지 않는다
final class OverlayLayoutModel: ObservableObject {
    static let transitionDuration: TimeInterval = 0.45
    @Published var placement: LyricPlacement = .right
    @Published var alignment: LyricAlignment = .center
    @Published var menuBarHeight: CGFloat = 24
    @Published var fillsHiddenFullscreen = false
}

// MARK: - Dock 배경 (Core Animation)

/// Dock 배경 blob을 Core Animation 레이어로 그린다.
/// 위치와 크기만 갱신하고, 곡이 바뀔 때 색을 교체한다. 위로 번지는 정도는 레이어 마스크로 조절한다.
final class DockBackgroundLayerView: NSView {
    private static let glowHeights: [CGFloat] = [0.85, 1.08, 0.79, 0.98]
    private let baseLayer = CAGradientLayer()
    private let dimLayer = CALayer()
    private let fadeMask = CAGradientLayer()
    private let backgroundID = UUID()
    private var glowLayers: [CALayer] = []
    private var wrapLayers: [[CAGradientLayer]] = []
    private var motionUpdates: AnyCancellable?

    private var solidFraction: CGFloat
    private var spread: CGFloat
    private var lastSize: CGSize = .zero
    private var lastBlobs: [AlbumBackgroundMotion.Blob] = []

    init(colors: [NSColor], solidFraction: CGFloat, spread: CGFloat) {
        self.solidFraction = solidFraction
        self.spread = spread
        super.init(frame: .zero)

        wantsLayer = true
        let root = CALayer()
        root.masksToBounds = true
        layer = root

        baseLayer.startPoint = CGPoint(x: 0, y: 0.5)
        baseLayer.endPoint = CGPoint(x: 1, y: 0.5)
        baseLayer.opacity = 0.55
        root.addSublayer(baseLayer)

        for _ in Self.glowHeights {
            let glow = CALayer()
            root.addSublayer(glow)
            glowLayers.append(glow)
            wrapLayers.append((-1...1).map { _ in
                let gradient = CAGradientLayer()
                gradient.type = .radial
                gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
                gradient.endPoint = CGPoint(x: 1, y: 1)
                gradient.locations = [0, 0.18, 0.38, 0.58, 0.8, 1]
                glow.addSublayer(gradient)
                return gradient
            })
        }

        // 색을 살짝 눌러 차분하게 (SwiftUI의 Color.black.opacity(0.25) 대응)
        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.10).cgColor
        root.addSublayer(dimLayer)

        // 아래(Dock)는 불투명, 위로 갈수록 투명 — 세로 그라데이션 마스크
        fadeMask.startPoint = CGPoint(x: 0.5, y: 0)   // 바닥
        fadeMask.endPoint = CGPoint(x: 0.5, y: 1)     // 천장
        root.mask = fadeMask

        setColors(colors)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        AlbumBackgroundMotion.shared.setVisible(window != nil, id: backgroundID)
        motionUpdates?.cancel()
        motionUpdates = nil
        guard window != nil else { return }
        applyMotion()
        motionUpdates = Timer.publish(every: AlbumBackgroundMotion.frameInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.applyMotion() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateGeometry()
    }

    override func layout() {
        super.layout()
        updateGeometry()
    }

    /// 앨범 색을 blob에 반영 (곡 전환 시 부드럽게 crossfade)
    func setColors(_ colors: [NSColor]) {
        CATransaction.begin()
        CATransaction.setDisableActions(baseLayer.colors == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        CATransaction.setAnimationDuration(1.2)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        let palette = colors.isEmpty ? [NSColor(white: 0.28, alpha: 1)] : colors
        baseLayer.colors = glowLayers.indices.map { palette[$0 % palette.count].cgColor }
        for (i, layers) in wrapLayers.enumerated() {
            let color = palette[i % palette.count]
            let opacity: [CGFloat] = [0.95, 0.88, 0.64, 0.32, 0.07, 0]
            let stops = opacity.map { color.withAlphaComponent($0).cgColor }
            for layer in layers { layer.colors = stops }
        }
        CATransaction.commit()
    }

    /// 빛 번짐(마스크) 실시간 갱신 — 창 재생성 없이
    func setMask(solidFraction: CGFloat, spread: CGFloat) {
        self.solidFraction = solidFraction
        self.spread = spread
        CATransaction.begin(); CATransaction.setDisableActions(true)
        applyMask()
        CATransaction.commit()
    }

    private func updateGeometry() {
        guard layer != nil, bounds.width > 0, bounds.height > 0, bounds.size != lastSize else { return }
        lastSize = bounds.size
        let b = bounds
        CATransaction.begin(); CATransaction.setDisableActions(true)
        baseLayer.frame = b
        dimLayer.frame = b
        fadeMask.frame = b
        applyMask()

        for glow in glowLayers { glow.frame = b }
        for (index, layers) in wrapLayers.enumerated() {
            let size = CGSize(width: b.width * 0.9, height: b.height * Self.glowHeights[index] * 2)
            for gradient in layers { gradient.bounds = CGRect(origin: .zero, size: size) }
        }
        CATransaction.commit()
        lastBlobs = []
        applyMotion()
    }

    private func applyMask() {
        let band = min(max(solidFraction, 0), 1)
        let s = min(max(spread, 0), 1)
        let start = band * 0.55
        let end = band + (1 - band) * (0.08 + s * 0.92)
        // 양 끝의 기울기가 0인 곡선으로 Dock 위쪽에 가로 경계가 생기는 것을 줄인다
        let steps = (0...20).map { CGFloat($0) / 20 }
        fadeMask.colors = steps.map { t in
            let alpha = 1 - t * t * (3 - 2 * t)
            return NSColor(white: 0, alpha: alpha).cgColor
        }
        fadeMask.locations = steps.map { NSNumber(value: Double(start + (end - start) * $0)) }
    }

    private func applyMotion() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let blobs = AlbumBackgroundMotion.shared.currentFrame().blobs
        guard blobs != lastBlobs else { return }
        lastBlobs = blobs

        // 메뉴 막대와 좌우 이동을 공유하고 Dock의 세로 번짐은 그대로 둔다.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, blob) in blobs.enumerated() {
            glowLayers[index].opacity = Float(blob.opacity)
            let y = bounds.height * (index.isMultiple(of: 2) ? 0.22 : 0.08)
            let scale = blob.radius / 0.45
            for (copy, gradient) in wrapLayers[index].enumerated() {
                let center = blob.center(for: copy - 1)
                gradient.isHidden = center == nil
                guard let center else { continue }
                gradient.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
                gradient.position = CGPoint(x: bounds.width * center, y: y)
            }
        }
        CATransaction.commit()
    }
}
