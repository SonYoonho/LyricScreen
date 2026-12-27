// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI

@main
struct LyricScreenApp: App {
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        // 메뉴바 상시 아이콘 — 백그라운드 앱의 진입점(설정 열기 / 종료)
        MenuBarExtra {
            MenuBarCommands(lyricViewModel: coordinator.lyricViewModel)
        } label: {
            Image(systemName: "music.note")
        }

        // 설정 창 (메뉴바 → 설정 열기)
        // Settings 씬은 타이틀바 밴드·크기 재조정을 강제하므로,
        // 크롬을 완전히 제어할 수 있는 일반 Window를 사용한다.
        Window("LyricScreen 설정", id: "settings") {
            Home(coordinator: coordinator)
                .background(SettingsWindowConfigurator())
        }
        .defaultSize(width: 660, height: 610)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)   // 앱 시작 시 자동으로 열리지 않음
        .restorationBehavior(.disabled)       // 재실행 시 복원되지 않음
    }
}

// MARK: - 메뉴바 메뉴

private struct MenuBarCommands: View {
    @ObservedObject var lyricViewModel: LyricViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("설정 열기…") {
            // 백그라운드(.accessory) 상태에서는 창이 뒤에 열리므로
            // Dock 표시 → 앱 활성화 → 창 전면 배치를 명시적으로 보장한다
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "settings")
            NSApp.activate()

            DispatchQueue.main.async {
                settingsWindow()?.makeKeyAndOrderFront(nil)
            }
            // 창 생성이 늦는 경우 대비 한 번 더
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.activate()
                settingsWindow()?.makeKeyAndOrderFront(nil)
            }
        }
        .keyboardShortcut(",", modifiers: .command)

        Link("가사 제공 · LRCLIB", destination: URL(string: "https://lrclib.net")!)
        Button("가사 다시 찾기") { lyricViewModel.retryLyrics() }
            .disabled(lyricViewModel.currentTitle.isEmpty || lyricViewModel.isFetching)

        Divider()

        Button("LyricScreen 종료") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}

/// SwiftUI Window(id: "settings")로 만들어진 NSWindow를 찾는다
private func settingsWindow() -> NSWindow? {
    NSApp.windows.first {
        $0.identifier?.rawValue.contains("settings") == true || $0.title == "LyricScreen 설정"
    }
}

// MARK: - 설정 창 Dock 아이콘 동적 전환

/// 설정 창이 열려 있는 동안에만 Dock 아이콘(.regular)을 표시하고,
/// 창이 닫히면 .accessory(백그라운드)로 되돌린다.
private struct SettingsWindowConfigurator: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }

            // 설정 창 등장 → Dock 아이콘 표시 + 앞으로 가져오기
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()

            window.center()
            window.makeKeyAndOrderFront(nil)

            // 창 닫힘 → Dock 아이콘 숨김 (앱은 백그라운드로 계속 실행)
            context.coordinator.closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { _ in
                NSApp.setActivationPolicy(.accessory)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let observer = coordinator.closeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    final class Coordinator {
        var closeObserver: NSObjectProtocol?
    }
}
