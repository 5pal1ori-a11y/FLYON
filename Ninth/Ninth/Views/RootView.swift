import SwiftUI

struct RootView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ZStack {
            Theme.bg.ignoresSafeArea()

            if store.showSplash {
                SplashView()
            } else if store.save.career == nil {
                OnboardingView()
            } else if store.inOffseason {
                OffseasonView()
            } else {
                MainTabs()
            }

            if store.busy { BusyOverlay(text: store.progress) }

            if let t = store.toast {
                VStack {
                    Spacer()
                    Text(t)
                        .font(.system(size: 13, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .foregroundStyle(Color.white)
                        .background(Theme.ink.opacity(0.92), in: Capsule())
                        .padding(.bottom, 96)
                        .padding(.horizontal, 24)
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(Theme.ink)
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .fullScreenCover(item: $store.live) { live in
            MatchView(live: live)
                .environment(store)
                .preferredColorScheme(.light)
        }
        .sheet(item: $store.sheet) { s in
            Group {
                switch s {
                case .report: WeekReportView()
                case .archetype: ArchetypeSheet()
                case .club: SheetFrame { ClubView() }
                case .menu: SheetFrame { MenuView() }
                }
            }
            .environment(store)
        }
    }
}

/// 구단·메뉴 화면을 시트로 띄울 때의 틀
struct SheetFrame<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .foregroundStyle(Theme.ink)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.light)
    }
}

struct SplashView: View {
    @Environment(GameStore.self) private var store
    @State private var shown = false

    var body: some View {
        VStack(spacing: 18) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 210, height: 210)
                .scaleEffect(shown ? 1 : 0.86)
                .opacity(shown ? 1 : 0)
            Text("NINTH")
                .font(.system(size: 30, weight: .heavy))
                .kerning(12)
                .foregroundStyle(Theme.silverGradient)
                .opacity(shown ? 1 : 0)
            Text("야구 인생 시뮬레이션")
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)
                .opacity(shown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) { shown = true }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_700_000_000)
                withAnimation(.easeInOut(duration: 0.35)) { store.showSplash = false }
            }
        }
    }
}

struct BusyOverlay: View {
    let text: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(Theme.accent)
                Text(text.isEmpty ? "진행 중" : text).font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            .padding(26)
            .panel(18)
        }
    }
}

struct MainTabs: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch store.tab {
                case .home: HomeView()
                case .player: CareerView(mode: 0)
                case .training: TrainingView()
                case .games: GamesView()
                case .career: CareerView(mode: 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.rawValue) { tab in
                    let on = store.tab == tab
                    Button {
                        store.tab = tab
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: on ? tab.icon + ".fill" : tab.icon)
                                .font(.system(size: 18, weight: .medium))
                                .frame(height: 22)
                            Text(tab.title).font(.system(size: 10, weight: on ? .semibold : .regular))
                        }
                        .foregroundStyle(on ? Theme.accent : Theme.dim)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.7)))
                    .shadow(color: Theme.ink.opacity(0.10), radius: 12, y: 3)
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.line, lineWidth: 1))
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 2)
        }
    }
}

// MARK: - 시작: 선수 카드 선택 → 선수 생성

struct OnboardingView: View {
    @Environment(GameStore.self) private var store
    @State private var picked: PlayerCard? = nil
    @State private var name = ""
    @State private var bonus: [Attr: Int] = [:]

    private let pointBudget = 6

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image("Logo").resizable().scaledToFit().frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NINTH").font(.system(size: 22, weight: .heavy)).kerning(5).foregroundStyle(Theme.silverGradient)
                        Text(store.save.generations.isEmpty ? "새로운 야구 인생" : "\(store.save.generations.count + 1)세대의 시작")
                            .font(.system(size: 13)).foregroundStyle(Theme.sub)
                    }
                }
                .padding(.top, 12)

                Text("선수 카드를 고르세요")
                    .font(.system(size: 20, weight: .bold))
                Text("카드는 출발점입니다. 고교 1학년, 17세로 시작해 훈련과 경기로 성장합니다. 낮은 등급도 대성할 수 있습니다.")
                    .font(.system(size: 13)).foregroundStyle(Theme.sub)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.save.cards) { card in
                            Button {
                                picked = card
                                bonus = [:]
                            } label: {
                                PlayerCardView(card: card, selected: picked?.id == card.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                }

                if store.save.points >= SaveGame.drawCost {
                    SolidButton(title: "스카우트로 새 카드 찾기 (포인트 \(SaveGame.drawCost) · 보유 \(store.save.points))", icon: "binoculars", filled: false) {
                        if let c = store.drawCard() { picked = c; bonus = [:] }
                    }
                }

                if let card = picked {
                    createForm(card)
                }

                if !store.save.generations.isEmpty {
                    Panel(title: "이전 세대") {
                        ForEach(store.save.generations.reversed()) { g in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(g.id)세대 \(g.name) · \(g.pos)").font(.system(size: 14, weight: .semibold))
                                Text(g.summary).font(.system(size: 12)).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func tunable(_ card: PlayerCard) -> [Attr] {
        card.pos.isPitcher ? [.velocity, .control, .stuff, .breaking] : [.contact, .power, .eye, .speed]
    }

    private var used: Int { bonus.values.reduce(0, +) }

    @ViewBuilder
    private func createForm(_ card: PlayerCard) -> some View {
        Panel(title: "선수 생성") {
            TextField("선수 이름", text: $name)
                .font(.system(size: 16, weight: .medium))
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .submitLabel(.done)
            KeyValue(key: "포지션", value: "\(card.pos.label) · \(card.throwsHand.arm)\(card.bats.bat)")
            KeyValue(key: "유형", value: "\(card.talent.label) · \(card.growth.label)")
            KeyValue(key: "성격", value: "\(card.personality.label) — \(card.personality.note)")
            KeyValue(key: "특성", value: "\(card.trait) — \(PlayerCard.traitNote(card.trait))")
            KeyValue(key: "스카우트 평가", value: "잠재력 \(Grade.of(card.potential - 6).rawValue)~\(Grade.of(card.potential + 4).rawValue)급")

            Divider().overlay(Theme.line)
            HStack {
                Text("능력치 직접 조정").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("남은 점수 \(pointBudget - used)").font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            ForEach(tunable(card), id: \.rawValue) { k in
                HStack {
                    Text(k.label).font(.system(size: 14))
                    Spacer()
                    stepButton("minus", enabled: (bonus[k] ?? 0) > 0) { bonus[k] = (bonus[k] ?? 0) - 1 }
                    Text("+\(bonus[k] ?? 0)").font(.system(size: 14, weight: .semibold)).frame(width: 34)
                    stepButton("plus", enabled: used < pointBudget && (bonus[k] ?? 0) < 3) { bonus[k] = (bonus[k] ?? 0) + 1 }
                }
            }
            SolidButton(title: "이 선수로 시작하기", icon: "play.fill") {
                store.startCareer(card: card, name: name, bonus: bonus)
            }
            .padding(.top, 4)
        }
    }

    private func stepButton(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 34, height: 34)
                .background(Theme.panel2, in: Circle())
                .opacity(enabled ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 오프시즌

struct OffseasonView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        let c = store.save.career
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(store.save.world.year) 오프시즌").font(.system(size: 26, weight: .bold))
                    if let u = store.user {
                        Text("\(u.name) · \(u.age)세 · \(c?.stage.label ?? "")").font(.system(size: 13)).foregroundStyle(Theme.sub)
                    }
                }
                .padding(.top, 16)

                if let lines = c?.report, !lines.isEmpty {
                    Panel(title: "시즌 결산") {
                        ForEach(lines.indices, id: \.self) { i in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Theme.silver).frame(width: 4, height: 4).offset(y: -3)
                                Text(lines[i]).font(.system(size: 13))
                            }
                        }
                    }
                }

                if let choices = c?.choices, !choices.isEmpty {
                    Text("다음 행보를 선택하세요").font(.system(size: 17, weight: .bold)).padding(.top, 4)
                    ForEach(choices) { ch in
                        Button {
                            store.choose(ch)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: icon(ch.kind))
                                    .font(.system(size: 17))
                                    .foregroundStyle(Theme.silver)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ch.title).font(.system(size: 15, weight: .semibold))
                                    Text(ch.detail).font(.system(size: 12)).foregroundStyle(Theme.sub).multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                            }
                            .padding(15)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .panel()
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    SolidButton(title: "\(store.save.world.year + 1) 시즌 시작", icon: "play.fill") { store.continueSeason() }
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private func icon(_ k: ChoiceKind) -> String {
        switch k {
        case .signPro: return "signature"
        case .college: return "graduationcap"
        case .independent: return "figure.run"
        case .stay: return "arrow.forward.circle"
        case .staffRole: return "person.badge.shield.checkmark"
        case .retirePlayer: return "flag.checkered"
        case .finish: return "sunset"
        }
    }
}
