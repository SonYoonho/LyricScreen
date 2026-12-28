// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import SwiftUI

// MARK: - 웰컴 애니메이션 (앱 시작)

/// 앱 시작 시 1회 재생되는 웰컴 시퀀스를 전용 투명 패널에서 재생한다.
/// ① 빛이 화면 아래에서 메뉴바로 솟아오름 → ② 노치 중앙에서 양끝으로 그라데이션 버스트
/// → ③ 페이드아웃하며 실제 오버레이로 핸드오프.
final class WelcomeAnimationController {
    private var window: NSPanel?

    /// - Parameter onHandoff: 버스트가 페이드아웃을 시작하는 시점에 호출 —
    ///   이때 실제 오버레이를 띄우면 크로스페이드로 자연스럽게 전환된다.
    func play(on screen: NSScreen?, onHandoff: @escaping () -> Void) {
        guard window == nil, let screen = screen ?? NSScreen.main else {
            onHandoff()
            return
        }

        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // 오버레이(maximumWindow − 3)보다 한 단계 위 — 핸드오프 시 오버레이가 아래에서 드러남
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)) - 2)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false

        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        let rootView = WelcomeAnimationView(
            menuBarHeight: menuBarHeight,
            onHandoff: { [weak self, weak panel] in
                guard let panel, self?.window === panel else { return }
                onHandoff()
            },
            onDone: { [weak self, weak panel] in
                guard let panel, self?.window === panel else { return }
                self?.cancel()
            }
        )

        self.window = panel
        panel.contentView = NSHostingView(rootView: rootView)
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        // 웰컴 재생 중 데스크탑 전환에도 유지되도록 Space에서 분리 (실패 시 무해)
        SpaceDetachment.detach(panel)
    }

    func cancel() {
        let panel = window
        window = nil
        panel?.contentView = nil
        panel?.close()
    }
}

private struct WelcomeAnimationView: View {
    let menuBarHeight: CGFloat
    var onHandoff: () -> Void
    var onDone: () -> Void

    @State private var burstVisible = false
    @State private var burstExpanded = false
    @State private var fadeOut = false

    /// 노치(중앙) 기준 좌우 대칭 — 파랑 → 보라 → 흰빛 톤
    private let burstColors: [Color] = [
        Color(red: 0.40, green: 0.60, blue: 1.00),  // 블루
        Color(red: 0.48, green: 0.42, blue: 1.00),  // 인디고
        Color(red: 0.66, green: 0.52, blue: 1.00),  // 바이올렛
        Color(red: 0.93, green: 0.90, blue: 1.00),  // 흰 라벤더 (노치 중앙)
        Color(red: 0.66, green: 0.52, blue: 1.00),
        Color(red: 0.48, green: 0.42, blue: 1.00),
        Color(red: 0.40, green: 0.60, blue: 1.00)
    ]

    var body: some View {
        ZStack(alignment: .top) {
            if burstVisible {
                burst
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(fadeOut ? 0 : 1)
        .onAppear(perform: runSequence)
    }

    // MARK: ② 노치 → 양끝 그라데이션 버스트 (일렁이는 오로라 + 아래로 번지는 빛)

    private var burst: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate

            ZStack(alignment: .top) {
                // 번짐(bloom) — 메뉴바 아래로 부드럽게 새어나오는 빛
                auroraGradient(t: t)
                    .frame(height: menuBarHeight)
                    .blur(radius: 26)
                    .opacity(0.4)
                    .offset(y: 10)

                auroraGradient(t: t)
                    .frame(height: menuBarHeight)
                    .blur(radius: 12)
                    .opacity(0.65)
                    .offset(y: 4)

                // 본체
                auroraGradient(t: t)
                    .frame(height: menuBarHeight)
            }
        }
        .scaleEffect(x: burstExpanded ? 1 : 0.012, y: 1, anchor: .top)
        .opacity(burstExpanded ? 1 : 0.9)
    }

    /// 일렁이는 오로라 그라데이션 한 겹 (본체·bloom이 공유)
    private func auroraGradient(t: TimeInterval) -> some View {
        ZStack {
            LinearGradient(colors: burstColors, startPoint: .leading, endPoint: .trailing)

            RadialGradient(
                colors: [Color.white.opacity(0.55), .clear],
                center: UnitPoint(x: 0.5 + sin(t * 1.1) * 0.3, y: 0.5),
                startRadius: 0, endRadius: 260
            )
            RadialGradient(
                colors: [Color(red: 0.45, green: 0.65, blue: 1.0).opacity(0.75), .clear],
                center: UnitPoint(x: 0.22 + cos(t * 0.8) * 0.2, y: 0.5),
                startRadius: 0, endRadius: 220
            )
            RadialGradient(
                colors: [Color(red: 0.70, green: 0.55, blue: 1.0).opacity(0.75), .clear],
                center: UnitPoint(x: 0.78 + sin(t * 0.92) * 0.2, y: 0.5),
                startRadius: 0, endRadius: 220
            )
        }
        .hueRotation(.degrees(sin(t * 0.6) * 14))   // 색 자체도 은은하게 순환
    }

    // MARK: 시퀀스

    private func runSequence() {
        // ① 노치 중앙에서 양끝으로 오로라 버스트가 spring으로 펼쳐짐
        burstVisible = true
        withAnimation(.spring(duration: 1.1, bounce: 0.2)) {
            burstExpanded = true
        }

        // ② 오로라 일렁임 유지 후
        // ③ 핸드오프 — 실제 오버레이가 아래에서 등장하는 동안 천천히 페이드아웃 (크로스페이드)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            onHandoff()
            withAnimation(.easeOut(duration: 1.2)) {
                fadeOut = true
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.4) {
            onDone()
        }
    }
}
