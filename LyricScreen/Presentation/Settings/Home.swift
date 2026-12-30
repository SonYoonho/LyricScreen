// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI
import ServiceManagement

private let accent = Color.accentColor

// MARK: - 설정 카테고리 (사이드바)

enum SettingsCategory: String, CaseIterable, Identifiable {
    case display
    case lyrics
    case background
    case about

    var id: String { rawValue }

    var label: String {
        switch self {
        case .display:    return "표시"
        case .lyrics:     return "가사"
        case .background: return "배경"
        case .about:      return "정보"
        }
    }

    var icon: String {
        switch self {
        case .display:    return "rectangle.on.rectangle"
        case .lyrics:     return "textformat"
        case .background: return "paintpalette.fill"
        case .about:      return "info.circle.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .display:    return .blue
        case .lyrics:     return .pink
        case .background: return .purple
        case .about:      return .gray
        }
    }
}

// MARK: - Settings window

struct Home: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var updates: AppUpdates
    @State private var selection: SettingsCategory?

    init(coordinator: AppCoordinator, updates: AppUpdates) {
        self.coordinator = coordinator
        self.updates = updates
        _selection = State(initialValue: updates.installedVersion == nil ? .display : .about)
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selection) { category in
                Label {
                    Text(category.label).font(.system(size: 13, weight: .medium))
                } icon: {
                    IconBadge(icon: category.icon, color: category.iconColor, size: 20)
                }
                .tag(category)
            }
            .navigationSplitViewColumnWidth(178)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            detailView
                .navigationTitle(selection?.label ?? "")
        }
        .tint(accent)
        .frame(minWidth: 590, minHeight: 470)
        .onChange(of: updates.requestedSettingsCheck, initial: true) { _, requested in
            guard requested else { return }
            selection = .about
            updates.checkForUpdates()
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .display {
        case .display:    DisplaySettingsView(coordinator: coordinator)
        case .lyrics:     LyricsSettingsView(coordinator: coordinator)
        case .background: BackgroundSettingsView(coordinator: coordinator)
        case .about:      AboutSettingsView(updates: updates)
        }
    }

    private var sidebarFooter: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text("LyricScreen")
                    .font(.callout.weight(.semibold))
                Text("버전 \(shortVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

// MARK: - 공용 컴포넌트

/// 컬러 라운드 아이콘 배지 (사이드바)
private struct IconBadge: View {
    let icon: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28))
    }
}

/// 기본값 근처에서 자석처럼 달라붙는 슬라이더 바인딩 —
/// 드래그 중 기본값 ±radius 안에 들어오면 정확히 기본값으로 스냅되어 언제든 쉽게 복귀
private func magnetic(_ value: Binding<Double>, default defaultValue: Double, radius: Double) -> Binding<Double> {
    Binding(
        get: { value.wrappedValue },
        set: { value.wrappedValue = abs($0 - defaultValue) < radius ? defaultValue : $0 }
    )
}

private struct SegmentOption<T: Hashable>: Identifiable {
    let value: T
    let label: String
    let icon: String
    var id: T { value }
}

/// 아이콘 세그먼트 (선택 시 accent 테두리)
private struct SegmentCardPicker<T: Hashable>: View {
    let options: [SegmentOption<T>]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                        selection = option.value
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: option.icon)
                            .font(.system(size: 15, weight: .medium))
                        Text(option.label)
                            .font(.callout.weight(.medium))
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(isSelected ? accent.opacity(0.20) : Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(isSelected ? accent : Color.primary.opacity(0.10), lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// 값 라벨(우측 accent)을 가진 슬라이더 행
private struct SliderRow: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                Text(valueText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                    .monospacedDigit()
            }
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 표시 (일반)

private struct DisplaySettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @AppStorage(SettingsKey.overlayHideDelay) private var hideDelay = SettingsDefault.overlayHideDelay

    private let hideDelayOptions: [(label: String, value: Double)] = [
        ("바로", 0),
        ("3초 후", 3),
        ("5초 후", 5),
        ("10초 후", 10),
        ("30초 후", 30),
        ("계속 표시", -1)
    ]

    var body: some View {
        Form {
            LoginItemSettings()

            Section {
                Picker("표시 방식", selection: $coordinator.currentDisplayMode) {
                    ForEach(DisplayMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }

            if coordinator.currentDisplayMode == .menuBarOverlay {
                Section {
                    Picker("표시할 화면", selection: $coordinator.overlayTargetScreen) {
                        ForEach(OverlayScreen.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Picker("재생 중지 후 숨기기", selection: $hideDelay) {
                        ForEach(hideDelayOptions, id: \.value) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 가사 (위치·정렬·표시)

private struct LyricsSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @AppStorage(SettingsKey.lyricBlurEnabled) private var isLyricBlurEnabled = SettingsDefault.lyricBlurEnabled

    private let placementOptions: [SegmentOption<LyricPlacement>] = [
        .init(value: .left,  label: "왼쪽",  icon: "rectangle.lefthalf.filled"),
        .init(value: .right, label: "오른쪽", icon: "rectangle.righthalf.filled"),
        .init(value: .full,  label: "전체",  icon: "rectangle.fill")
    ]

    private let alignmentOptions: [SegmentOption<LyricAlignment>] = [
        .init(value: .leading,  label: "왼쪽",   icon: "text.alignleft"),
        .init(value: .center,   label: "가운데", icon: "text.aligncenter"),
        .init(value: .trailing, label: "오른쪽", icon: "text.alignright")
    ]

    var body: some View {
        Form {
            LyricsLookupSettings(viewModel: coordinator.lyricViewModel)

            if coordinator.currentDisplayMode == .menuBarOverlay {
                Section("가사 위치") {
                    SegmentCardPicker(options: placementOptions, selection: $coordinator.currentLyricPlacement)
                }
                Section("가사 정렬") {
                    SegmentCardPicker(options: alignmentOptions, selection: $coordinator.currentLyricAlignment)
                }
            } else {
                Section {
                    Toggle("현재 부르는 가사 외 흐리게", isOn: $isLyricBlurEnabled)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct LyricsLookupSettings: View {
    @ObservedObject var viewModel: LyricViewModel

    var body: some View {
        Section("현재 곡") {
            if !viewModel.currentTitle.isEmpty {
                Text(viewModel.currentTitle)
                if !viewModel.currentArtist.isEmpty {
                    Text(viewModel.currentArtist).foregroundStyle(.secondary)
                }
            }
            Text(viewModel.lookupStatus)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                Link("가사 제공 · LRCLIB", destination: URL(string: "https://lrclib.net")!)
                Spacer()
                Button("가사 다시 찾기") { viewModel.retryLyrics() }
                    .disabled(viewModel.currentTitle.isEmpty || viewModel.isFetching)
            }
        }
    }
}

private struct LoginItemSettings: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Toggle("로그인 시 자동 실행", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: { enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                        errorMessage = nil
                    } catch {
                        errorMessage = "자동 실행 설정을 변경하지 못했습니다. 앱을 응용 프로그램 폴더에 설치한 뒤 다시 시도하세요."
                    }
                    status = SMAppService.mainApp.status
                }
            ))
            if status == .requiresApproval {
                Text("시스템 설정에서 로그인 항목을 허용해주세요.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("로그인 항목 설정 열기") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}

// MARK: - 배경 (앨범 색·움직임·Dock)

private struct BackgroundSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @AppStorage(SettingsKey.fullLyricsBackgroundFade) private var backgroundCover = SettingsDefault.fullLyricsBackgroundFade
    @AppStorage(SettingsKey.iconFallbackWidth) private var fallbackWidth = SettingsDefault.iconFallbackWidth
    @AppStorage(SettingsKey.fullLyricsAutoFit) private var isAutoFitEnabled = SettingsDefault.fullLyricsAutoFit
    @AppStorage(SettingsKey.fullLyricsFadeLength) private var fadeLength = SettingsDefault.fullLyricsFadeLength
    @AppStorage(SettingsKey.albumColorMode) private var albumColorModeRaw = SettingsDefault.albumColorMode.rawValue
    @AppStorage(SettingsKey.darkColorIntro) private var isDarkIntroEnabled = SettingsDefault.darkColorIntro
    @AppStorage(SettingsKey.backgroundMotionMode) private var motionModeRaw = SettingsDefault.backgroundMotionMode.rawValue
    @AppStorage(SettingsKey.ambientMotionSpeed) private var ambientMotionSpeed = SettingsDefault.ambientMotionSpeed

    private var isReactive: Bool { motionModeRaw == BackgroundMotionMode.reactive.rawValue }
    private var isAmbient: Bool { motionModeRaw == BackgroundMotionMode.ambient.rawValue }
    private var isFull: Bool { coordinator.currentLyricPlacement == .full }

    var body: some View {
        Form {
            if coordinator.currentDisplayMode == .menuBarOverlay {
                Section {
                    Picker("색상 추출", selection: $albumColorModeRaw) {
                        ForEach(AlbumColorMode.allCases, id: \.rawValue) { mode in
                            Text(mode.label).tag(mode.rawValue)
                        }
                    }
                    Picker("등장 색 연출", selection: $isDarkIntroEnabled) {
                        Text("어둠에서 물들기").tag(true)
                        Text("바로 앨범 색").tag(false)
                    }
                }

                Section {
                    Picker("움직임", selection: $motionModeRaw) {
                        ForEach(BackgroundMotionMode.allCases, id: \.rawValue) { mode in
                            Text(mode.label).tag(mode.rawValue)
                        }
                    }
                    if isAmbient {
                        SliderRow(
                            title: "움직임 속도",
                            valueText: "×\(String(format: "%.1f", ambientMotionSpeed))",
                            value: magnetic($ambientMotionSpeed, default: SettingsDefault.ambientMotionSpeed, radius: 0.08),
                            range: 0.3...2.5
                        )
                    }
                } footer: {
                    if isReactive {
                        Text("재생 중인 음악의 소리 크기에 맞춰 배경이 맥동합니다. 처음 켤 때 시스템 오디오 녹음 권한이 필요합니다.")
                    }
                }

                if isReactive {
                    AudioCaptureSettings()
                }

                if isFull {
                    Section {
                        Toggle("메뉴바 아이콘에 맞춤", isOn: $isAutoFitEnabled)
                        if isAutoFitEnabled {
                            SliderRow(title: "오른쪽 최소 여백",
                                      valueText: "\(Int(max(fallbackWidth, SettingsDefault.iconFallbackWidth).rounded())) pt",
                                      value: $fallbackWidth, range: SettingsDefault.iconFallbackWidth...900)
                        }
                    } footer: {
                        if isAutoFitEnabled {
                            Text("아이콘이 일부만 감지돼도 오른쪽 여백을 남깁니다. 아이콘이 더 왼쪽에 있으면 여백을 넓힙니다.")
                        }
                    }

                    Section {
                        SliderRow(
                            title: "그라데이션 길이",
                            valueText: "\(Int((fadeLength * 100).rounded()))%",
                            value: magnetic($fadeLength, default: SettingsDefault.fullLyricsFadeLength, radius: 0.012),
                            range: 0.05...0.35
                        )
                    } footer: {
                        Text("배경이 사라지는 구간의 길이입니다. 길수록 완만하게, 짧을수록 또렷하게 끊깁니다.")
                    }

                    if !isAutoFitEnabled {
                        Section {
                            SliderRow(
                                title: "앨범 배경 크기",
                                valueText: "\(Int((backgroundCover * 100).rounded()))%",
                                value: magnetic($backgroundCover, default: SettingsDefault.fullLyricsBackgroundFade, radius: 0.04),
                                range: 0...1
                            )
                        } footer: {
                            Text("100%면 메뉴바 전체를 덮고, 줄이면 반대쪽 끝부터 그라데이션으로 사라져 아래 메뉴바가 비칩니다.")
                        }
                    }
                }

            } else {
                Section {
                    Text("메뉴바 배경 효과는 메뉴바 오버레이 모드에서 사용할 수 있습니다.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Dock 배경 확장", isOn: $coordinator.enableDockBackground)
                if coordinator.enableDockBackground {
                    SliderRow(
                        title: "빛 번짐",
                        valueText: "\(Int((coordinator.dockBackgroundSpread * 100).rounded()))%",
                        value: $coordinator.dockBackgroundSpread,
                        range: 0...1
                    )
                }
            } header: {
                Text("Dock 배경")
            } footer: {
                Text("음악을 재생하면 화면 아래쪽 Dock 뒤에 앨범 색이 비칩니다. 빛 번짐을 높이면 색이 더 위까지 퍼집니다.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AudioCaptureSettings: View {
    @ObservedObject private var audio = AudioLevelService.shared

    var body: some View {
        if let failure = audio.lastFailure {
            Section("오디오 연결") {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
                Button("오디오 연결 다시 시도") { audio.start() }
            }
        }
    }
}

// MARK: - 정보

private struct AboutSettingsView: View {
    @ObservedObject var updates: AppUpdates
    @State private var showsUpdateProgress = false
    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "LyricScreen"
    }
    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 76, height: 76)

                    Text(appName).font(.title3.weight(.semibold))
                    Text("버전 \(version)").font(.callout).foregroundStyle(.secondary)
                    Text("재생 중인 곡의 가사를 실시간으로 표시합니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            Section("업데이트") {
                if let installedVersion = updates.installedVersion {
                    Label("\(installedVersion) 버전으로 업데이트했습니다.", systemImage: "checkmark.circle.fill")
                }
                if let availableVersion = updates.availableVersionAfterInstallation {
                    Label("\(availableVersion) 버전으로 업데이트할 수 있습니다.", systemImage: "arrow.down.circle")
                }
                HStack {
                    Button("업데이트 확인…", action: updates.checkForUpdates)
                        .disabled(!updates.canCheck || updates.checkingInSettings)
                    Spacer()
                    if showsUpdateProgress && updates.checkingInSettings {
                        ProgressView("업데이트 확인 중…")
                            .controlSize(.small)
                        Button("취소", action: updates.cancelUpdateCheck)
                    }
                }
                if let error = updates.startupError {
                    Text(error).foregroundStyle(.secondary)
                }
                Toggle("업데이트 자동 확인", isOn: Binding(
                    get: { updates.automaticallyChecks }, set: updates.setAutomaticallyChecks
                ))
                Toggle("업데이트 자동 설치", isOn: Binding(
                    get: { updates.automaticallyInstalls }, set: updates.setAutomaticallyInstalls
                ))
                .disabled(!updates.automaticallyChecks)
            }

            Section("도움말") {
                Link("릴리스 확인", destination: URL(string: "https://github.com/SonYoonho/LyricScreen/releases")!)
                Link("문제 신고", destination: URL(string: "https://github.com/SonYoonho/LyricScreen/issues")!)
                Link("소스 코드 및 GPL-3.0 라이선스", destination: URL(string: "https://github.com/SonYoonho/LyricScreen")!)
                Link("가사 제공: LRCLIB", destination: URL(string: "https://lrclib.net")!)
            }
        }
        .formStyle(.grouped)
        .task(id: updates.checkingInSettings) {
            showsUpdateProgress = false
            guard updates.checkingInSettings else { return }
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            guard !Task.isCancelled, updates.checkingInSettings else { return }
            showsUpdateProgress = true
        }
    }
}
