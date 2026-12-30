// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI

@main
struct LyricScreenApp: App {
    @StateObject private var coordinator = AppCoordinator()
    @NSApplicationDelegateAdaptor(AppUpdates.self) private var updates

    var body: some Scene {
        // 메뉴바 상시 아이콘 — 백그라운드 앱의 진입점(설정 열기 / 종료)
        MenuBarExtra("LyricScreen", image: "MenuBarIcon") {
            MenuBarCommands(lyricViewModel: coordinator.lyricViewModel, updates: updates)
        }

        // 평소에는 메뉴바에 머물고 사용자가 설정을 열 때만 창을 띄운다
        // Settings 씬은 타이틀바 밴드·크기 재조정을 강제하므로,
        // 크롬을 완전히 제어할 수 있는 일반 Window(.hiddenTitleBar)를 사용한다.
        Window("LyricScreen 설정", id: "settings") {
            Home(coordinator: coordinator, updates: updates)
                .background(SettingsWindowConfigurator(updates: updates))
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                }
        }
        .defaultSize(width: 660, height: 610)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)         // 시스템 설정/Alcove식 통합 툴바 (신호등 위치·반투명 사이드바)
        .defaultPosition(.center)
        .defaultLaunchBehavior(updates.installedVersion == nil ? .suppressed : .presented)
        .restorationBehavior(.disabled)       // 재실행 시 복원되지 않음
    }
}

// MARK: - 메뉴바 메뉴

private struct MenuBarCommands: View {
    @ObservedObject var lyricViewModel: LyricViewModel
    @ObservedObject var updates: AppUpdates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("설정 열기…", action: showSettings)
        .keyboardShortcut(",", modifiers: .command)

        Link("가사 제공 · LRCLIB", destination: URL(string: "https://lrclib.net")!)
        Button("가사 다시 찾기") { lyricViewModel.retryLyrics() }
            .disabled(lyricViewModel.currentTitle.isEmpty || lyricViewModel.isFetching)

        Divider()

        Button("업데이트 확인…") {
            updates.requestSettingsCheck()
            showSettings()
        }
        .disabled(!updates.canCheck || updates.checkingInSettings)

        Button("LyricScreen 종료") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func showSettings() {
        NSApp.setActivationPolicy(.regular)
        if let window = SettingsWindowConfigurator.WindowAttachment.settingsWindow {
            SettingsWindowConfigurator.WindowAttachment.bringToFront(window)
        } else {
            openWindow(id: "settings")
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                SettingsWindowConfigurator.WindowAttachment.settingsWindow?.makeKeyAndOrderFront(nil)
            }
        }
    }
}

// MARK: - 설정 창 Dock 아이콘 동적 전환

/// 설정 창이 열려 있는 동안에만 Dock 아이콘(.regular)을 표시하고,
/// 창이 닫히면 .accessory(백그라운드)로 되돌린다.
private struct SettingsWindowConfigurator: NSViewRepresentable {
    let updates: AppUpdates

    func makeNSView(context: Context) -> WindowAttachment {
        WindowAttachment(updates: updates)
    }

    func updateNSView(_ nsView: WindowAttachment, context: Context) {}

    final class WindowAttachment: NSView {
        static private(set) weak var settingsWindow: NSWindow?
        private weak var configuredWindow: NSWindow?
        private weak var updates: AppUpdates?

        init(updates: AppUpdates) {
            self.updates = updates
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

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
                Self.settingsWindow = window
                Self.bringToFront(window)
                self.updates?.settingsDidOpen()
            }
        }

        static func bringToFront(_ window: NSWindow) {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            if window.isMiniaturized { window.deminiaturize(nil) }
            // 활성화 요청은 비동기이므로 창 순서도 별도로 조정한다
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
        }

        @objc private func windowWillClose(_ notification: Notification) {
            guard Self.settingsWindow === configuredWindow else { return }
            Self.settingsWindow = nil
            updates?.settingsDidClose()
            configuredWindow = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
