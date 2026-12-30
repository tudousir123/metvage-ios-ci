import SwiftUI
import Nuke

struct PetAvatarView: View {
    let pet: Pet?
    var size: CGFloat = 42
    var showRing: Bool = false

    private var imageRole: MettageImageRole {
        size <= 48 ? .avatarSmall : .avatarLarge
    }

    var body: some View {
        ZStack {
            if let avatarUrl = pet?.avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !avatarUrl.isEmpty,
               let url = URL(string: avatarUrl),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "file" {
                MettageRemoteImage(
                    url: url,
                    role: imageRole,
                    contentMode: .fill
                ) {
                    localAvatarFallback
                }
            } else {
                localAvatarFallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(
                    showRing ? Theme.cardBackground : .white.opacity(0.75),
                    lineWidth: showRing ? 3 : 1.5
                )
        )
        .shadow(
            color: size > 44 ? .black.opacity(showRing ? 0.12 : 0.06) : .clear,
            radius: size > 44 ? (showRing ? 6 : 3) : 0,
            y: size > 44 ? 2 : 0
        )
    }

    @ViewBuilder
    private var localAvatarFallback: some View {
        if let filename = pet?.avatarPhotoFilename?.trimmingCharacters(in: .whitespacesAndNewlines),
           !filename.isEmpty {
            if UIImage(named: filename) != nil {
                Image(filename)
                    .resizable()
                    .scaledToFill()
            } else {
                MettageRemoteImage(
                    source: filename,
                    role: imageRole,
                    contentMode: .fill
                ) {
                    placeholderGradient
                }
            }
        } else {
            placeholderGradient
        }
    }

    private var placeholderGradient: some View {
        let baseColor = Color(hex: pet?.avatarColorHex ?? "#E8743B")
        return ZStack {
            LinearGradient(
                colors: [baseColor.opacity(0.78), baseColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: pet?.species.symbolName ?? "pawprint.fill")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

/// Clean, tactile heart-burst button without pill box clutter.
struct AnimatedLikeButton: View {
    let isLiked: Bool
    let count: Int
    let action: () -> Void

    @State private var burstTrigger: Bool = false

    var body: some View {
        Button {
            if !isLiked {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.45)) {
                    burstTrigger = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    burstTrigger = false
                }
            }
            action()
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if burstTrigger {
                        ForEach(0..<6, id: \.self) { idx in
                            Circle()
                                .fill(idx.isMultiple(of: 2) ? Theme.accentHeart.opacity(0.75) : Theme.honey)
                                .frame(width: 4.5, height: 4.5)
                                .offset(
                                    x: cos(Double(idx) * .pi / 3) * 16,
                                    y: sin(Double(idx) * .pi / 3) * 16
                                )
                                .transition(.scale.combined(with: .opacity))
                        }
                    }

                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(isLiked ? Theme.accentHeart : Theme.inkSecondary)
                        .scaleEffect(burstTrigger ? 1.30 : 1.0)
                }

                Text("\(count)")
                    .font(Theme.Typography.metaSemibold)
                    .monospacedDigit()
                    .foregroundStyle(isLiked ? Theme.accentHeart : Theme.inkSecondary)
                    .contentTransition(.numericText())
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.94))
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.75), trigger: isLiked)
    }
}

struct PostMediaGalleryView: View {
    let items: [PostMediaItem]
    let isChinese: Bool
    var height: CGFloat = 320
    var cornerRadius: CGFloat = Theme.Radius.md
    var imageRole: MettageImageRole = .feedCard
    var onDoubleTap: (() -> Void)? = nil
    var onTap: (() -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var showDoubleTapHeart: Bool = false
    @State private var prefetcher = ImagePrefetcher(pipeline: .shared)

    var body: some View {
        if items.isEmpty {
            EmptyView()
        } else {
            ZStack {
                Group {
                    if items.count == 1 {
                        mediaTile(items[0])
                            .frame(height: height)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    } else {
                        ZStack(alignment: .topTrailing) {
                            TabView(selection: $currentIndex) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    mediaTile(item)
                                        .tag(index)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .automatic))
                            .frame(height: height)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                            Text("\(currentIndex + 1)/\(items.count)")
                                .font(Theme.Typography.metaSemibold)
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.45), in: Capsule())
                                .padding(12)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    if let onDoubleTap {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                            showDoubleTapHeart = true
                        }
                        onDoubleTap()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                            withAnimation(.easeOut(duration: 0.25)) {
                                showDoubleTapHeart = false
                            }
                        }
                    }
                }
                .onTapGesture(count: 1) {
                    onTap?()
                }

                if showDoubleTapHeart {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.white)
                        .shadow(color: Theme.accentHeart.opacity(0.45), radius: 14, y: 4)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                prefetchAdjacent(around: currentIndex)
            }
            .onChange(of: currentIndex) { _, newIndex in
                prefetchAdjacent(around: newIndex)
            }
            .onDisappear {
                prefetcher.stopPrefetching()
            }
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
            return MettageImageRequestBuilder.request(for: item.value, role: imageRole)
        }
        if !requests.isEmpty {
            prefetcher.startPrefetching(with: requests)
        }
    }

    @ViewBuilder
    private func mediaTile(_ item: PostMediaItem) -> some View {
        switch item.kind {
        case .localFile, .remoteURL:
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    MettageRemoteImage(
                        source: item.value,
                        role: imageRole,
                        contentMode: .fill,
                        placeholder: {
                            ZStack {
                                Theme.warmBackground
                                ProgressView()
                            }
                        },
                        failure: {
                            fallbackTile
                        }
                    )
                }
                .clipped()
        case .preset:
            if UIImage(named: item.value) != nil {
                Image(item.value)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                let theme = PresetPhotoTheme.find(item.value)
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    // Soft decorative circles & icon watermark for warm editorial feel
                    Circle()
                        .fill(.white.opacity(0.14))
                        .frame(width: 190, height: 190)
                        .offset(x: 110, y: -70)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                    Image(systemName: theme.symbol)
                        .font(.system(size: 88, weight: .regular))
                        .foregroundStyle(.white.opacity(0.24))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(24)

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.28)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text(isChinese ? theme.titleZh : theme.titleEn)
                            .font(Theme.Typography.title)
                            .foregroundStyle(.white)
                        Text(isChinese ? theme.subtitleZh : theme.subtitleEn)
                            .font(Theme.Typography.labelMedium)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(Theme.Spacing.base)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var fallbackTile: some View {
        ZStack {
            Theme.surfaceMuted
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

struct ToastPillView: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: message.icon)
                .font(Theme.Typography.label)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(message.tint, in: Circle())

            Text(message.text)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(2)
        }
        .padding(.leading, Theme.Spacing.sm)
        .padding(.trailing, Theme.Spacing.base)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.10), radius: 16, y: 6)
        .padding(.horizontal, Theme.Spacing.base)
    }
}

struct ActivePetToolbarPill: View {
    let session: AppSession
    let repo: DataRepository
    var onAddPet: () -> Void

    @State private var showSwitcherSheet: Bool = false

    var body: some View {
        let _ = session.petsVersion
        if session.isLoggedIn {
            let pets = session.myPets(in: repo)
            let active = session.activePet(in: repo)

            Button {
                session.hapticSelectionCount &+= 1
                showSwitcherSheet = true
            } label: {
                HStack(spacing: 6) {
                    PetAvatarView(pet: active, size: 26)
                    Text(active?.nickname ?? session.t("添加宠物", "Add Pet"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding(.leading, 5)
                .padding(.trailing, 12)
                .padding(.vertical, 7)
                .background(Theme.surfaceMuted, in: Capsule())
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: active?.id)
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
            .sheet(isPresented: $showSwitcherSheet) {
                PetIdentitySwitcherSheet(
                    pets: pets,
                    activePetId: active?.id,
                    session: session,
                    onSelect: { pet in
                        showSwitcherSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            session.selectActivePet(pet)
                        }
                    },
                    onAddPet: {
                        showSwitcherSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            onAddPet()
                        }
                    }
                )
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
        } else {
            Button {
                session.showLoginSheet = true
            } label: {
                Text(session.t("登录", "Sign In"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 9)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
        }
    }
}

/// Tactile, Instagram-style compact bottom sheet for switching active pet identity smoothly.
private struct PetIdentitySwitcherSheet: View {
    let pets: [Pet]
    let activePetId: UUID?
    let session: AppSession
    var onSelect: (Pet) -> Void
    var onAddPet: () -> Void

    private var sheetHeight: CGFloat {
        let rowCount = max(1, min(pets.count, 5))
        return CGFloat(132 + rowCount * 68)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            Text(session.t("切换当前宠物", "Switch Active Pet"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.lg)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(pets, id: \.id) { pet in
                        let isSelected = pet.id == activePetId
                        Button {
                            onSelect(pet)
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                PetAvatarView(pet: pet, size: 44, showRing: isSelected)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pet.nickname)
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(pet.breed.isEmpty ? pet.species.displayName(isChinese: session.isChinese) : pet.breed)
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.horizontal, Theme.Spacing.base)
                            .padding(.vertical, Theme.Spacing.md)
                            .background(isSelected ? Theme.accentSoft : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.98))

                        Rectangle()
                            .fill(Theme.hairline)
                            .frame(height: 0.5)
                            .padding(.leading, 72)
                    }

                    Button {
                        onAddPet()
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            Circle()
                                .fill(Theme.surfaceMuted)
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                )
                            Text(session.t("添加毛孩子", "Add Pet"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.accent)
                            Spacer()
                        }
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, Theme.Spacing.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                }
            }
        }
        .background(Theme.canvas)
        .presentationDetents([.height(sheetHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Theme.Radius.lg)
    }
}
