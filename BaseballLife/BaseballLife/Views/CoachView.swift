import SwiftUI

struct CoachView: View {
    @Environment(GameStore.self) private var store
    @State private var results: [PullResult] = []
    @State private var showResults = false
    @State private var showRates = false
    @State private var message: String? = nil

    private var owned: [(Coach, OwnedCoach)] {
        store.state.coaches
            .compactMap { o in GameData.coach(o.id).map { ($0, o) } }
            .sorted { $0.0.grade == $1.0.grade ? $0.0.id < $1.0.id : $0.0.grade > $1.0.grade }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenHeader(title: "코치", subtitle: "스타로 코치를 뽑아 선수 육성을 도와요")
                gachaCard
                if let message {
                    Text(message).font(Theme.body(13, .bold)).foregroundStyle(Color(red: 1, green: 0.5, blue: 0.5))
                }
                ratesCard
                storage
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .onAppear {
            #if DEBUG
            if store.demoScreen == "pull" {
                store.demoScreen = nil
                doPull(10)
            }
            #endif
        }
        .fullScreenCover(isPresented: $showResults) {
            PullResultView(results: results)
                .preferredColorScheme(.dark)
        }
    }

    private var gachaCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: -18) {
                ForEach(Array([Grade.c, .a, .s, .b, .d].enumerated()), id: \.offset) { i, g in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [g.color, g.color.opacity(0.5)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 62, height: 86)
                        .overlay(Text(g.label).font(Theme.title(30)).foregroundStyle(.black.opacity(0.75)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.6), lineWidth: 1.5))
                        .rotationEffect(.degrees(Double(i - 2) * 9))
                        .offset(y: CGFloat(abs(i - 2)) * 8)
                        .zIndex(Double(2 - abs(i - 2)))
                }
            }
            .padding(.top, 6)

            Text("코치 스카우트").font(Theme.title(20))
            Text("S부터 E까지 \(GameData.coaches.count)명의 코치가 기다리고 있어요.\n같은 코치를 또 뽑으면 레벨이 올라 스킬이 강해집니다.")
                .font(Theme.body(12)).foregroundStyle(Theme.sub).multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button { doPull(1) } label: {
                    VStack(spacing: 2) {
                        Text("1회 뽑기")
                        Text("⭐️ \(GameData.pullCost)").font(Theme.body(12, .bold))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: Color(red: 0.55, green: 0.8, blue: 1.0), enabled: store.canPull(1)))

                Button { doPull(10) } label: {
                    VStack(spacing: 2) {
                        Text("10회 뽑기")
                        Text("⭐️ \(GameData.pullTenCost) · B 이상 1장 보장").font(Theme.body(11, .bold))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(enabled: store.canPull(10)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [Color(red: 0.25, green: 0.16, blue: 0.45), Color(red: 0.10, green: 0.12, blue: 0.30)],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func doPull(_ count: Int) {
        guard store.canPull(count) else {
            message = "스타가 부족해요. 시즌을 치르거나 출석 보너스로 모아 보세요."
            return
        }
        message = nil
        results = store.pull(count)
        if !results.isEmpty { showResults = true }
    }

    private var ratesCard: some View {
        DisclosureGroup(isExpanded: $showRates) {
            VStack(spacing: 6) {
                ForEach(GameData.pullRates, id: \.0) { item in
                    HStack {
                        GradeBadge(grade: item.0, size: 22)
                        Text("\(item.0.label)등급 코치").font(Theme.body(13))
                        Spacer()
                        Text("\(item.1)%").font(Theme.body(13, .bold)).monospacedDigit()
                    }
                }
                Text("같은 등급 안에서는 모든 코치가 같은 확률로 나옵니다. 스타는 게임 플레이로만 얻으며 현금으로 살 수 없습니다.")
                    .font(Theme.body(11)).foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .padding(.top, 8)
        } label: {
            Text("뽑기 확률 보기").font(Theme.body(13, .bold))
        }
        .tint(Theme.sub)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("보관함").font(Theme.title(18))
                Text("\(store.state.coaches.count)/\(GameData.coaches.count)").font(Theme.body(13, .bold)).foregroundStyle(Theme.sub)
                Spacer()
                Text("장착 \(store.state.equipped.count)/\(GameData.maxEquipped)")
                    .font(Theme.body(12, .bold)).foregroundStyle(Theme.gold)
            }
            if owned.isEmpty {
                Card {
                    Text("아직 코치가 없어요. 위에서 뽑아 보세요!").font(Theme.body(13)).foregroundStyle(Theme.sub)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(owned, id: \.0.id) { pair in
                        VStack(spacing: 8) {
                            CoachCard(coach: pair.0, level: pair.1.level)
                            let on = store.isEquipped(pair.0.id)
                            Button {
                                if !store.toggleEquip(pair.0.id) {
                                    message = "코치는 최대 \(GameData.maxEquipped)명까지 장착할 수 있어요."
                                } else {
                                    message = nil
                                }
                            } label: {
                                Text(on ? "장착 중 ✓" : "장착하기")
                                    .font(Theme.body(12, .heavy))
                                    .foregroundStyle(on ? Color.black.opacity(0.85) : Color.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(on ? Theme.gold : Color.white.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

/// 코치 카드
struct CoachCard: View {
    let coach: Coach
    let level: Int

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                GradeBadge(grade: coach.grade, size: 26)
                Spacer()
                Text("Lv.\(level)").font(Theme.body(11, .heavy))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.black.opacity(0.35), in: Capsule())
            }
            Text(coach.emoji).font(.system(size: 44))
                .frame(height: 56)
            Text(coach.name).font(Theme.body(16, .heavy))
            Text(coach.title).font(Theme.body(11)).foregroundStyle(Theme.sub)
            VStack(spacing: 3) {
                Text("「\(coach.skillName)」").font(Theme.body(12, .heavy)).foregroundStyle(coach.grade.color)
                Text(coach.describe(level: level))
                    .font(Theme.body(11)).multilineTextAlignment(.center)
                    .lineLimit(3).minimumScaleFactor(0.8)
                    .frame(height: 42, alignment: .top)
            }
            .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [coach.grade.color.opacity(0.32), Color.black.opacity(0.35)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(coach.grade.color.opacity(0.8), lineWidth: 1.5))
        .shadow(color: coach.grade.color.opacity(coach.grade >= .a ? 0.35 : 0), radius: 10)
    }
}

/// 뽑기 결과 연출
struct PullResultView: View {
    let results: [PullResult]
    @Environment(\.dismiss) private var dismiss
    @State private var revealed = 0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.06, blue: 0.22), Color.black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Text(revealed < results.count ? "카드를 뒤집는 중…" : "코치 영입 완료!")
                    .font(Theme.title(22)).padding(.top, 20)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                            ZStack(alignment: .top) {
                                if i < revealed {
                                    CoachCard(coach: r.coach, level: r.level)
                                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                                    Text(r.isNew ? "NEW" : (r.refund > 0 ? "MAX · ⭐️+\(r.refund)" : "LEVEL UP"))
                                        .font(Theme.body(10, .black))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(r.isNew ? Color(red: 0.4, green: 0.95, blue: 0.6) : Theme.gold, in: Capsule())
                                        .offset(y: -9)
                                } else {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.5), Color(red: 0.1, green: 0.1, blue: 0.25)],
                                                             startPoint: .top, endPoint: .bottom))
                                        .frame(height: 220)
                                        .overlay(Text("⚾️").font(.system(size: 44)))
                                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.25), lineWidth: 1.5))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, results.count == 1 ? 90 : 18)
                    .padding(.top, 14)
                    .padding(.bottom, 20)
                }
                Button(revealed < results.count ? "모두 공개" : "확인") {
                    if revealed < results.count {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { revealed = results.count }
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
            }
        }
        .foregroundStyle(.white)
        .task {
            for i in 0..<results.count {
                try? await Task.sleep(nanoseconds: results.count == 1 ? 600_000_000 : 280_000_000)
                if revealed > i { continue }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { revealed = i + 1 }
            }
        }
    }
}
