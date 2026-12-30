// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import Sparkle

@MainActor
final class SettingsUpdateDriver: SPUStandardUserDriver {
    var didStartChecking: ((@escaping () -> Void) -> Void)?
    var didEndChecking: (() -> Void)?

    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        // 확인 중에만 별도 창을 생략하고 결과와 설치 UI는 Sparkle에 맡긴다
        didStartChecking?(cancellation)
    }

    override func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        didEndChecking?()
        super.showUpdateFound(with: appcastItem, state: state, reply: reply)
    }

    override func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        didEndChecking?()
        super.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement)
    }

    override func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        didEndChecking?()
        super.showUpdaterError(error, acknowledgement: acknowledgement)
    }
}
