// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import AppKit
import ApplicationServices

enum MenuBarIconBounds {
    // 화면마다 원점이 다르므로 오른쪽 끝에서부터의 거리로 계산
    static func reservedWidth(in bar: CGRect, icons: [CGRect], fallback: CGFloat) -> CGFloat {
        let firstIconX = icons.lazy.filter {
            $0.width >= 8 && $0.width < 500 && $0.height >= 10 && $0.height <= bar.height + 4
                && bar.contains(CGPoint(x: $0.midX, y: $0.midY))
                && $0.width < bar.width * 0.5
        }.map(\.minX).min()
        // 목록에 아이콘 일부만 들어올 수 있어 감지 결과로 안전 여백을 줄이지 않는다
        let measured = firstIconX.map { bar.maxX - $0 + 12 } ?? 0
        return min(ceil(max(fallback, measured)), max(bar.width - 1, 0))
    }

    static func read(apps: [pid_t]) -> [CGRect] {
        let level = Int(CGWindowLevelForKey(.statusWindow))
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        var icons = (list ?? []).compactMap { entry -> CGRect? in
            guard entry[kCGWindowLayer as String] as? Int == level,
                  entry[kCGWindowOwnerPID as String] as? pid_t != getpid(),
                  (entry[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        // macOS가 개별 아이콘 창을 노출하지 않는 경우에만 필요한 추가 정보.
        // 권한 요청 없이 이미 허용된 경우에만 메뉴 막대 항목의 좌표를 읽는다.
        guard AXIsProcessTrusted() else { return icons }
        for pid in apps {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.05)
            guard let bar = attribute(app, kAXExtrasMenuBarAttribute),
                  CFGetTypeID(bar) == AXUIElementGetTypeID(),
                  let items = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            for item in items {
                var point = CGPoint.zero
                var size = CGSize.zero
                guard let position = attribute(item, kAXPositionAttribute),
                      let dimensions = attribute(item, kAXSizeAttribute),
                      CFGetTypeID(position) == AXValueGetTypeID(),
                      CFGetTypeID(dimensions) == AXValueGetTypeID(),
                      AXValueGetValue(position as! AXValue, .cgPoint, &point),
                      AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { continue }
                icons.append(CGRect(origin: point, size: size))
            }
        }
        return icons
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }
}
