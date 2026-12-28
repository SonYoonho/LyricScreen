// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import AppKit
import SwiftUI

class FloatingPanel<Content: View>: NSPanel {
    @Binding var isPresented: Bool
    private var welcomeWash: CALayer?

    init(view: () -> Content,
         contentRect: NSRect,
         backing: NSWindow.BackingStoreType = .buffered,
         defer flag: Bool = false,
         isPresented: Binding<Bool>) {

        // 바인딩 변수 초기화
        self._isPresented = isPresented

        // NSPanel 초기화
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .fullSizeContentView],
                   backing: .buffered,
                   defer: flag)

        // 패널 설정
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary] // 모든 데스크탑/전체화면에서 노출

        backgroundColor = .clear
        alphaValue = 1
        isMovable = true
        isOpaque = false
        hasShadow = false // 외곽 그림자 제거 (순수 유리 느낌)

        let hostingView = NSHostingView(rootView: view().ignoresSafeArea())
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 20
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        hostingView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor

        contentView = hostingView
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown,
           !event.modifierFlags.contains(.control),
           let contentView,
           contentView.bounds.contains(contentView.convert(event.locationInWindow, from: nil)) {
            // SwiftUI 콘텐츠가 창 배경을 덮으므로 AppKit에 직접 드래그를 맡김
            performDrag(with: event)
            return
        }

        super.sendEvent(event)
    }

    func showWithEntrance(isAppLaunch: Bool) {
        guard !isVisible else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let playsWelcome = isAppLaunch && !reduceMotion
        let duration = reduceMotion ? 0.14 : (playsWelcome ? 0.58 : 0.32)
        let timing = CAMediaTimingFunction(name: .easeOut)

        alphaValue = 0
        orderFrontRegardless()
        contentView?.layoutSubtreeIfNeeded()

        clearWelcomeWash()
        if !reduceMotion, let layer = contentView?.layer {
            // 실제 창 좌표는 그대로 두고 둥근 표면만 오른쪽 위를 기준으로 펴진다
            let scale: CGFloat = 0.94
            let inset = (1 - scale) / 2
            let lift = layer.bounds.height * inset * (layer.isGeometryFlipped ? -1 : 1)
            let start = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                          tx: layer.bounds.width * inset, ty: lift)
            let reveal = CABasicAnimation(keyPath: "transform")
            reveal.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(start))
            reveal.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            reveal.timingFunction = timing
            reveal.duration = duration
            layer.add(reveal, forKey: "floatingEntrance")

            if playsWelcome { playWelcomeWash(on: layer) }
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = playsWelcome ? 0.28 : duration
            context.timingFunction = timing
            animator().alphaValue = 1
        }
    }

    private func playWelcomeWash(on surface: CALayer) {
        let size = surface.bounds.size
        guard size.width > 0, size.height > 0 else { return }

        // 별도의 외곽선 없이 실제 창의 연속 곡률 안에서만 빛을 퍼뜨린다
        let wash = CALayer()
        wash.frame = surface.bounds
        wash.isGeometryFlipped = surface.isGeometryFlipped
        wash.zPosition = 1
        wash.opacity = 0

        let glow = CAGradientLayer()
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 0.5)
        glow.locations = [0, 0.33, 0.68, 1]
        glow.colors = [
            NSColor(srgbRed: 0.81, green: 0.80, blue: 1, alpha: 0.59).cgColor,
            NSColor(srgbRed: 0.55, green: 0.51, blue: 1, alpha: 0.40).cgColor,
            NSColor(srgbRed: 0.29, green: 0.44, blue: 1, alpha: 0.16).cgColor,
            NSColor(srgbRed: 0.29, green: 0.44, blue: 1, alpha: 0).cgColor,
        ]
        glow.bounds = CGRect(x: 0, y: 0, width: size.width * 1.65, height: size.height * 1.70)
        glow.position = CGPoint(x: size.width * 0.5, y: size.height * (wash.isGeometryFlipped ? 0.29 : 0.71))
        wash.addSublayer(glow)

        let spread = CAKeyframeAnimation(keyPath: "transform.scale.x")
        spread.values = [0.42, 0.42, 0.87, 1]
        spread.keyTimes = [0, 0.16, 0.47, 1]
        spread.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeOut), count: 3)
        spread.duration = 1.80

        // 창이 먼저 불투명해진 뒤 가장 밝아지고, 한 박자 머물다 걷힌다
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [0, 0, 1, 0.80, 0]
        pulse.keyTimes = [0, 0.13, 0.36, 0.60, 1]
        pulse.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
        pulse.duration = spread.duration

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak wash] in
            guard let wash, self?.welcomeWash === wash else { return }
            self?.clearWelcomeWash()
        }
        welcomeWash = wash
        surface.addSublayer(wash)
        glow.add(spread, forKey: "spread")
        wash.add(pulse, forKey: "pulse")
        CATransaction.commit()
    }

    private func clearWelcomeWash() {
        welcomeWash?.removeFromSuperlayer()
        welcomeWash = nil
    }

    override func orderOut(_ sender: Any?) {
        clearWelcomeWash()
        super.orderOut(sender)
    }

    override func close() {
        super.close()
        isPresented = false
    }


    override var canBecomeKey: Bool {
        return true
    }

    override var canBecomeMain: Bool {
        return true
    }
}


// MARK: - FloatingPanelManager

/// 플로팅 가사 패널의 생명주기를 SwiftUI 뷰와 독립적으로 관리한다.
/// (설정 창을 닫아도 가사 창이 유지되도록 소유권을 코디네이터로 이관)
final class FloatingPanelManager {
    private static let frameName = "FloatingLyrics"
    private var panel: FloatingPanel<LyricsView>?

    /// 플로팅 패널을 생성(최초 1회) 후 표시한다.
    func show(viewModel: LyricViewModel, isAppLaunch: Bool = false) {
        if panel == nil {
            // 코디네이터가 소유하므로 isPresented 바인딩은 사용하지 않는 더미
            let dummy = Binding<Bool>(get: { true }, set: { _ in })
            let newPanel = FloatingPanel(
                view: { LyricsView(lyricViewModel: viewModel) },
                contentRect: CGRect(x: 0, y: 0, width: 320, height: 150),
                isPresented: dummy
            )
            newPanel.isReleasedWhenClosed = false
            if !newPanel.setFrameUsingName(Self.frameName, force: true) {
                positionAtTopRight(newPanel)
            }
            // 이후 위치는 AppKit이 기록한다
            _ = newPanel.setFrameAutosaveName(Self.frameName)
            panel = newPanel
        }
        guard let panel, !panel.isVisible else { return }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
            positionAtTopRight(panel)
        }
        panel.showWithEntrance(isAppLaunch: isAppLaunch)
    }

    private func positionAtTopRight(_ panel: NSPanel) {
        let screen = NSApp.keyWindow?.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        guard let area = screen?.visibleFrame else {
            panel.center()
            return
        }
        let inset: CGFloat = 20
        panel.setFrameOrigin(CGPoint(x: max(area.minX, area.maxX - panel.frame.width - inset),
                                     y: max(area.minY, area.maxY - panel.frame.height - inset)))
    }

    /// 패널을 화면에서 숨긴다(인스턴스는 유지 — 위치 보존).
    func hide() {
        panel?.orderOut(nil)
    }

    /// 패널을 완전히 정리한다.
    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}
