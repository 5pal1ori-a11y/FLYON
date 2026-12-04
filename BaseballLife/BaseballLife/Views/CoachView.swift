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
            VStack(spacing: 18) {
                ScreenHeader(title: "코치", subtitle: "스타로 코치를 영입해 육성을 돕습니다")
                gachaCard
                if let message {
                    Text(message).font(Theme.body(13, .bold)).foregroundStyle(Theme.bad)
                }
                ratesCard
                storage
            }
            .padding(.horizontal, 20)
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
        VStack(spacing: 16) {
            HStack(spacing: -14) {
                ForEach(Array([Grade.c, .a, .s, .b, .d].enumerated()), id: \.offset) { i, g in
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.bgTop)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(g.color.opacity(0.16)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(g.color.opacity(0.7), lineWidth: 1))
                        .overlay(Text(g.label).font(.system(size: 24, weight: .bold)).foregroundStyle(g.color))
                        .frame(width: 54, height: 76)
                        .rotationEffect(.degrees(Double(i - 2) * 8))
                        .offset(y: CGFloat(abs(i - 2)) * 7)
                        .zIndex(Double(2 - abs(i - 2)))
                }
            }
            .padding(.top, 8)

            VStack(spacing: 5) {
                Text("코치 스카우트").font(Theme.title(19))
                Text("S부터 E까지 \(GameData.coaches.count)명. 같은 코치를 다시 뽑으면 레벨이 오릅니다.")
                    .font(Theme.body(12)).foregroundStyle(Theme.sub).multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Button { doPull(1) } label: {
                    VStack(spacing: 3) {
                        Text("1회")
                        StarCost(amount: GameData.pullCost)
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .opacity(store.canPull(1) ? 1 : 0.4)

                Button { doPull(10) } label: {
                    VStack(spacing: 3) {
                        Text("10회 · B 이상 보장")
                        StarCost(amount: GameData.pullTenCost)
                    }
                }
                .buttonStyle(PrimaryButtonStyle(enabled: store.canPull(10)))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .panel(22)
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
            VStack(spacing: 8) {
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
            .padding(.top, 10)
        } label: {
            Text("뽑기 확률").font(Theme.body(13, .bold)).foregroundStyle(.white)
        }
        .tint(Theme.sub)
        .padding(14)
        .panel(14)
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("보관함").font(Theme.title(18))
                Text("\(store.state.coaches.count)/\(GameData.coaches.count)").font(Theme.body(13)).foregroundStyle(Theme.sub)
                Spacer()
                Text("장착 \(store.state.equipped.count)/\(GameData.maxEquipped)")
                    .font(Theme.body(12, .bold)).foregroundStyle(Theme.gold)
            }
            if owned.isEmpty {
                Card {
                    Text("아직 코치가 없습니다. 위에서 영입해 보세요.").font(Theme.body(13)).foregroundStyle(Theme.sub)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(owned, id: \.0.id) { pair in
                        let on = store.isEquipped(pair.0.id)
                        Button {
                            if !store.toggleEquip(pair.0.id) {
                                message = "코치는 최대 \(GameData.maxEquipped)명까지 장착할 수 있어요."
                            } else {
                                message = nil
                            }
                        } label: {
                            CoachCard(coach: pair.0, level: pair.1.level, equipped: on)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("카드를 누르면 장착하거나 해제합니다.").font(Theme.body(11)).foregroundStyle(Theme.sub)
            }
        }
    }
}

/// 코치 카드
struct CoachCard: View {
    let coach: Coach
    let level: Int
    var equipped: Bool = false

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                GradeBadge(grade: coach.grade, size: 24)
                Spacer()
                Text("Lv.\(level)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
            }
            ZStack {
                Circle().fill(coach.grade.color.opacity(0.14))
                Circle().stroke(coach.grade.color.opacity(0.5), lineWidth: 1)
                Image(systemName: coach.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(coach.grade.color)
            }
            .frame(width: 56, height: 56)

            VStack(spacing: 2) {
                Text(coach.name).font(.system(size: 16, weight: .semibold))
                Text(coach.title).font(.system(size: 11)).foregroundStyle(Theme.sub)
            }
            VStack(spacing: 3) {
                Text(coach.skillName).font(.system(size: 12, weight: .semibold)).foregroundStyle(coach.grade.color)
                Text(coach.describe(level: level))
                    .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineLimit(3).minimumScaleFactor(0.8)
                    .frame(height: 42, alignment: .top)
            }
            if equipped {
                Text("장착 중").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(Theme.gold, in: Capsule())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .panel(18, stroke: equipped ? Theme.gold.opacity(0.8) : coach.grade.color.opacity(0.35))
    }
}

/// 뽑기 결과 연출
struct PullResultView: View {
    let results: [PullResult]
    @Environment(\.dismiss) private var dismiss
    @State private var revealed = 0

    var body: some View {
        ZStack {
            Theme.background
            VStack(spacing: 14) {
                Text(revealed < results.count ? "카드를 확인하는 중" : "코치 영입 완료")
                    .font(Theme.title(20)).padding(.top, 22)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 16) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                            ZStack(alignment: .top) {
                                if i < revealed {
                                    CoachCard(coach: r.coach, level: r.level)
                                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                                    Text(r.isNew ? "NEW" : (r.refund > 0 ? "MAX · 스타 +\(r.refund)" : "LEVEL UP"))
                                        .font(.system(size: 10, weight: .bold)).tracking(0.5)
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(r.isNew ? Theme.good : Theme.gold, in: Capsule())
                                        .offset(y: -9)
                                } else {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(Theme.card)
                                        .frame(height: 210)
                                        .overlay(HomePlate().fill(Color.white.opacity(0.12)).frame(width: 34, height: 34))
                                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, results.count == 1 ? 90 : 20)
                    .padding(.top, 14)
                    .padding(.bottom, 20)
                }
                Button(revealed < results.count ? "모두 공개" : "확인") {
                    if revealed < results.count {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { revealed = results.count }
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
                try? await Task.sleep(nanoseconds: results.count == 1 ? 600_000_000 : 260_000_000)
                if revealed > i { continue }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { revealed = i + 1 }
            }
        }
    }
}
