import SwiftUI
import UIKit
import RiveRuntime

enum HeroPetInteraction: Equatable {
    case pat
    case treat
    case hug
}

struct HeroPetInteractionTrigger: Equatable {
    let id: UUID
    let kind: HeroPetInteraction

    init(id: UUID = UUID(), kind: HeroPetInteraction) {
        self.id = id
        self.kind = kind
    }
}

struct RiveHeroPetView: View {
    let width: CGFloat
    let height: CGFloat
    let session: AppSession
    var externalTrigger: HeroPetInteractionTrigger? = nil
    var onDirectPat: (() -> Void)? = nil

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabActive) private var isTabActive
    @State private var hasAppeared = false
    @State private var searchHoverActive = false

    private var shouldPlay: Bool {
        PetHeroPlayback.shouldPlay(
            appeared: hasAppeared,
            eligible: isTabActive,
            sceneActive: scenePhase == .active
        )
    }

    @StateObject private var riveVM = RiveViewModel(
        fileName: "interactive_doggo",
        stateMachineName: "State Machine 1",
        fit: .cover,
        autoPlay: false,
        artboardName: "pup demo"
    )

    @State private var bubbleText: String?
    @State private var showBubble: Bool = false
    @State private var hasTriggeredPatInDrag: Bool = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Theme.canvas

            riveVM.view()
                .frame(width: width * 1.95, height: height * 1.95)
                .offset(x: -width * 0.21, y: height * 0.26)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Theme.canvas, lineWidth: 3)
        )
        .shadow(color: Color(hex: "#273024").opacity(0.16), radius: 10, x: 0, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture {
                triggerDirectPat()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { value in
                        let dx = abs(value.translation.width)
                        let dy = abs(value.translation.height)
                        if !hasTriggeredPatInDrag && dx > 20 && dx > dy * 1.25 {
                            hasTriggeredPatInDrag = true
                            triggerDirectPat()
                        }
                    }
                    .onEnded { _ in
                        hasTriggeredPatInDrag = false
                    }
            )
            .accessibilityLabel(
                session.t(
                    zh: "摸摸宠物头部",
                    en: "Pat pet's head",
                    ja: "ペットの頭をなでる",
                    ko: "반려동물 머리 쓰다듬기"
                )
            )
            .accessibilityAddTraits(.isButton)
            .overlay(alignment: .topLeading) {
                if showBubble, let bubbleText {
                    speechBubble(text: bubbleText)
                        .offset(x: -16, y: -34)
                        .transition(
                            .asymmetric(
                                insertion: .scale(scale: 0.82, anchor: .bottomLeading).combined(with: .opacity),
                                removal: .opacity.combined(with: .offset(y: -4))
                            )
                        )
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                hasAppeared = true
            }
            .onDisappear {
                hasAppeared = false
                syncRive(false)
            }
            .onChange(of: shouldPlay, initial: true) { _, active in
                syncRive(active)
            }
            .onChange(of: externalTrigger) { _, trigger in
                guard shouldPlay, let trigger else { return }
                triggerInteraction(trigger.kind)
            }
            .task(id: shouldPlay) {
                #if DEBUG
                guard shouldPlay else { return }
                if ProcessInfo.processInfo.arguments.contains("-mettageDemoRiveYay") {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard !Task.isCancelled, shouldPlay else { return }
                    cancelResetTask()
                    setSearchHover(true)
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                        bubbleText = speechText(for: .pat)
                        showBubble = true
                    }
                }
                #endif
            }
    }

    // MARK: - Subviews

    private func speechBubble(text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.inkPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 7.5)
            .background(
                ZStack(alignment: .bottomLeading) {
                    Capsule(style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
                        )

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 7, height: 7)
                        .overlay(
                            Circle()
                                .stroke(Theme.hero.opacity(0.16), lineWidth: 0.8)
                        )
                        .offset(x: 18, y: 4.5)

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: 23, y: 9)
                }
            )
            .shadow(color: Color(hex: "#273024").opacity(0.12), radius: 8, x: 0, y: 4)
    }

    // MARK: - State Machine Interactions

    private func setSearchHover(_ active: Bool) {
        guard searchHoverActive != active else { return }
        searchHoverActive = active
        riveVM.setInput("searchHover", value: active)
    }

    private func syncRive(_ active: Bool) {
        if active {
            riveVM.play()
            return
        }
        cancelResetTask()
        hasTriggeredPatInDrag = false
        bubbleText = nil
        showBubble = false
        setSearchHover(false)
        riveVM.pause()
    }

    private func triggerDirectPat() {
        guard shouldPlay else { return }
        triggerInteraction(.pat)
        onDirectPat?()
    }

    private func triggerInteraction(_ kind: HeroPetInteraction) {
        guard shouldPlay else { return }
        cancelResetTask()

        UIImpactFeedbackGenerator(style: kind == .treat ? .light : .soft).impactOccurred()
        setSearchHover(true)

        let message = speechText(for: kind)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
            bubbleText = message
            showBubble = true
        }

        resetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled, shouldPlay else { return }
            setSearchHover(false)
            withAnimation(.easeOut(duration: 0.28)) {
                showBubble = false
            }
        }
    }

    private func cancelResetTask() {
        resetTask?.cancel()
        resetTask = nil
    }

    // MARK: - 4-Language Speech Copy

    private func speechText(for kind: HeroPetInteraction) -> String {
        switch kind {
        case .pat:
            return session.t(
                zh: "好舒服~ 再多摸两下嘛",
                en: "So cozy~ more head pats!",
                ja: "きもちいい〜もっとなでて♪",
                ko: "기분 좋아~ 더 쓰다듬어 줘!"
            )
        case .treat:
            return session.t(
                zh: "咔嚓咔嚓真香！",
                en: "Crunch crunch, yum!",
                ja: "カリカリおいしい〜！",
                ko: "아삭아삭 너무 맛있어!"
            )
        case .hug:
            return session.t(
                zh: "最喜欢和你贴贴啦~",
                en: "Love snuggling with you~",
                ja: "ぎゅーってするのが一番すき♪",
                ko: "너랑 꼬옥 붙어있는 게 제일 좋아~"
            )
        }
    }
}
