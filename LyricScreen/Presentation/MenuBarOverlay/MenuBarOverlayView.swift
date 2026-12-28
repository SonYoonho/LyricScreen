// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI
import AppKit

/// 메뉴바 오버레이에 표시되는 뷰
struct MenuBarOverlayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var lyricViewModel: LyricViewModel
    /// 레이아웃 값(배치·정렬·높이) — Manager가 소유하고 값만 갱신 (rootView 교체는 @State를 리셋하므로 금지)
    @ObservedObject var layout: OverlayLayoutModel

    private var alignment: LyricAlignment { layout.alignment }
    private var menuBarHeight: CGFloat { layout.menuBarHeight }
    /// 가사 배치 (full일 때만 배경 그라데이션 적용, 정렬이 방향을 결정)
    private var placement: LyricPlacement { layout.placement }

    private var layoutAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: OverlayLayoutModel.transitionDuration)
    }

    /// full 모드에서 앨범 배경 경계 (1 = 반대편 끝까지 꽉 참, 0 = 화면 중앙까지 축소)
    @AppStorage(SettingsKey.fullLyricsBackgroundFade) private var backgroundCover = SettingsDefault.fullLyricsBackgroundFade

    /// full 모드에서 배경 경계를 메뉴바 상태 아이콘 위치에 자동으로 맞춤
    @AppStorage(SettingsKey.fullLyricsAutoFit) private var isAutoFitEnabled = SettingsDefault.fullLyricsAutoFit

    /// 그라데이션 페이드 길이 (화면 폭 비율) — 길수록 완만하게 사라짐
    @AppStorage(SettingsKey.fullLyricsFadeLength) private var fadeLength = SettingsDefault.fullLyricsFadeLength

    /// 앨범 색상 추출 방식 (지배색 / 구간 평균)
    @AppStorage(SettingsKey.albumColorMode) private var albumColorModeRaw = SettingsDefault.albumColorMode.rawValue

    /// 등장 시 색 연출 — true: 어둠에서 앨범 색으로 물들기, false: 처음부터 앨범 색
    @AppStorage(SettingsKey.darkColorIntro) private var isDarkIntroEnabled = SettingsDefault.darkColorIntro
    /// 첫 색 로드 완료 여부 (등장 연출과 곡 전환 크로스페이드를 구분)
    @State private var hasLoadedColors = false

    @State private var backgroundID = UUID()
    @State private var palette = AlbumPaletteFade()

    /// 곡 정보 라벨 — plain 가사·로딩·가사 없음 상태에서 공통 사용
    private var songInfoLabel: String {
        lyricViewModel.currentArtist.isEmpty
            ? lyricViewModel.currentTitle
            : "\(lyricViewModel.currentTitle) — \(lyricViewModel.currentArtist)"
    }

    private var songInfoText: some View {
        Text(songInfoLabel)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white.opacity(0.85))
            .shadow(color: .black.opacity(0.6), radius: 3, x: 0, y: 1)
            .lineLimit(1)
            .truncationMode(.tail)
            // 숫자/가격 바뀌듯 글자 자리가 또르르 굴러 바뀜 (같은 뷰 유지 필수 — .id 교체 금지)
            .contentTransition(.numericText())
    }

    private func statusBadge(_ text: String) -> some View {
        Text(text)
            .contentTransition(.numericText())
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(.white.opacity(0.55))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .fixedSize()
    }

    // 웰컴(첫 등장) 애니메이션 — 배경이 노치 쪽에서 펼쳐지고, 가사가 반 박자 늦게 페이드인
    @State private var backgroundRevealed = false
    @State private var contentRevealed = false

    var body: some View {
        ZStack {
            // MARK: - 배경 (고정 어두운 배경 + 앨범 그라데이션)
            // full 모드에서는 가사 없는 쪽을 그라데이션으로 페이드아웃해 아래 메뉴바를 노출
            backgroundLayers
                .mask(backgroundMask)
                .animation(.spring(duration: 0.45), value: backgroundCover)
                .animation(layoutAnimation, value: alignment)
                .animation(layoutAnimation, value: placement)
                .animation(layoutAnimation, value: layout.fillsHiddenFullscreen)
                .animation(.spring(duration: 0.45), value: isAutoFitEnabled)
                .animation(.spring(duration: 0.45), value: fadeLength)
                .opacity(backgroundRevealed ? 1 : 0)
                .offset(
                    x: backgroundRevealed ? 0 : revealOffset.x,
                    y: backgroundRevealed ? 0 : revealOffset.y
                )

            // MARK: - 가사 컨텐츠
            lyricContent
                .padding(.horizontal, 24)
                .opacity(contentRevealed ? 1 : 0)
                .animation(layoutAnimation, value: alignment)
        }
        .frame(maxWidth: .infinity)
        .frame(height: menuBarHeight)
        .clipped()
        .onAppear {
            // 초기 상태(투명/오프셋)가 먼저 커밋된 뒤 애니메이션 시작 —
            // onAppear에서 바로 호출하면 첫 프레임에서 애니메이션이 스킵될 수 있음
            DispatchQueue.main.async {
                // full: 순수 페이드 (배경 blob이 이미 움직이는 뷰라 등장은 절제),
                // left/right: 노치에서 흘러나오는 스프링 슬라이드
                let reveal: Animation = placement.isFull
                    ? .easeOut(duration: 0.8)
                    : .spring(duration: 0.75)
                withAnimation(reveal) {
                    backgroundRevealed = true
                }
                withAnimation(.easeOut(duration: 0.6).delay(0.3)) {
                    contentRevealed = true
                }
            }
        }
    }

    /// 등장 슬라이드 시작 오프셋 — 노치에서 흘러나오듯.
    /// 스케일 방식은 오버슈트가 창 밖으로 클리핑되어 spring이 안 보이므로,
    /// 창 안에서 출렁임이 보이는 슬라이드로 등장시킨다.
    /// full은 오프셋 없음(순수 페이드) — 이동시키면 빈 영역으로 뒤의 실제 메뉴바가 비쳐 보인다.
    private var revealOffset: (x: CGFloat, y: CGFloat) {
        switch placement {
        case .left:  return (140, 0)    // 노치(오른쪽 끝)에서 왼쪽으로
        case .right: return (-140, 0)   // 노치(왼쪽 끝)에서 오른쪽으로
        case .full:  return (0, 0)      // 페이드만
        }
    }

    // MARK: - 배경 레이어 + 페이드 마스크

    private var backgroundLayers: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            // full 모드에서 배경 크기를 줄이면 색이 잘리는 게 아니라
            // 줄어든 영역 폭에 맞춰 그라데이션이 다시 배치되도록 프레임 자체를 줄인다
            GeometryReader { geometry in
                let region = albumRegion
                albumBackground
                    .frame(width: max(geometry.size.width * (region?.fraction ?? 1), 1))
                    .frame(maxWidth: .infinity, alignment: region?.alignment ?? .center)
            }
        }
    }

    /// full 모드에서 앨범 그라데이션이 실제로 그려질 영역 (마스크와 동일한 파라미터로 계산)
    /// 페이드 꼬리(clear 지점)까지 포함해, 꼬리에서도 앨범 색이 자연스럽게 사라진다.
    private var albumRegion: (fraction: CGFloat, alignment: Alignment)? {
        guard placement.isFull, !layout.fillsHiddenFullscreen else { return nil }

        let cover = CGFloat(min(max(backgroundCover, 0), 1))
        let transition = CGFloat(min(max(fadeLength, 0.05), 0.35))
        if isAutoFitEnabled { return nil }
        let solidEnd = 0.5 + 0.5 * cover
        let clearEnd = min(solidEnd + transition, 1)

        switch alignment {
        case .leading:
            return (max(clearEnd, 0.05), .leading)
        case .trailing:
            let solidStart = 0.5 - 0.5 * cover
            let clearStart = max(solidStart - transition, 0)
            return (max(1 - clearStart, 0.05), .trailing)
        case .center:
            let rightSolid = max(solidEnd, 0.5)
            let rightClear = max(clearEnd, rightSolid)
            return (max(min(2 * rightClear - 1, 1), 0.05), .center)
        }
    }

    /// full 모드에서 정렬 방향에 따라 가사 없는 쪽만 그라데이션으로 페이드아웃.
    /// 수동(슬라이더): 경계는 화면 중앙(0.5)을 넘지 않으며, cover=1이면 전체 불투명(꽉 참).
    /// 자동(아이콘 맞춤): 창 너비에서 아이콘 영역을 이미 제외한 상태
    @ViewBuilder
    private var backgroundMask: some View {
        if placement.isFull, !layout.fillsHiddenFullscreen {
            let cover = CGFloat(min(max(backgroundCover, 0), 1))
            let transition = CGFloat(min(max(fadeLength, 0.05), 0.35))   // 페이드 길이 (설정 가능)
            let solidEnd = isAutoFitEnabled ? 1 - transition : 0.5 + 0.5 * cover
            let clearEnd = min(solidEnd + transition, 1)
            switch alignment {
            case .leading:
                // 가사 왼쪽 → 왼쪽 유지, 오른쪽 페이드
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: solidEnd),
                    .init(color: .clear, location: clearEnd),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            case .trailing:
                // 가사 오른쪽 → 오른쪽 유지, 왼쪽 페이드
                let solidStart = isAutoFitEnabled ? transition : 0.5 - 0.5 * cover
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: max(solidStart - transition, 0)),
                    .init(color: .black, location: solidStart),
                    .init(color: .black, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            case .center:
                // 가사 가운데 → 양쪽 대칭 페이드 (자동이면 아이콘 경계를 좌우 대칭으로 미러링)
                // 스톱 순서 보장을 위해 불투명 구간이 중앙을 물고 있도록 클램프
                let rightSolid = max(solidEnd, 0.5)
                let rightClear = max(clearEnd, rightSolid)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 1 - rightClear),
                    .init(color: .black, location: 1 - rightSolid),
                    .init(color: .black, location: rightSolid),
                    .init(color: .clear, location: rightClear),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
        } else {
            // 한쪽 배치 또는 메뉴바가 숨겨진 전체 화면은 창 너비를 모두 채운다
            Rectangle().fill(Color.black)
        }
    }

    // MARK: - Animated Gradient 배경

    private var albumBackground: some View {
        GeometryReader { geometry in
            TimelineView(.periodic(from: .now, by: AlbumBackgroundMotion.frameInterval)) { _ in
                let frame = AlbumBackgroundMotion.shared.currentFrame()
                let colors = palette.colors(at: CACurrentMediaTime())

                ZStack {
                    Color.black
                    ForEach(frame.blobs.indices, id: \.self) { index in
                        wrappedBlob(Color(nsColor: colors[index]), blob: frame.blobs[index], width: geometry.size.width)
                    }
                    Color.black.opacity(0.25)
                }
                .blur(radius: 2)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .onChange(of: lyricViewModel.currentArtwork) { updateGradientColors() }
        .onChange(of: albumColorModeRaw) { updateGradientColors() }
        .onAppear {
            updateGradientColors()
            AlbumBackgroundMotion.shared.setVisible(true, id: backgroundID)
        }
        .onDisappear {
            AlbumBackgroundMotion.shared.setVisible(false, id: backgroundID)
        }
    }

    private func wrappedBlob(_ color: Color, blob: AlbumBackgroundMotion.Blob, width: CGFloat) -> some View {
        ZStack {
            RadialGradient(colors: [color, .clear], center: UnitPoint(x: blob.x, y: 0.5),
                           startRadius: 0, endRadius: blob.radius * width)
            if let left = blob.center(for: -1) {
                RadialGradient(colors: [color, .clear], center: UnitPoint(x: left, y: 0.5),
                               startRadius: 0, endRadius: blob.radius * width)
            }
            if let right = blob.center(for: 1) {
                RadialGradient(colors: [color, .clear], center: UnitPoint(x: right, y: 0.5),
                               startRadius: 0, endRadius: blob.radius * width)
            }
        }
        .opacity(blob.opacity)
    }

    private func updateGradientColors() {
        let mode = AlbumColorMode(rawValue: albumColorModeRaw) ?? .dominant
        let colors = lyricViewModel.currentArtwork.map { Self.backgroundPalette(from: $0, mode: mode) }
            ?? AlbumPaletteFade.fallback
        guard colors != palette.target else { return }

        let intro = !hasLoadedColors && isDarkIntroEnabled
        let duration: TimeInterval = reduceMotion || (!hasLoadedColors && !intro) ? 0 : (intro ? 1.1 : 1.4)
        hasLoadedColors = true
        palette.setTarget(colors, duration: duration, delay: intro && !reduceMotion ? 0.5 : 0)
    }

    static func backgroundPalette(from artwork: NSImage, mode: AlbumColorMode) -> [NSColor] {
        let colors = extractColors(from: artwork, mode: mode)
        return [0, 2, 5, 7].map { NSColor(colors[$0]) }
    }

    /// 앨범 아트에서 배경 그라디언트용 8색 추출.
    /// - dominant: 단순 평균은 보색이 상쇄되고 배경(검정 등)이 섞여 탁해지므로,
    ///   hue 히스토그램으로 **지배적인 유채색**을 골라낸다. 유채색이 거의 없는(모노톤) 앨범은 구간 평균으로 폴백.
    /// - average: 8×1 구간 평균 — 앨범 전체 톤 그대로 (차분).
    static func extractColors(from nsImage: NSImage, mode: AlbumColorMode = .dominant) -> [Color] {
        let fallback: [Color] = [.black, Color(nsColor: .darkGray), .black,
                                  Color(nsColor: .darkGray), .black, Color(nsColor: .darkGray),
                                  .black, Color(nsColor: .darkGray)]

        guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return fallback
        }

        if mode == .average {
            return stripAverageColors(from: cgImage) ?? fallback
        }

        // 24×24로 다운샘플
        let sample = 24
        var pixels = [UInt8](repeating: 0, count: sample * sample * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: sample, height: sample,
            bitsPerComponent: 8,
            bytesPerRow: sample * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return fallback }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sample, height: sample))

        // hue 12구간 히스토그램 (선명도 s×b 가중) + 밝은 무채색(흰색·미색) 별도 집계
        var binWeight = [Double](repeating: 0, count: 12)
        var binHue = [Double](repeating: 0, count: 12)
        var binSat = [Double](repeating: 0, count: 12)
        var binBri = [Double](repeating: 0, count: 12)
        var binX = [Double](repeating: 0, count: 12)   // 색이 앨범에서 위치한 평균 x (0=왼쪽, 1=오른쪽)
        var whiteWeight = 0.0
        var whiteR = 0.0, whiteG = 0.0, whiteB = 0.0
        var whiteX = 0.0

        for i in 0..<(sample * sample) {
            let o = i * 4
            let r = Double(pixels[o]) / 255
            let g = Double(pixels[o + 1]) / 255
            let b = Double(pixels[o + 2]) / 255
            let xNorm = (Double(i % sample) + 0.5) / Double(sample)

            let maxV = max(r, g, b)
            let minV = min(r, g, b)
            let delta = maxV - minV
            let brightness = maxV
            let saturation = maxV == 0 ? 0 : delta / maxV

            // 밝은 무채색(흰색·미색)은 앨범 디자인의 색이므로 별도 후보로 집계 (은은한 틴트 유지)
            if brightness >= 0.75 && saturation < 0.25 {
                let w = brightness * (1 - saturation)
                whiteWeight += w
                whiteR += r * w
                whiteG += g * w
                whiteB += b * w
                whiteX += xNorm * w
                continue
            }

            // 검정 배경·어두운 회색은 "빈 공간"으로 보고 제외
            guard saturation >= 0.2, brightness >= 0.2, delta > 0 else { continue }

            var hue: Double
            if maxV == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == g {
                hue = (b - r) / delta + 2
            } else {
                hue = (r - g) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }

            let weight = saturation * brightness
            let bin = min(Int(hue * 12), 11)
            binWeight[bin] += weight
            binHue[bin] += hue * weight
            binSat[bin] += saturation * weight
            binBri[bin] += brightness * weight
            binX[bin] += xNorm * weight
        }

        let ranked = (0..<12)
            .filter { binWeight[$0] > 0 }
            .sorted { binWeight[$0] > binWeight[$1] }
        let combinedTotal = binWeight.reduce(0, +) + whiteWeight

        // 쓸만한 색(유채색+흰색)이 2종 미만이거나 너무 적으면 → 구간 평균 방식
        let candidateKinds = ranked.count + (whiteWeight > 0 ? 1 : 0)
        guard candidateKinds >= 2, combinedTotal >= 6 else {
            return stripAverageColors(from: cgImage) ?? fallback
        }

        // 유채색 후보 선정: 비중 순이되, 이미 뽑은 색과 hue가 인접(2구간 미만)하면 건너뛰어
        // 다채로운 앨범에서 비슷한 계열만 뽑히는 것을 방지. 4개가 안 되면 비중 순으로 보충.
        func binDistance(_ a: Int, _ b: Int) -> Int {
            let d = abs(a - b)
            return min(d, 12 - d)
        }
        var selectedBins: [Int] = []
        for bin in ranked where selectedBins.count < 4 {
            if selectedBins.allSatisfy({ binDistance($0, bin) >= 2 }) {
                selectedBins.append(bin)
            }
        }
        for bin in ranked where selectedBins.count < 4 {
            if !selectedBins.contains(bin) {
                selectedBins.append(bin)
            }
        }

        // 후보: 선정된 유채색 (+ 흰색이 전체의 12% 이상이면 포함)
        // avgX = 그 색이 앨범 커버에서 위치한 평균 x좌표 (배치 순서에 사용)
        var candidates: [(color: Color, weight: Double, isWhite: Bool, avgX: Double)] = selectedBins.map { bin in
            let w = binWeight[bin]
            let h = binHue[bin] / w
            let s = binSat[bin] / w
            let br = binBri[bin] / w
            let color = Color(nsColor: NSColor(hue: h, saturation: min(s * 1.35, 1),
                                               brightness: max(br * 1.15, 0.45), alpha: 1))
            return (color, w, false, binX[bin] / w)
        }
        if whiteWeight > combinedTotal * 0.12 {
            let white = Color(nsColor: NSColor(red: whiteR / whiteWeight,
                                               green: whiteG / whiteWeight,
                                               blue: whiteB / whiteWeight, alpha: 1))
            candidates.append((white, whiteWeight, true, whiteX / whiteWeight))
        }
        candidates.sort { $0.weight > $1.weight }

        // 슬롯 배분: 모든 후보 최소 1슬롯 보장 → 남은 슬롯은 비중 부족분이 큰 순서로.
        // 흰색은 최대 2슬롯 — 배경을 받쳐주는 역할이고 유채색이 주인공이 되도록.
        let candidateTotal = candidates.reduce(0.0) { $0 + $1.weight }
        var counts = [Int](repeating: 1, count: candidates.count)
        var remaining = 8 - candidates.count
        while remaining > 0 {
            var bestIndex = -1
            var bestDeficit = -Double.infinity
            for i in candidates.indices {
                if candidates[i].isWhite && counts[i] >= 2 { continue }
                let deficit = candidates[i].weight / candidateTotal * 8 - Double(counts[i])
                if deficit > bestDeficit {
                    bestDeficit = deficit
                    bestIndex = i
                }
            }
            if bestIndex < 0 { break }
            counts[bestIndex] += 1
            remaining -= 1
        }

        // 슬롯 배열은 왼쪽 blob부터 소비하므로, 앨범에서 왼쪽에 있는 색부터 배치 —
        // 배경의 색 배치가 앨범 커버의 실제 좌우 구도와 일치한다
        var slots: [Color] = []
        for i in candidates.indices.sorted(by: { candidates[$0].avgX < candidates[$1].avgX }) {
            slots.append(contentsOf: Array(repeating: candidates[i].color, count: counts[i]))
        }
        while slots.count < 8 { slots.append(slots[0]) }

        return Array(slots.prefix(8))
    }

    /// 폴백: 8×1 구간 평균 (모노톤 앨범 — 평균이 곧 앨범의 톤)
    private static func stripAverageColors(from cgImage: CGImage) -> [Color]? {
        let count = 8
        var pixels = [UInt8](repeating: 0, count: count * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: count, height: 1,
            bitsPerComponent: 8,
            bytesPerRow: count * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: count, height: 1))

        return (0..<count).map { i in
            let o = i * 4
            let r = CGFloat(pixels[o])   / 255
            let g = CGFloat(pixels[o+1]) / 255
            let b = CGFloat(pixels[o+2]) / 255

            let ns = NSColor(red: r, green: g, blue: b, alpha: 1)
                .usingColorSpace(.deviceRGB) ?? NSColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
            ns.getHue(&h, saturation: &s, brightness: &br, alpha: &a)

            let boostedS  = min(s  * 1.6, 1.0)
            let boostedBr = max(br * 1.2, 0.35)
            return Color(nsColor: NSColor(hue: h, saturation: boostedS,
                                          brightness: boostedBr, alpha: 1))
        }
    }

    // MARK: - 가사 컨텐츠

    /// 동기화 가사를 스크롤로 보여주는 상태인지
    private var showingSyncedLyrics: Bool {
        lyricViewModel.isSynced && !lyricViewModel.lyricsList.isEmpty
    }

    /// 곡 정보 옆 상태 배지 (로딩 중엔 없음)
    private var statusBadgeText: String? {
        if lyricViewModel.isFetching { return nil }
        if lyricViewModel.lookupFailed { return "가사 조회 실패" }
        if lyricViewModel.isInstrumental { return "연주곡" }
        if lyricViewModel.searchIncomplete { return "동기화 가사 조회 실패" }
        if !lyricViewModel.lyricsList.isEmpty && !lyricViewModel.isSynced { return "동기화 가사 없음" }
        if lyricViewModel.lyricsList.isEmpty { return "가사 없음" }
        return nil
    }

    private var lyricContent: some View {
        HStack(spacing: 0) {
            GeometryReader { geometry in
                let itemHeight = geometry.size.height

                ZStack(alignment: alignment.frameAlignment) {
                    if showingSyncedLyrics {
                        syncedLyricsView(geometry: geometry, itemHeight: itemHeight)
                            .transition(.blurFade)
                    } else {
                        // 로딩·가사없음·미동기화를 하나의 지속 행으로 통합 →
                        // 배지가 붙고 빠질 때 같은 행의 폭이 자연스럽게 늘어나고 줄어든다.
                        statusRow
                            .transition(.blurFade)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment.frameAlignment)
                .animation(.easeInOut(duration: 0.55), value: showingSyncedLyrics)
            }
        }
    }

    /// 곡 정보 + 상태 배지(로딩이면 shimmer 오버레이). 배지·글자 변화 시 폭이 유기적으로 모핑.
    private var statusRow: some View {
        HStack(spacing: 8) {
            songInfoText
                .modifier(ShimmerHighlight(active: lyricViewModel.isFetching))

            if let badge = statusBadgeText {
                statusBadge(badge)
                    // 배지가 왼쪽 기준으로 자라나며 등장 (numericText는 글자 변화가 아니라 안 되므로)
                    .transition(.scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: "\(statusBadgeText ?? "")|\(songInfoLabel)")
    }

    @ViewBuilder
    private func syncedLyricsView(geometry: GeometryProxy, itemHeight: CGFloat) -> some View {
        VStack(alignment: alignment.horizontalAlignment, spacing: 0) {
            ForEach(lyricViewModel.lyricsList.indices, id: \.self) { index in
                let text = lyricViewModel.lyricsList[index].text
                Text(text.isEmpty ? " " : text)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3, x: 0, y: 1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.numericText())
                    .multilineTextAlignment(alignment.textAlignment)
                    .frame(width: geometry.size.width, height: itemHeight, alignment: alignment.frameAlignment)
            }
        }
        .offset(y: -CGFloat(lyricViewModel.currentLyricIndex ?? 0) * itemHeight)
        .animation(.spring(duration: 0.6), value: lyricViewModel.currentLyricIndex)
    }
}

// MARK: - 로딩 shimmer 오버레이

/// 로딩 중일 때 대상 텍스트 위로 빛줄기가 주기적으로 지나가며 "가져오는 중"을 표현.
/// 별도 뷰가 아니라 오버레이 modifier라, 곡 정보 텍스트가 로딩→완료로 이어질 때
/// 같은 뷰가 유지되어 폭이 유기적으로 모핑된다 (뷰 교체 시 생기던 딱딱한 전환 제거).
private struct ShimmerHighlight: ViewModifier {
    let active: Bool
    private let period: TimeInterval = 1.6

    func body(content: Content) -> some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let cycle = timeline.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: period) / period
                let phase = -0.7 + cycle * 1.8

                content.overlay(
                    GeometryReader { geo in
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white.opacity(0.85), location: 0.5),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.6)
                        .offset(x: phase * geo.size.width)
                    }
                    .allowsHitTesting(false)
                    .mask(content)
                )
            }
        } else {
            content
        }
    }
}

private struct AlbumPaletteFade {
    static let fallback: [NSColor] = [.black, .black, .gray, .black]
    private var source = Self.fallback
    private(set) var target = Self.fallback
    private var start: TimeInterval = 0
    private var duration: TimeInterval = 0

    func colors(at time: TimeInterval) -> [NSColor] {
        guard duration > 0, time < start + duration else { return target }
        guard time > start else { return source }
        let progress = (time - start) / duration
        let eased = progress * progress * (3 - 2 * progress)
        return zip(source, target).map { from, to in
            from.blended(withFraction: eased, of: to) ?? to
        }
    }

    mutating func setTarget(_ colors: [NSColor], duration: TimeInterval, delay: TimeInterval) {
        let now = CACurrentMediaTime()
        // 진행 중 곡이 바뀌면 화면에 남은 색부터 이어간다.
        source = self.colors(at: now)
        target = colors
        start = now + delay
        self.duration = duration
    }
}


// MARK: - 전환

/// scale 없이 블러+페이드로만 나타나고 사라지는 전환.
/// .blurReplace는 scale을 포함해, 오른쪽 정렬 콘텐츠가 오른쪽 끝을 축으로 펼쳐지며
/// "옆에서 날아오는" 느낌을 준다. scale을 빼서 제자리에서 부드럽게 전환되게 한다.
private struct BlurFadeModifier: ViewModifier {
    let radius: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

extension AnyTransition {
    static var blurFade: AnyTransition {
        .modifier(
            active: BlurFadeModifier(radius: 5, opacity: 0),
            identity: BlurFadeModifier(radius: 0, opacity: 1)
        )
    }
}
