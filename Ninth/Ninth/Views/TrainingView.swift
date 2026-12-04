import SwiftUI

/// 훈련 시설과 주간 훈련 계획
struct TrainingView: View {
    @Environment(GameStore.self) private var store
    @State private var slot = 0
    @State private var open: Facility? = nil

    var body: some View {
        Screen(title: "훈련", subtitle: store.weekText) {
            if let c = store.career, let u = store.user {
                if c.stage == .staff {
                    Panel(title: "지도자 단계") {
                        Text("현역에서 물러났습니다. 이제는 선수단과 구단을 이끄는 일이 훈련입니다.")
                            .font(.system(size: 13)).foregroundStyle(Theme.sub)
                        SolidButton(title: "구단 화면 열기", icon: "shield.lefthalf.filled") { store.sheet = .club }
                    }
                } else {
                    planPanel(c, u)
                    Text("훈련 시설").font(.system(size: 15, weight: .bold)).padding(.top, 4)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Facility.list(pitcher: u.isPitcher)) { f in facilityCard(f, u) }
                    }
                    SolidButton(title: "이 계획으로 이번 주 진행", icon: "play.fill") {
                        store.tab = .home
                        store.runWeek()
                    }
                    if c.trainerWeeks > 0 { Chip(text: "개인 트레이너 \(c.trainerWeeks)주 남음 · 훈련 효과 +20%", color: Theme.good) }
                }
            }
        }
        .sheet(item: $open) { f in
            FacilitySheet(facility: f, slot: slot) { d in
                store.setPlan(slot, d)
                slot = (slot + 1) % SaveGame.planSlots
                open = nil
            }
            .environment(store)
        }
    }

    private func planPanel(_ c: Career, _ u: Player) -> some View {
        let plan = Array((c.plan + [Drill](repeating: .rest, count: SaveGame.planSlots)).prefix(SaveGame.planSlots))
        let load = SaveGame.planLoad(plan)
        let after = clamp(u.fatigue + load, 0, 100)
        return Panel(title: "이번 주 훈련 계획", trailing: "칸을 고르고 시설에서 훈련 선택") {
            ForEach(plan.indices, id: \.self) { i in
                let d = plan[i]
                Button { slot = i } label: {
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(slot == i ? Color.white : Theme.sub)
                            .frame(width: 26, height: 26)
                            .background(slot == i ? Theme.accent : Theme.panel2, in: Circle())
                        Image(systemName: d.facility.icon).font(.system(size: 15)).foregroundStyle(d == .rest ? Theme.dim : Theme.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.label).font(.system(size: 14, weight: .semibold))
                            Text(d == .rest ? "피로 회복" : d.targets.prefix(3).map { $0.0.label }.joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(Theme.sub)
                        }
                        Spacer(minLength: 0)
                        Text(String(format: "피로 %+.0f", d.load)).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(d.load > 12 ? Theme.bad : (d.load <= 0 ? Theme.good : Theme.sub))
                    }
                    .padding(10)
                    .background(slot == i ? Theme.accent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(slot == i ? Theme.accent.opacity(0.5) : Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Meter(name: "현재 피로", value: u.fatigue, color: u.fatigue > 60 ? Theme.bad : (u.fatigue > 30 ? Theme.gold : Theme.good))
            Meter(name: "훈련 뒤 예상 피로", value: after, color: after > 65 ? Theme.bad : (after > 40 ? Theme.gold : Theme.good))
            Text(after > 65 ? "계획이 과합니다. 지친 상태에서는 훈련 효과가 절반까지 떨어지고 부상 위험이 커집니다."
                 : (load < -20 ? "회복 위주의 주간입니다. 성장은 더디지만 몸이 가벼워집니다." : "무리 없는 계획입니다. 같은 훈련을 반복하면 효과가 조금씩 줄어듭니다."))
                .font(.system(size: 12)).foregroundStyle(after > 65 ? Theme.bad : Theme.sub)
        }
    }

    private func facilityCard(_ f: Facility, _ u: Player) -> some View {
        Button { open = f } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(0.10))
                    Image(systemName: f.icon).font(.system(size: 26, weight: .light)).foregroundStyle(Theme.accent)
                }
                .frame(height: 64)
                Text(f.label).font(.system(size: 15, weight: .bold))
                Text(f.note).font(.system(size: 11)).foregroundStyle(Theme.sub).lineLimit(2).frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                Text("훈련 \(Drill.list(f, pitcher: u.isPitcher).count)종").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.navy)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel(16)
        }
        .buttonStyle(.plain)
    }
}

/// 시설 안: 훈련 목록과 상세
struct FacilitySheet: View {
    @Environment(GameStore.self) private var store
    let facility: Facility
    let slot: Int
    let onPick: (Drill) -> Void

    var body: some View {
        let u = store.user
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: facility.icon).font(.system(size: 24)).foregroundStyle(Theme.accent)
                        .frame(width: 52, height: 52).background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(facility.label).font(.system(size: 22, weight: .bold))
                        Text(facility.note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                }
                ForEach(Drill.list(facility, pitcher: u?.isPitcher ?? false)) { d in
                    Panel {
                        HStack {
                            Text(d.label).font(.system(size: 16, weight: .bold))
                            Spacer()
                            Chip(text: "부상 위험 \(d.riskLabel)", color: d.risk >= 3 ? Theme.bad : (d.risk == 2 ? Theme.gold : Theme.good))
                        }
                        Text(d.purpose).font(.system(size: 13)).foregroundStyle(Theme.sub)
                        if !d.targets.isEmpty {
                            ForEach(Array(d.targets.enumerated()), id: \.offset) { _, t in
                                HStack(spacing: 8) {
                                    Text(t.0.label).font(.system(size: 12)).foregroundStyle(Theme.sub).frame(width: 84, alignment: .leading)
                                    Bar(value: t.1 / 1.8, color: Theme.accent)
                                    Text(t.1 >= 1.3 ? "크게" : (t.1 >= 0.7 ? "보통" : "조금")).font(.system(size: 11, weight: .semibold)).frame(width: 30, alignment: .trailing)
                                    if let p = u { Text("\(Int(p[t.0]))").font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 22, alignment: .trailing) }
                                }
                            }
                        }
                        HStack(spacing: 14) {
                            Label(String(format: "피로 %+.0f", d.load), systemImage: "bolt.heart").font(.system(size: 11)).foregroundStyle(Theme.sub)
                            Label("훈련 1칸", systemImage: "clock").font(.system(size: 11)).foregroundStyle(Theme.sub)
                        }
                        SolidButton(title: "훈련 \(slot + 1)번 칸에 넣기", icon: "plus") { onPick(d) }
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .presentationDetents([.large])
        .preferredColorScheme(.light)
    }
}

/// 주간 성장 결과
struct WeekReportView: View {
    @Environment(GameStore.self) private var store
    @State private var shown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = store.career, let r = c.lastReport {
                    Text("\(r.week)주차 성장 결과").font(.system(size: 24, weight: .bold))
                    Panel(title: "종합 능력치") {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(String(format: "%.1f", r.ovrBefore)).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(Theme.sub)
                            Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.dim)
                            Text(String(format: "%.1f", shown ? r.ovrAfter : r.ovrBefore))
                                .font(.system(size: 38, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
                                .contentTransition(.numericText())
                            Text(String(format: "%+.2f", r.ovrAfter - r.ovrBefore)).font(.system(size: 15, weight: .bold))
                                .foregroundStyle(r.ovrAfter >= r.ovrBefore ? Theme.good : Theme.bad)
                        }
                        if c.ovrHistory.count > 1 { OvrChart(values: c.ovrHistory).frame(height: 90) }
                    }
                    Panel(title: "성장한 능력치", trailing: r.gains.isEmpty ? nil : "훈련 전 → 훈련 후") {
                        if r.gains.isEmpty { Text("이번 주에는 눈에 띄는 변화가 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
                        ForEach(r.gains) { g in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(g.attr.label).font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Text(String(format: "%.1f → %.1f", g.before, g.after)).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.sub)
                                    Text(String(format: "+%.1f", g.after - g.before)).font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.good).frame(width: 44, alignment: .trailing)
                                }
                                GrowthBar(before: g.before / 100, after: (shown ? g.after : g.before) / 100)
                            }
                        }
                    }
                    Panel(title: "훈련 성과") {
                        KeyValue(key: "한 훈련", value: r.drills.map { $0.label }.joined(separator: " · "))
                        KeyValue(key: "훈련 효율", value: "\(Int(r.efficiency * 100))%")
                        KeyValue(key: "피로", value: "\(Int(r.fatigueBefore)) → \(Int(r.fatigueAfter))")
                        Text("이번 주 경기").font(.system(size: 13)).foregroundStyle(Theme.sub)
                        Text(r.games).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        ForEach(r.notes, id: \.self) { n in Text(n).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.bad) }
                    }
                    Panel(title: "코치 평가") {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "person.wave.2.fill").font(.system(size: 18)).foregroundStyle(Theme.navy)
                            Text("“\(r.coach)”").font(.system(size: 14, weight: .medium))
                        }
                        Text("다음 훈련 추천: " + r.recommend).font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                    if let g = store.save.goal {
                        Panel(title: "목표까지", trailing: "\(Int(g.progress * 100))%") {
                            Text(g.title).font(.system(size: 14, weight: .bold))
                            Bar(value: g.progress, color: Theme.accent, height: 7)
                        }
                    }
                    SolidButton(title: "확인", icon: "checkmark") {
                        store.sheet = store.career?.archetypeReady == true ? .archetype : nil
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .presentationDetents([.large])
        .preferredColorScheme(.light)
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                withAnimation(.easeOut(duration: 0.9)) { shown = true }
            }
        }
    }
}

/// 훈련 전(회색)과 훈련 후(초록)를 겹쳐 보여 주는 막대
struct GrowthBar: View {
    let before: Double
    let after: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.08))
                Capsule().fill(Theme.good).frame(width: max(2, w * CGFloat(min(max(after, 0), 1))))
                Capsule().fill(Theme.navy.opacity(0.75)).frame(width: max(2, w * CGFloat(min(max(before, 0), 1))))
            }
        }
        .frame(height: 8)
    }
}

/// 성장 방향 선택
struct ArchetypeSheet: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("성장 방향 선택").font(.system(size: 24, weight: .bold))
                Text("같은 능력치로 시작해도 방향에 따라 다른 선수로 자랍니다. 고른 방향의 능력치는 훈련 효과가 35% 더 큽니다.")
                    .font(.system(size: 13)).foregroundStyle(Theme.sub)
                ForEach(Archetype.options(pitcher: store.user?.isPitcher ?? false)) { a in
                    Panel {
                        Text(a.label).font(.system(size: 17, weight: .bold))
                        Text(a.note).font(.system(size: 13)).foregroundStyle(Theme.sub)
                        if let u = store.user {
                            ForEach(a.attrs, id: \.rawValue) { k in AttrRow(name: k.label, value: u[k]) }
                        }
                        SolidButton(title: "\(a.label)(으)로 성장", icon: "arrow.triangle.branch") { store.chooseArchetype(a) }
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .presentationDetents([.large])
        .preferredColorScheme(.light)
    }
}
