// SPDX-License-Identifier: GPL-3.0-only
// Copyright (c) 2024–2026 SonYoonho

import SwiftUI
import AppKit
import Combine
import AVKit

struct LyricsView: View {
    @ObservedObject var lyricViewModel: LyricViewModel
    @AppStorage(SettingsKey.lyricBlurEnabled) private var isLyricBlurEnabled = SettingsDefault.lyricBlurEnabled
    @State private var isShimmering = false

    var body: some View {
        ZStack {
            albumArtwork
            lyrics
        }
        .contextMenu {
            Button("가사 다시 찾기") { lyricViewModel.retryLyrics() }
                .disabled(lyricViewModel.currentTitle.isEmpty || lyricViewModel.isFetching)

            SettingsLink {
                Text("Settings...")
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button("Quit LyricScreen") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    var albumArtwork: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            ZStack {
                if let previousArtwork = lyricViewModel.previousArtwork {
                    artworkImage(previousArtwork, size: size)
                        .opacity(lyricViewModel.isArtworkTransitioning ? 1 : 0)
                }

                if let artwork = lyricViewModel.currentArtwork {
                    artworkImage(artwork, size: size)
                        .opacity(lyricViewModel.isArtworkTransitioning && lyricViewModel.previousArtwork != nil ? 0 : 1)
                        .scaleEffect(lyricViewModel.isArtworkTransitioning && lyricViewModel.previousArtwork != nil ? 1.03 : 1)
                } else {
                    Color.black
//                        .resizable()
//                        .scaledToFill()
                        .opacity(0.6)
                        .frame(width: size.width, height: size.height)

                }
            }
            .clipShape(shape)
            .animation(.easeInOut(duration: 0.45), value: lyricViewModel.isArtworkTransitioning)
            .animation(.easeInOut(duration: 0.45), value: lyricViewModel.currentArtwork)
        }
    }

    private func artworkImage(_ artwork: NSImage, size: CGSize) -> some View {
        ZStack {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .scaleEffect(1.05) // 블러 시 가장자리 투명화 방지
                .blur(radius: 3.5)
                .frame(width: size.width, height: size.height)
                .overlay(Color.black.opacity(0.4))
        }
    }

    var lyrics: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Group {
                    if lyricViewModel.isSynced {
                        VStack(alignment: .leading, spacing: 20) {
                            Spacer(minLength: 20)
                            ForEach(lyricViewModel.lyricsList.indices, id: \.self) { index in
                                LyricLine(
                                    lyricViewModel: lyricViewModel,
                                    lyricText: lyricViewModel.lyricsList[index].text,
                                    isCurrentLyric: index == lyricViewModel.currentLyricIndex,
                                    isBlurEnabled: isLyricBlurEnabled,
                                    offset: lyricViewModel.getOffset(for: index),
                                    index: index
                                )
                            }
                        }
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(lyricViewModel.lyricsList.indices, id: \.self) { index in
                                    LyricLine(
                                        lyricViewModel: lyricViewModel,
                                        lyricText: lyricViewModel.lyricsList[index].text,
                                        isCurrentLyric: true, // Always highlighted
                                        isBlurEnabled: false, // No blur for plain lyrics
                                        offset: 0,
                                        index: index
                                    )
                                }
                            }
                            .padding(.vertical, 40) // Allow scrolling past edges
                        }
                    }
                }
                .id(lyricViewModel.currentTrackKey)
                .transition(.opacity)
                .padding(.horizontal)
                .opacity(isShimmering ? 0.35 : 1.0)
                .onChange(of: lyricViewModel.isFetching) { _, fetching in
                    if fetching {
                        withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                            isShimmering = true
                        }
                    } else {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            isShimmering = false
                        }
                    }
                }

                if lyricViewModel.lyricsList.isEmpty && !lyricViewModel.isFetching {
                    Text(lyricViewModel.lookupStatus)
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .transition(.opacity)
                }
            }
        }
        .mask {
            LinearGradient(
                stops: [
                    Gradient.Stop(color: .clear, location: 0),
                    Gradient.Stop(color: .black, location: 0.2),
                    Gradient.Stop(color: .black, location: 0.8),
                    Gradient.Stop(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

struct LyricLine: View {
    @ObservedObject var lyricViewModel: LyricViewModel
    let lyricText: String
    let isCurrentLyric: Bool
    let isBlurEnabled: Bool
    var offset: CGFloat
    var index: Int

    var body: some View {
        let displayAsCurrent = (!lyricViewModel.isSynced || isCurrentLyric) && !lyricViewModel.isFetching
        Text(lyricText)
            .lyricsStyle(isCurrentLyric: displayAsCurrent)
            .fixedSize(horizontal: false, vertical: true)
            .blur(radius: displayAsCurrent || !isBlurEnabled ? 0 : 1.6)
            .background(GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        lyricViewModel.updateLineHeight(for: index, height: geometry.size.height)
                    }
                    .onChange(of: geometry.size.height) { _, newHeight in
                        lyricViewModel.updateLineHeight(for: index, height: newHeight)
                    }
            })
            .offset(y: offset)
    }
}

struct LyricsView_Previews: PreviewProvider {
    static var previews: some View {
        LyricsView(lyricViewModel: LyricViewModel(nowPlayingManager: NowPlayingManager()))
            .frame(width: 320, height: 150)
    }
}
