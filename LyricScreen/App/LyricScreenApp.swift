// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI

@main
struct LyricScreenApp: App {
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        // 메뉴바 상시 아이콘 — 백그라운드 앱의 진입점(설정 열기 / 종료)
        MenuBarExtra("LyricScreen", image: "MenuBarIcon") {
            MenuBarCommands(lyricViewModel: coordinator.lyricViewModel)
        }

        // 평소에는 메뉴바에 머물고 사용자가 설정을 열 때만 창을 띄운다
        // Settings 씬은 타이틀바 밴드·크기 재조정을 강제하므로,
        // 크롬을 완전히 제어할 수 있는 일반 Window(.hiddenTitleBar)를 사용한다.
        Window("LyricScreen 설정", id: "settings") {
            Home(coordinator: coordinator)
                .background(SettingsWindowConfigurator())
        }
        .defaultSize(width: 660, height: 610)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)         // 시스템 설정/Alcove식 통합 툴바 (신호등 위치·반투명 사이드바)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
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
    func makeNSView(context: Context) -> WindowAttachment { WindowAttachment() }

    func updateNSView(_ nsView: WindowAttachment, context: Context) {}

    final class WindowAttachment: NSView {
        private weak var configuredWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, configuredWindow !== window else { return }
            NotificationCenter.default.removeObserver(self)
            configuredWindow = window
            NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                                   name: NSWindow.willCloseNotification, object: window)

            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window,
                      self.configuredWindow === window else { return }
                NSApp.setActivationPolicy(.regular)
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
            }
        }

        @objc private func windowWillClose(_ notification: Notification) {
            configuredWindow = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
