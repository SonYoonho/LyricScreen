// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import SwiftUI

/// 메뉴바 위에 표시되는 오버레이 윈도우
/// NSTrackingArea를 사용하여 hover 시 fade out, 떠나면 fade in
final class MenuBarOverlayWindow: NSPanel {
    private var trackingArea: NSTrackingArea?
    private var isMouseInside = false
    /// hover 페이드아웃 동안 커서 이탈을 감시하는 타이머
    /// (ignoresMouseEvents 상태에서는 mouseExited가 창에 도달하지 않는다)
    private var exitWatchTimer: Timer?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // 윈도우 속성 설정
        // 데스크탑 전환 생존은 SpaceDetachment(전용 Space 이동)가 담당한다.
        // collectionBehavior는 비워둔다 — .canJoinAllSpaces를 주면 Mission Control
        // 오버레이에까지 창이 남아 안 숨겨진다(실측 확인). 전용 Space에 들어가면
        // 전환에 안 휘말리면서 Mission Control에서는 자연스럽게 숨는다.
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = []
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
    }

    override func close() {
        exitWatchTimer?.invalidate()
        exitWatchTimer = nil
        super.close()
    }

    func setupTrackingArea() {
        guard let contentView = contentView else { return }

        if let existing = trackingArea {
            contentView.removeTrackingArea(existing)
        }

        let area = NSTrackingArea(
            rect: contentView.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        contentView.addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isMouseInside else { return }
        isMouseInside = true

        // Fade out: 메뉴바와 상호작용 가능하도록
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().alphaValue = 0.0
        } completionHandler: {
            if self.isMouseInside {
                self.ignoresMouseEvents = true
                // 이때부터 mouseExited가 오지 않으므로 커서 위치를 직접 감시
                // (데스크탑 전환 등으로 이벤트가 유실되면 투명 상태로 고착되던 문제)
                self.startExitWatch()
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        restoreFromHover()
    }

    /// 투명 상태 동안 커서가 창 영역을 벗어나는 순간을 감시해 복귀시킨다
    private func startExitWatch() {
        exitWatchTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if !self.frame.contains(NSEvent.mouseLocation) {
                self.restoreFromHover()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        exitWatchTimer = timer
    }

    /// hover 페이드아웃 상태에서 오버레이를 다시 표시
    private func restoreFromHover() {
        exitWatchTimer?.invalidate()
        exitWatchTimer = nil
        isMouseInside = false
        ignoresMouseEvents = false

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().alphaValue = 1.0
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 하단 Dock 배경 창

/// 화면 하단 Dock 띠에 앨범 배경을 까는 창. Dock보다 낮은 레벨이라 Dock 아이콘이 위에 뜨고,
/// 클릭은 통과시켜 Dock·데스크탑 상호작용을 방해하지 않는다. (배경 전용, hover 없음)
final class DockBackgroundWindow: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Dock(=dockWindow 레벨)보다 한 단계 낮게 → Dock 뒤 배경
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        // canJoinAllSpaces를 주면 전체화면 Space에도 배경이 남는다 → 현재 데스크탑에만 표시
        // (전체화면 앱 Space엔 Dock이 없으므로 배경도 나오면 안 됨)
        collectionBehavior = [.ignoresCycle]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true          // 배경이라 클릭 통과
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension NSScreen {
    var menuBarOverlayHeight: CGFloat {
        max(frame.maxY - visibleFrame.maxY, safeAreaInsets.top, 24)
    }

    var isMenuHiddenInFullscreen: Bool {
        let presentation = NSApp.currentSystemPresentationOptions
        let hidesMenu = presentation.contains(.autoHideMenuBar) || presentation.contains(.hideMenuBar)
        let isFullscreen = presentation.contains(.fullScreen)
        if NSScreen.screens.count == 1, isFullscreen { return hidesMenu }

        // 시스템 표시 옵션은 활성 앱 기준이라 배치 대상 디스플레이의 창과도 대조한다
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screenFrame = quartzFrame
        let mainMenuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let fullscreenBackdropLevel = Int(CGWindowLevelForKey(.desktopWindow)) + 1
        let barHeight = menuBarOverlayHeight
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var hasFullscreenBackdrop = false
        var hasUnnamedBackdrop = false
        var hasFullscreenAppWindow = false
        var hasVisibleMenuBar = false

        for window in windows {
            guard let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary),
                  screenFrame.intersects(bounds),
                  (window[kCGWindowAlpha as String] as? Double ?? 0) > 0 else { continue }
            let layer = window[kCGWindowLayer as String] as? Int
            let hasScreenWidth = abs(bounds.minX - screenFrame.minX) <= 2 && abs(bounds.maxX - screenFrame.maxX) <= 2

            if layer == mainMenuLevel, hasScreenWidth,
               abs(bounds.minY - screenFrame.minY) <= 2, bounds.height <= barHeight + 4 {
                hasVisibleMenuBar = true
            }

            guard hasScreenWidth, abs(bounds.maxY - screenFrame.maxY) <= 2,
                  abs(bounds.minY - screenFrame.minY) <= barHeight + 2 else { continue }
            if window[kCGWindowOwnerName as String] as? String == "Dock" {
                if window[kCGWindowName as String] as? String == "Fullscreen Backdrop" {
                    hasFullscreenBackdrop = true
                } else if layer == fullscreenBackdropLevel, abs(bounds.minY - screenFrame.minY) <= 2 {
                    hasUnnamedBackdrop = true
                }
            } else if let frontPID, frontPID != getpid(), layer == 0,
                      window[kCGWindowOwnerPID as String] as? pid_t == frontPID {
                hasFullscreenAppWindow = true
            }
        }

        if isFullscreen, hasFullscreenAppWindow || hasFullscreenBackdrop || hasUnnamedBackdrop { return hidesMenu }
        // 창 이름이 없으면 Dock 배경 레벨과 활성 앱의 창 크기를 함께 확인한다
        let matchesFullscreen = hasFullscreenBackdrop || (hasUnnamedBackdrop && hasFullscreenAppWindow)
        return matchesFullscreen && !hasVisibleMenuBar
    }

    var quartzFrame: CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? frame.maxY
        return CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    /// 하단 Dock이 예약한 영역 (전체 폭 × Dock 높이). AppKit 좌표(y 위로).
    /// Dock이 하단에 없거나 자동 숨김이면 nil (그 경우 배경을 깔지 않음).
    var bottomDockStrip: CGRect? {
        let inset = visibleFrame.minY - frame.minY
        guard inset > 1 else { return nil }
        return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: inset)
    }
}

// MARK: - Space 분리 (데스크탑 전환 생존)

/// 창을 전용 고레벨 Space에 넣어 데스크탑 전환 중에도 사라지지 않게 한다.
///
/// 공개 API(canJoinAllSpaces·stationary·최상위 레벨)로는 전환 애니메이션 동안 창이
/// 함께 사라진다 — 전 조합 실측으로 확인. Alcove·boring.notch가 쓰는 SkyLight
/// 비공개 API 기법으로, 앱 전용 관리 Space를 하나 만들어 항상 표시 상태로 두고
/// 오버레이 창을 그 Space로 이동시킨다 (SkyLightWindow 패키지의 순서 그대로).
///
/// App Sandbox가 켜져 있으면 WindowServer가 이 호출을 거부하므로 샌드박스 비활성 필요.
/// 심볼 조회·호출이 실패하면 아무것도 하지 않는다 (기존 동작 유지).
enum SpaceDetachment {
    private typealias MainConnectionIDFn = @convention(c) () -> Int32
    private typealias SpaceCreateFn = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias ShowSpacesFn = @convention(c) (Int32, CFArray) -> Void
    private typealias AddWindowsFn = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void

    private struct SkyLight {
        let connection: Int32
        let spaceCreate: SpaceCreateFn
        let setAbsoluteLevel: SpaceSetAbsoluteLevelFn
        let showSpaces: ShowSpacesFn
        let addWindows: AddWindowsFn
    }

    private static let skyLight: SkyLight? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let cidSym = dlsym(handle, "SLSMainConnectionID"),
              let createSym = dlsym(handle, "SLSSpaceCreate"),
              let levelSym = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let showSym = dlsym(handle, "SLSShowSpaces"),
              let addSym = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        return SkyLight(
            connection: unsafeBitCast(cidSym, to: MainConnectionIDFn.self)(),
            spaceCreate: unsafeBitCast(createSym, to: SpaceCreateFn.self),
            setAbsoluteLevel: unsafeBitCast(levelSym, to: SpaceSetAbsoluteLevelFn.self),
            showSpaces: unsafeBitCast(showSym, to: ShowSpacesFn.self),
            addWindows: unsafeBitCast(addSym, to: AddWindowsFn.self)
        )
    }()

    /// 앱 전용 관리 Space (앱 수명 동안 1개 재사용)
    private static var managedSpace: UInt64?

    /// notification-center-at-screen-lock 레벨 (400) — 메뉴바보다 위, 전환에 안 휘말림
    private static let spaceAbsoluteLevel: Int32 = 400

    /// 창을 전용 Space로 이동한다. 창이 아직 등록되기 전(windowNumber<=0)이면 재시도한다.
    static func detach(_ window: NSWindow, retriesLeft: Int = 5) {
        guard let sky = skyLight else { return }
        guard window.windowNumber > 0 else {
            scheduleRetry(window, retriesLeft: retriesLeft)
            return
        }
        let space = ensureManagedSpace(sky)
        let windowIDs = [NSNumber(value: window.windowNumber)] as CFArray
        sky.addWindows(sky.connection, space, windowIDs, 7)
    }

    private static func ensureManagedSpace(_ sky: SkyLight) -> UInt64 {
        if let space = managedSpace { return space }
        let space = sky.spaceCreate(sky.connection, 1, 0)
        sky.setAbsoluteLevel(sky.connection, space, spaceAbsoluteLevel)
        sky.showSpaces(sky.connection, [NSNumber(value: space)] as CFArray)
        managedSpace = space
        return space
    }

    private static func scheduleRetry(_ window: NSWindow, retriesLeft: Int) {
        guard retriesLeft > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak window] in
            guard let window else { return }
            detach(window, retriesLeft: retriesLeft - 1)
        }
    }
}
