// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI

/// Avoid evaluating diagnostic messages in release builds.
func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print(message())
    #endif
}

extension View {
    func lyricsStyle(isCurrentLyric: Bool = true) -> some View {
        self
            .font(.system(size: 23))
            .fontWeight(.bold)
            .foregroundColor(.white)
            .multilineTextAlignment(.leading)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(isCurrentLyric ? 1.0 : 0.3)
            .shadow(
                color: isCurrentLyric ? Color.white.opacity(0.18) : .clear,
                radius: isCurrentLyric ? 8 : 0,
                y: 0
            )
    }
}
