import SwiftUI

struct GameView: View {
    @ObservedObject var store: GameStore

    var body: some View {
        ZStack {
            if let scene = store.scene {
                SceneHost(scene: scene).ignoresSafeArea()
            }
            VStack(spacing: 8) {
                TopBar(store: store)
                MissionChip(mission: store.hud.mission)
                if let b = store.banner {
                    BannerView(banner: b)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
                if let t = store.toast {
                    Text(t)
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.72), in: Capsule())
                        .foregroundStyle(.white)
                        .transition(.opacity)
                }
                if let p = store.pending {
                    PendingCard(store: store, pending: p)
                } else if let info = store.selInfo {
                    SelectionCard(store: store, info: info)
                }
                ToolPanel(store: store)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)

            if let r = store.report {
                Color.black.opacity(0.45).ignoresSafeArea()
                ReportView(store: store, report: r)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: store.banner)
        .animation(.easeInOut(duration: 0.2), value: store.toast)
        .animation(.spring(duration: 0.3), value: store.report?.day)
        .sheet(isPresented: $store.showMenu) { ResortMenu(store: store) }
        .sheet(isPresented: $store.showHelp) { HelpView() }
        .fullScreenCover(isPresented: Binding(get: { store.ride != nil }, set: { if !$0 { store.endRide() } })) {
            if let ride = store.ride {
                RideView(ride: ride, onClose: { store.endRide() }, onRetry: { store.retryRide() })
                    .id(ObjectIdentifier(ride))
            }
        }
    }
}

// MARK: - 위쪽 정보

struct TopBar: View {
    @ObservedObject var store: GameStore

    var body: some View {
        let h = store.hud
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(h.day)일차 · \(h.clock)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                Text("\(h.weather.emoji) \(h.weather.name) · 눈 \(Int(h.snow))cm")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                Text("₩\(won(h.money))")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(h.money < 0 ? .red : Palette.deep)
                    .monospacedDigit()
                HStack(spacing: 6) {
                    Text("★\(String(format: "%.1f", h.rating))").foregroundStyle(.orange)
                    Text("👥\(h.live)")
                }
                .font(.system(size: 12, weight: .bold))
            }
            Button {
                store.paused.toggle()
            } label: {
                Image(systemName: store.paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(store.paused ? Color.orange : Color.white, in: Circle())
                    .foregroundStyle(store.paused ? .white : Palette.deep)
            }
            Button {
                store.cycleSpeed()
            } label: {
                Text(store.paused ? "▶︎" : "\(store.speed)x")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .frame(width: 34, height: 34)
                    .background(Color.white, in: Circle())
                    .foregroundStyle(Palette.deep)
            }
            Button {
                store.showMenu = true
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Color.white, in: Circle())
                    .foregroundStyle(Palette.deep)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
    }
}

struct MissionChip: View {
    let mission: Int

    var body: some View {
        HStack(spacing: 8) {
            if mission < missions.count {
                let m = missions[mission]
                Text("🎯").font(.system(size: 18))
                VStack(alignment: .leading, spacing: 1) {
                    Text("미션 \(mission + 1). \(m.title)").font(.system(size: 13, weight: .bold))
                    Text(m.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Text("+\(won(m.reward))")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(.green)
            } else {
                Text("🏆 모든 미션 완료! 전설의 설산이 되었어요")
                    .font(.system(size: 13, weight: .bold))
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct BannerView: View {
    let banner: Banner

    var body: some View {
        HStack(spacing: 10) {
            Text(banner.emoji).font(.system(size: 26))
            Text(banner.text)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.36, blue: 0.85), Color(red: 0.45, green: 0.25, blue: 0.85)],
                           startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
    }
}

// MARK: - 도구

struct ToolPanel: View {
    @ObservedObject var store: GameStore
    @State private var lastLift: LiftKind = .chair2
    @State private var lastBuilding: BuildingKind = .lodge

    var body: some View {
        VStack(spacing: 8) {
            if case .lift(let current) = store.tool {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LiftKind.allCases) { k in
                            PickCard(emoji: k.emoji, title: k.name, price: "\(won(k.baseCost))~", note: k.blurb, selected: k == current) {
                                lastLift = k
                                store.tool = .lift(k)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            if case .building(let current) = store.tool {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(BuildingKind.allCases) { k in
                            PickCard(emoji: k.emoji, title: k.name, price: won(k.cost), note: nil, selected: k == current) {
                                lastBuilding = k
                                store.tool = .building(k)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            Text(instruction)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.deep.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.white.opacity(0.8), in: Capsule())
            HStack(spacing: 6) {
                ToolButton(symbol: "hand.point.up.left.fill", title: "둘러보기", active: store.tool.group == 0) { store.tool = .browse }
                ToolButton(symbol: "scribble.variable", title: "코스", active: store.tool.group == 1) { store.tool = .slope }
                ToolButton(symbol: "cablecar.fill", title: "리프트", active: store.tool.group == 2) { store.tool = .lift(lastLift) }
                ToolButton(symbol: "house.fill", title: "건물", active: store.tool.group == 3) { store.tool = .building(lastBuilding) }
                ToolButton(symbol: "figure.skiing.downhill", title: "직접 타기", active: store.tool.group == 5) { store.tool = .ride }
                ToolButton(symbol: "trash.fill", title: "철거", active: store.tool.group == 4) { store.tool = .demolish }
            }
            .padding(6)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var instruction: String {
        switch store.tool {
        case .browse: return "손님·리프트·코스를 눌러 보세요 · 드래그 이동 · 두 손가락 확대"
        case .slope: return "산 위에서 아래로 한 손가락으로 그어요 · 화면 이동은 두 손가락"
        case .lift(let k): return "\(k.name): 아래 정류장과 위 정류장을 차례로 누르세요"
        case .building(let k): return "\(k.emoji) \(k.rule)"
        case .demolish: return "철거할 것을 누르세요 (건설비 30% 환급)"
        case .ride: return "⛷️ 타고 싶은 코스를 누르면 3D로 직접 내려가요!"
        }
    }
}

struct ToolButton: View {
    let symbol: String
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18, weight: .bold))
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(active ? Color(red: 0.16, green: 0.42, blue: 0.92) : Color.white.opacity(0.0), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(active ? .white : Palette.deep)
        }
    }
}

struct PickCard: View {
    let emoji: String
    let title: String
    let price: String
    let note: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(emoji).font(.system(size: 18))
                    Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.deep).lineLimit(1)
                }
                Text(price).font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(.orange)
                if let note {
                    Text(note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2).frame(width: 120, alignment: .leading)
                }
            }
            .padding(9)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Color.orange : Color.clear, lineWidth: 3))
        }
    }
}

// MARK: - 확인 카드

struct PendingCard: View {
    @ObservedObject var store: GameStore
    let pending: Pending

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch pending {
            case .slope(let path, let q):
                HStack {
                    Text("\(q.difficulty.symbol) \(q.difficulty.name) 코스")
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundStyle(q.difficulty.color)
                    Spacer()
                    Text(won(q.cost)).font(.system(size: 17, weight: .heavy, design: .rounded))
                }
                Text("\(path.count)칸 · 경사 \(String(format: "%.1f", q.steepness))" + (q.cleared > 0 ? " · 나무 \(q.cleared)칸 베기" : ""))
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                Text(audience(q.difficulty)).font(.system(size: 13))
                if !q.connectedTop { Warn(text: "시작점이 리프트 정상과 떨어져 있어요. 손님이 올 수 없어요") }
                if !q.connectedEnd { Warn(text: "끝이 베이스·리프트와 이어지지 않아 걸어 내려가야 해요") }
                if let r = q.reason { Warn(text: r) }
                ConfirmRow(store: store, ok: q.valid, okTitle: "건설", destructive: false)
            case .lift(let kind, let q):
                HStack {
                    Text("\(kind.emoji) \(kind.name)").font(.system(size: 19, weight: .heavy, design: .rounded))
                    Spacer()
                    Text(won(q.cost)).font(.system(size: 17, weight: .heavy, design: .rounded))
                }
                let perHour = Int(Double(kind.seats) / kind.interval * ResortSim.secondsPerHour)
                Text("\(Int(q.length.rounded()))칸 · 1시간에 \(perHour)명 · 하루 유지비 \(won(kind.upkeep))")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                if let r = q.reason { Warn(text: r) }
                ConfirmRow(store: store, ok: q.valid, okTitle: "개통", destructive: false)
            case .demolish(_, let name, let refund):
                Text("\(name) 철거할까요?").font(.system(size: 18, weight: .heavy, design: .rounded))
                Text("환급 \(won(refund)) · 이용 중인 손님은 걸어 내려가요").font(.system(size: 13)).foregroundStyle(.secondary)
                ConfirmRow(store: store, ok: true, okTitle: "철거", destructive: true)
            }
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    private func audience(_ d: Difficulty) -> String {
        switch d {
        case .green: return "👶 모든 손님이 탈 수 있어요. 초보가 좋아해요"
        case .blue: return "🙂 중급자 이상이 좋아해요. 초보는 무서워해요"
        case .red: return "😎 상급자 이상용. 초보·중급자는 넘어져요"
        case .black: return "🔥 전문가 전용! 다른 손님은 벌벌 떨어요"
        }
    }
}

struct Warn: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.orange)
    }
}

struct ConfirmRow: View {
    @ObservedObject var store: GameStore
    let ok: Bool
    let okTitle: String
    let destructive: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button {
                store.cancelPending()
            } label: {
                Text("취소").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(Color(white: 0.92), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(Palette.deep)
            }
            Button {
                store.confirmPending()
            } label: {
                Text(okTitle).font(.system(size: 16, weight: .heavy)).frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(ok ? (destructive ? Color.red : Color(red: 0.16, green: 0.42, blue: 0.92)) : Color.gray.opacity(0.5),
                                in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            .disabled(!ok)
        }
        .padding(.top, 2)
    }
}

struct SelectionCard: View {
    @ObservedObject var store: GameStore
    let info: SelInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title).font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(info.tint)
                    Text(info.subtitle).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.selection = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(.gray.opacity(0.6))
                }
            }
            ForEach(info.lines, id: \.self) { line in
                Text(line).font(.system(size: 13))
            }
            if !info.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(info.actions, id: \.self) { a in
                        Button {
                            store.perform(a)
                        } label: {
                            Text(title(a)).font(.system(size: 14, weight: .bold))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(color(a), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    private func title(_ a: SelAction) -> String {
        switch a {
        case .renovate: return "🛠 리모델링 \(won(ResortSim.renovateCost))"
        case .repair: return "🔧 수리 \(won(ResortSim.repairCost))"
        case .demolish: return "철거"
        case .ride: return "⛷️ 직접 타기 (3D)"
        }
    }

    private func color(_ a: SelAction) -> Color {
        switch a {
        case .renovate: return Color(red: 0.16, green: 0.42, blue: 0.92)
        case .repair: return .orange
        case .demolish: return .red.opacity(0.85)
        case .ride: return Color(red: 0.1, green: 0.65, blue: 0.4)
        }
    }
}
