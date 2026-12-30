import SwiftUI
import Nuke

/// Immersive full-screen media lightbox supporting swipe between photos,
/// pinch-to-zoom, double-tap zoom reset, and drag-down to dismiss.
struct FullScreenMediaViewer: View {
    let items: [PostMediaItem]
    let isChinese: Bool
    @State var currentIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var dragOffset: CGFloat = 0
    @State private var prefetcher = ImagePrefetcher(pipeline: .shared)

    var body: some View {
        ZStack {
            Color.black
                .opacity(max(0.35, 1.0 - abs(dragOffset) / 360.0))
                .ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    zoomableTile(item)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
            .offset(y: dragOffset)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if scale <= 1.05 && abs(value.translation.height) > abs(value.translation.width) {
                            dragOffset = value.translation.height
                        }
                    }
                    .onEnded { value in
                        if abs(value.translation.height) > 120 && scale <= 1.05 {
                            dismiss()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                dragOffset = 0
                            }
                        }
                    }
            )

            // Top overlay bar
            VStack {
                HStack {
                    if items.count > 1 {
                        Text("\(currentIndex + 1) / \(items.count)")
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.16), in: Capsule())
                    }

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.18), in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Spacer()

                Text(isChinese ? "双指缩放 · 下滑关闭" : "Pinch to zoom · Swipe down to close")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.bottom, 22)
            }
        }
        .onAppear {
            prefetchAdjacent(around: currentIndex)
        }
        .onChange(of: currentIndex) { _, newIndex in
            withAnimation {
                scale = 1.0
                lastScale = 1.0
            }
            prefetchAdjacent(around: newIndex)
        }
        .onDisappear {
            prefetcher.stopPrefetching()
        }
    }

    private func prefetchAdjacent(around index: Int) {
        guard items.count > 1 else { return }
        let lower = max(0, index - 1)
        let upper = min(items.count - 1, index + 1)
        guard lower <= upper else { return }
        let requests: [ImageRequest] = (lower...upper).compactMap { idx in
            guard idx != index else { return nil }
            let item = items[idx]
            guard item.kind == .remoteURL || item.kind == .localFile else { return nil }
            return MettageImageRequestBuilder.request(for: item.value, role: .fullScreen)
        }
        if !requests.isEmpty {
            prefetcher.startPrefetching(with: requests)
        }
    }

    @ViewBuilder
    private func zoomableTile(_ item: PostMediaItem) -> some View {
        mediaContent(item)
            .scaleEffect(scale)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        let next = lastScale * value
                        scale = min(max(next, 1.0), 3.5)
                    }
                    .onEnded { _ in
                        if scale < 1.08 {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                scale = 1.0
                                lastScale = 1.0
                            }
                        } else {
                            lastScale = scale
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                    if scale > 1.1 {
                        scale = 1.0
                        lastScale = 1.0
                    } else {
                        scale = 2.2
                        lastScale = 2.2
                    }
                }
            }
            .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func mediaContent(_ item: PostMediaItem) -> some View {
        switch item.kind {
        case .localFile:
            MettageRemoteImage(
                source: item.value,
                role: .fullScreen,
                contentMode: .fit,
                placeholder: {
                    ProgressView().tint(.white)
                },
                failure: {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.5))
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .remoteURL:
            MettageRemoteImage(
                source: item.value,
                role: .fullScreen,
                contentMode: .fit,
                placeholder: {
                    ProgressView().tint(.white)
                },
                failure: {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.5))
                }
            )
        case .preset:
            if UIImage(named: item.value) != nil {
                Image(item.value)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                let theme = PresetPhotoTheme.find(item.value)
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: theme.symbol)
                        .font(.system(size: 130))
                        .foregroundStyle(.white.opacity(0.22))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(28)

                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: theme.symbol)
                            .font(.title2.weight(.bold))
                        Text(isChinese ? theme.titleZh : theme.titleEn)
                            .font(.system(.title2, design: .rounded).weight(.bold))
                        Text(isChinese ? theme.subtitleZh : theme.subtitleEn)
                            .font(.body)
                            .opacity(0.92)
                    }
                    .foregroundStyle(.white)
                    .padding(24)
                }
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}
