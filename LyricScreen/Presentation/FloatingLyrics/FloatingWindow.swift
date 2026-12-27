// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import AppKit
import SwiftUI

class FloatingPanel<Content: View>: NSPanel {
    @Binding var isPresented: Bool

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
    private var panel: FloatingPanel<LyricsView>?

    /// 플로팅 패널을 생성(최초 1회) 후 표시한다.
    func show(viewModel: LyricViewModel) {
        if panel == nil {
            // 코디네이터가 소유하므로 isPresented 바인딩은 사용하지 않는 더미
            let dummy = Binding<Bool>(get: { true }, set: { _ in })
            let newPanel = FloatingPanel(
                view: { LyricsView(lyricViewModel: viewModel) },
                contentRect: CGRect(x: 0, y: 0, width: 320, height: 150),
                isPresented: dummy
            )
            newPanel.isReleasedWhenClosed = false
            newPanel.center()
            panel = newPanel
        }
        panel?.orderFront(nil)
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
