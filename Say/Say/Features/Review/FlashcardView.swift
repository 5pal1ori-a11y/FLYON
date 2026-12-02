import SwiftUI

// 단어장 플래시카드: 저장한 단어를 한 장씩 넘기며 외웠는지 표시한다.
// 복습 단계 — 0 새 단어, 1 익히는 중, 2 외움. 아직 못 외운 단어가 먼저 나온다.

struct FlashcardView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()

    @State private var cards: [SavedWord] = []
    @State private var index = 0
    @State private var flipped = false
    @State private var known = 0
    @State private var bonus = false
    @State private var finished = false

    var body: some View {
        ZStack {
            SayColor.background.ignoresSafeArea()
            VStack(spacing: Space.xl) {
                HStack(spacing: Space.m) {
                    CircleIconButton(icon: "xmark", size: 40) { router.session = nil }
                        .accessibilityLabel("닫기")
                    SayProgressBar(value: Double(index) / Double(max(1, cards.count)), height: 10)
                    Text("\(min(index + 1, cards.count))/\(cards.count)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(SayColor.sub)
                        .monospacedDigit()
                }
                .padding(.top, Space.s)

                if finished {
                    Spacer()
                    VStack(spacing: Space.m) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(SayColor.primary)
                        Text("단어 복습 완료")
                            .font(SayFont.title)
                            .foregroundStyle(SayColor.text)
                        Text("\(cards.count)개 중 \(known)개를 알고 있었어요 · +\(XP.review + (bonus ? XP.dailyGoal : 0)) XP")
                            .font(SayFont.body)
                            .foregroundStyle(SayColor.sub)
                    }
                    Spacer()
                    Button("완료") { router.session = nil }
                        .buttonStyle(PrimaryButtonStyle())
                } else if index < cards.count {
                    let card = cards[index]
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { flipped.toggle() }
                    } label: {
                        VStack(spacing: Space.l) {
                            Text(levelName(store.wordLevel(card)))
                                .font(SayFont.small)
                                .foregroundStyle(SayColor.primary)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(SayColor.light)
                                .clipShape(Capsule())
                            Text(card.word)
                                .font(.system(size: 36, weight: .bold))
                                .foregroundStyle(SayColor.text)
                                .multilineTextAlignment(.center)
                            if flipped {
                                Text(card.ko)
                                    .font(SayFont.title)
                                    .foregroundStyle(SayColor.primary)
                                    .multilineTextAlignment(.center)
                                if !card.example.isEmpty {
                                    VStack(spacing: 4) {
                                        Text(card.example)
                                            .font(SayFont.body)
                                            .foregroundStyle(SayColor.text)
                                        Text(card.exampleKo)
                                            .font(SayFont.caption)
                                            .foregroundStyle(SayColor.sub)
                                    }
                                    .multilineTextAlignment(.center)
                                }
                            } else {
                                Text("눌러서 뜻 보기")
                                    .font(SayFont.caption)
                                    .foregroundStyle(SayColor.sub)
                            }
                        }
                        .padding(Space.xl)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
                                .stroke(SayColor.line, lineWidth: 1.5)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())

                    CircleIconButton(icon: "speaker.wave.2.fill", size: 48, tint: SayColor.primary, background: SayColor.light) {
                        speaker.speak(card.word)
                    }
                    .accessibilityLabel("발음 듣기")

                    HStack(spacing: Space.m) {
                        Button("아직 몰라요") { answer(card, knew: false) }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("알아요") { answer(card, knew: true) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            .pagePadding()
            .padding(.bottom, Space.l)
        }
        .onAppear {
            guard cards.isEmpty else { return }
            // 덜 외운 단어부터, 최대 12장
            cards = Array(store.data.savedWords.sorted { store.wordLevel($0) < store.wordLevel($1) }.prefix(12))
            if cards.isEmpty { router.session = nil }
            if DebugShot.screen == "flashcards" { flipped = true }
        }
        .onDisappear { speaker.stop() }
    }

    private func levelName(_ level: Int) -> String {
        switch level {
        case 2: return "외운 단어"
        case 1: return "익히는 중"
        default: return "새 단어"
        }
    }

    private func answer(_ card: SavedWord, knew: Bool) {
        let level = store.wordLevel(card)
        store.setWordLevel(card, knew ? level + 1 : 0)
        if knew { known += 1 }
        flipped = false
        if index + 1 >= cards.count {
            bonus = store.addXP(XP.review)
            store.addRecent(title: "단어장 복습 \(cards.count)개", kind: "review", xp: XP.review)
            withAnimation(.easeInOut(duration: 0.3)) { finished = true }
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { index += 1 }
        }
    }
}
