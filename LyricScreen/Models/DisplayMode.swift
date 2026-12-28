// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Foundation
import SwiftUI

/// 가사 표시 모드
enum DisplayMode: String, CaseIterable {
    case floatingView = "floatingView"
    case menuBarOverlay = "menuBarOverlay"

    var label: String {
        switch self {
        case .floatingView: return "플로팅 창"
        case .menuBarOverlay: return "메뉴바 오버레이"
        }
    }
}

/// 메뉴바 오버레이에서 가사가 놓이는 위치 (노치 기준)
/// - left/right: 해당 쪽에만 표시, 반대편은 비움
/// - full: 메뉴바 전체 폭을 채움
enum LyricPlacement: String, CaseIterable {
    case left = "left"
    case right = "right"
    case full = "full"

    var label: String {
        switch self {
        case .left: return "왼쪽"
        case .right: return "오른쪽"
        case .full: return "전체"
        }
    }

    var isFull: Bool { self == .full }
}

/// 오버레이 가사 정렬 (선택한 가사 뷰 기준)
enum LyricAlignment: String, CaseIterable {
    case leading = "leading"
    case center = "center"
    case trailing = "trailing"

    var label: String {
        switch self {
        case .leading: return "왼쪽 맞춤"
        case .center: return "가운데 맞춤"
        case .trailing: return "오른쪽 맞춤"
        }
    }

    var textAlignment: SwiftUI.TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: SwiftUI.Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var horizontalAlignment: SwiftUI.HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

/// 오버레이 배경의 앨범 색상 추출 방식
enum AlbumColorMode: String, CaseIterable {
    /// 배경·무채색을 제외한 지배적인 유채색만 추출 (선명)
    case dominant = "dominant"
    /// 이미지 구간 평균 — 앨범 전체 톤 그대로 (차분)
    case average = "average"

    var label: String {
        switch self {
        case .dominant: return "선명하게 (지배색)"
        case .average: return "차분하게 (전체 톤)"
        }
    }
}

/// 오버레이 배경 blob의 움직임 방식
enum BackgroundMotionMode: String, CaseIterable {
    /// 준주기 유영 + 느린 방랑 (기본)
    case ambient = "ambient"
    /// 시스템 오디오 레벨에 맞춰 맥동 (오디오 캡처 권한 필요)
    case reactive = "reactive"

    var label: String {
        switch self {
        case .ambient: return "자연스럽게"
        case .reactive: return "음악에 반응"
        }
    }
}

/// 오버레이 표시 대상 디스플레이
enum OverlayScreen: String, CaseIterable {
    case builtIn = "builtIn"
    case external = "external"

    var label: String {
        switch self {
        case .builtIn: return "맥북 디스플레이"
        case .external: return "외장 모니터"
        }
    }

    /// 해당 설정에 맞는 NSScreen을 반환. 없으면 NSScreen.main 폴백.
    var screen: NSScreen? {
        switch self {
        case .builtIn:
            return NSScreen.screens.first { screen in
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
                return CGDisplayIsBuiltin(id) != 0
            } ?? NSScreen.main
        case .external:
            return NSScreen.screens.first { screen in
                let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
                return CGDisplayIsBuiltin(id) == 0
            } ?? NSScreen.main
        }
    }
}

// MARK: - 설정 키·기본값 단일 소스

/// UserDefaults(@AppStorage) 키의 단일 소스.
/// 같은 키를 여러 파일에서 쓰므로 문자열 리터럴 대신 반드시 이 상수를 사용할 것.
enum SettingsKey {
    static let displayMode = "displayMode"
    static let lyricPlacement = "lyricPlacement"
    static let lyricAlignment = "lyricAlignment"
    static let overlayTargetScreen = "overlayTargetScreen"
    static let overlayHideDelay = "overlayHideDelay"
    static let lyricBlurEnabled = "lyricBlurEnabled"
    static let fullLyricsBackgroundFade = "fullLyricsBackgroundFade"
    static let iconFallbackWidth = "iconFallbackWidth"
    static let fullLyricsAutoFit = "fullLyricsAutoFit"
    static let fillWhenFullscreenMenuHidden = "fillWhenFullscreenMenuHidden"
    static let fullLyricsFadeLength = "fullLyricsFadeLength"
    static let albumColorMode = "albumColorMode"
    static let darkColorIntro = "darkColorIntro"
    static let backgroundMotionMode = "backgroundMotionMode"
    static let ambientMotionSpeed = "ambientMotionSpeed"
    static let enableDockBackground = "enableDockBackground"
    static let dockBackgroundSpread = "dockBackgroundSpread"
}

/// 설정 기본값의 단일 소스.
/// @AppStorage 선언과 설정 UI(자석 스냅 기준값)가 공유한다 — 한쪽만 바뀌는 사고 방지.
enum SettingsDefault {
    static let overlayHideDelay: Double = 5
    static let lyricBlurEnabled = true
    static let fullLyricsBackgroundFade: Double = 0.65
    static let fullLyricsAutoFit = true
    static let fillWhenFullscreenMenuHidden = true
    static let iconFallbackWidth = 420.0
    static let fullLyricsFadeLength: Double = 0.16
    static let albumColorMode = AlbumColorMode.dominant
    static let darkColorIntro = true
    static let backgroundMotionMode = BackgroundMotionMode.ambient
    static let ambientMotionSpeed: Double = 1.0
    static let enableDockBackground = false
    /// Dock 배경 빛 번짐(0=Dock에 딱 붙어 바로 사라짐, 1=위로 넓게 새어나감)
    static let dockBackgroundSpread: Double = 0.5
}
