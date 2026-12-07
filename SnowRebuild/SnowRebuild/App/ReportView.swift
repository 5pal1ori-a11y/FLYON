import SwiftUI

// MARK: - 하루 결산

struct ReportView: View {
    @ObservedObject var store: GameStore
    let report: DayReport

    var body: some View {
        let seasonEnd = report.day == seasonDays
        ScrollView {
            VStack(spacing: 14) {
                Text(seasonEnd ? "🏁 시즌 종료!" : "🌙 \(report.day)일차 결산")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundStyle(Palette.deep)
                Text("\(report.weather.emoji) \(report.weather.name) · 손님 \(report.guests)명 · 시즌 \(min(report.day, seasonDays))/\(seasonDays)일")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)

                if seasonEnd, let sim = store.sim {
                    let grade = seasonGrade(rating: report.ratingAfter, profit: sim.s.totalProfit)
                    VStack(spacing: 4) {
                        Text(grade.0).font(.system(size: 64, weight: .black, design: .rounded)).foregroundStyle(grade.2)
                        Text(grade.1).font(.system(size: 15, weight: .bold))
                        Text("시즌 손님 \(sim.s.totalGuests)명 · 시즌 순이익 \(won(sim.s.totalProfit)) · 최고 \(sim.s.bestDayGuests)명/일")
                            .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Text("계속 운영하면서 남은 미션에 도전할 수 있어요").font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
                }

                VStack(spacing: 8) {
                    MoneyRow(label: "🎟️ 리프트권", value: report.tickets)
                    MoneyRow(label: "☕️ 매점·렌탈·식당", value: report.shops)
                    if report.bonus > 0 { MoneyRow(label: "🎁 미션·특종 보너스", value: report.bonus) }
                    MoneyRow(label: "🔧 유지비·인건비", value: -report.upkeep)
                    Divider()
                    MoneyRow(label: "순이익", value: report.profit, bold: true)
                }
                .padding(14)
                .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 16))

                HStack(spacing: 10) {
                    StatTile(title: "평균 만족도", value: "\(face(report.avgSatisfaction)) \(Int(report.avgSatisfaction))")
                    StatTile(title: "평점", value: String(format: "★%.1f", report.ratingAfter),
                             note: delta(report.ratingAfter - report.ratingBefore))
                    StatTile(title: "적설", value: "\(Int(report.snowDepth))cm")
                }

                if !report.voices.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("📣 손님의 목소리").font(.system(size: 15, weight: .bold))
                        ForEach(report.voices, id: \.self) { v in
                            Text("• \(v)").font(.system(size: 13))
                        }
                        Text(advice).font(.system(size: 12)).foregroundStyle(.blue)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 16))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("내일 날씨: \(report.tomorrow.emoji) \(report.tomorrow.name)").font(.system(size: 15, weight: .bold))
                    Text(report.tomorrow.tip).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))

                Button {
                    store.nextDay()
                } label: {
                    Text(seasonEnd ? "계속 운영하기 ▶︎" : "다음 날 시작 ▶︎")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.16, green: 0.42, blue: 0.92), in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
            }
            .padding(20)
        }
        .frame(maxHeight: 640)
        .background(.white, in: RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 16)
        .shadow(radius: 20)
    }

    private var advice: String {
        let top = report.voices.first ?? ""
        if top.contains("줄") { return "💡 리프트를 더 놓거나 빠른 리프트로 바꿔 보세요" }
        if top.contains("코스가 없") { return "💡 리프트 정상(초록 원)에서 시작하는 코스를 그려 주세요" }
        if top.contains("어려워") || top.contains("패트롤") { return "💡 초급(●)·중급(■) 코스를 늘리고 패트롤 초소를 지어 보세요" }
        if top.contains("쉴 곳") { return "💡 베이스에 스키하우스를 지어 주세요" }
        if top.contains("얼음") { return "💡 코스 옆에 제설기를 지어 주세요" }
        if top.contains("쉬워") { return "💡 상급(◆)·최상급(◆◆) 코스를 만들어 보세요" }
        if top.contains("끊겼") { return "💡 코스 끝을 베이스나 리프트 아래 정류장에 이어 주세요" }
        if top.contains("덜컹") || top.contains("멈췄") { return "💡 낡은 리프트를 리모델링하세요" }
        if top.contains("리프트가 없") { return "💡 베이스에서 출발하는 리프트를 놓아 주세요" }
        return "💡 손님을 눌러 보면 무슨 생각을 하는지 알 수 있어요"
    }

    private func face(_ v: Double) -> String {
        v >= 80 ? "😍" : v >= 65 ? "😀" : v >= 50 ? "🙂" : v >= 35 ? "😕" : "😡"
    }

    private func delta(_ d: Double) -> String {
        if abs(d) < 0.05 { return "변화 없음" }
        return d > 0 ? String(format: "▲ %.1f", d) : String(format: "▼ %.1f", -d)
    }
}

func seasonGrade(rating: Double, profit: Double) -> (String, String, Color) {
    if rating >= 4.5 && profit >= 50000 { return ("S", "전설의 설산! 모두가 가고 싶어 하는 스키장", .purple) }
    if rating >= 4.0 { return ("A", "인기 스키장으로 완벽하게 부활했어요", .blue) }
    if rating >= 3.2 { return ("B", "꽤 괜찮은 스키장이 되었어요", .green) }
    if rating >= 2.4 { return ("C", "조금 나아졌지만 아직 갈 길이 멀어요", .orange) }
    return ("D", "손님들이 발길을 끊었어요...", .red)
}

struct MoneyRow: View {
    let label: String
    let value: Double
    var bold = false

    var body: some View {
        HStack {
            Text(label).font(.system(size: 14, weight: bold ? .heavy : .medium))
            Spacer()
            Text((value >= 0 ? "+" : "") + won(value))
                .font(.system(size: bold ? 18 : 14, weight: .heavy, design: .rounded))
                .foregroundStyle(value >= 0 ? Color(red: 0.1, green: 0.6, blue: 0.3) : .red)
                .monospacedDigit()
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var note: String?

    var body: some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .heavy, design: .rounded))
            if let note { Text(note).font(.system(size: 11, weight: .bold)).foregroundStyle(note.hasPrefix("▼") ? .red : .green) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 운영 메뉴

struct ResortMenu: View {
    @ObservedObject var store: GameStore
    @State private var price: Double = 6

    var body: some View {
        NavigationStack {
            List {
                if let sim = store.sim {
                    Section("리프트권 가격") {
                        Stepper(value: $price, in: 3...12, step: 0.5) {
                            VStack(alignment: .leading) {
                                Text("1일권 \(String(format: "%.1f", price))만 원").font(.headline)
                                Text("예상 손님 하루 약 \(sim.previewDemand(price: price))명 (오늘 날씨 기준)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onChange(of: price) { _, v in store.setTicket(v) }
                        Text("비싸면 손님이 줄고, 10만 원 이상이면 만족도도 떨어져요. 바뀐 가격은 새로 오는 손님부터, 손님 수는 내일부터 반영돼요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section("스키장 현황") {
                        LabeledContent("시설", value: "코스 \(sim.s.slopes.count) · 리프트 \(sim.s.lifts.count) · 건물 \(sim.s.buildings.count)")
                        LabeledContent("하루 유지비", value: won(dailyUpkeep(sim)))
                        LabeledContent("야간 개장", value: sim.nightOpen ? "켜짐 (21시까지)" : "꺼짐 (야간 조명 필요)")
                        LabeledContent("시즌 누적 손님", value: "\(sim.s.totalGuests)명")
                        LabeledContent("최고 하루 손님", value: "\(sim.s.bestDayGuests)명")
                        LabeledContent("시즌 순이익", value: won(sim.s.totalProfit))
                        LabeledContent("예티 사진", value: "\(sim.s.yetiPhotos)장")
                    }
                    if !sim.s.history.isEmpty {
                        Section("최근 순이익") {
                            ProfitBars(history: Array(sim.s.history.suffix(10)))
                                .frame(height: 110)
                        }
                    }
                }
                Section {
                    Button("📖 게임 방법") {
                        store.showMenu = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.showHelp = true }
                    }
                    Button("💾 저장하고 처음 화면으로") { store.exitToMenu() }
                    Text("저장은 하루가 끝날 때와 처음 화면으로 나갈 때 돼요. 이어하면 그날 아침 9시부터 다시 시작해요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("운영 메뉴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { store.showMenu = false }
                }
            }
        }
        .onAppear { price = store.sim?.s.ticketPrice ?? 6 }
        .presentationDetents([.medium, .large])
    }

    private func dailyUpkeep(_ sim: ResortSim) -> Double {
        40 + sim.s.lifts.reduce(0.0) { $0 + $1.upkeep } + sim.s.buildings.reduce(0.0) { $0 + $1.kind.upkeep }
    }
}

struct ProfitBars: View {
    let history: [DayReport]

    var body: some View {
        let maxAbs = max(1, history.map { abs($0.profit) }.max() ?? 1)
        HStack(alignment: .center, spacing: 6) {
            ForEach(history) { r in
                VStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        Color.clear
                        if r.profit > 0 {
                            RoundedRectangle(cornerRadius: 3).fill(Color.green).frame(height: CGFloat(r.profit / maxAbs) * 40)
                        }
                    }
                    .frame(height: 40)
                    ZStack(alignment: .top) {
                        Color.clear
                        if r.profit < 0 {
                            RoundedRectangle(cornerRadius: 3).fill(Color.red).frame(height: CGFloat(-r.profit / maxAbs) * 40)
                        }
                    }
                    .frame(height: 40)
                    Text("\(r.day)").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - 게임 방법

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("목표") {
                    HelpRow(emoji: "🏚️", text: "낡은 스키장을 인수했어요. 코스와 리프트를 다시 설계해 손님을 모으고, 40일 시즌 동안 평점을 올리세요.")
                    HelpRow(emoji: "🎯", text: "화면 위의 미션을 하나씩 깨면 보상금을 받아요.")
                }
                Section("코스 만들기") {
                    HelpRow(emoji: "〰️", text: "코스 도구를 고르고, 산 위에서 아래로 손가락을 그어요. 오르막·평지와 바위는 지날 수 없어요.")
                    HelpRow(emoji: "📐", text: "경사가 급할수록 어려워요. ●초급 ■중급 ◆상급 ◆◆최상급. 옆으로 비스듬히 그리면 완만해져요.")
                    HelpRow(emoji: "🟢", text: "코스는 리프트 정상(초록 원) 근처에서 시작하고, 베이스(아래 회색)나 다른 리프트 아래 정류장에서 끝나야 손님이 이어 탈 수 있어요.")
                    HelpRow(emoji: "🌲", text: "숲을 지나가면 나무 베는 비용이 더 들어요.")
                }
                Section("리프트") {
                    HelpRow(emoji: "🚡", text: "리프트 도구에서 종류를 고르고 아래 정류장과 위 정류장을 차례로 누르세요. 위·아래는 자동으로 맞춰져요.")
                    HelpRow(emoji: "⏱️", text: "줄이 길면 손님이 화가 나요. 빠른 리프트(4인·곤돌라)는 많이 태워요. 곤돌라는 눈보라에도 다녀요.")
                    HelpRow(emoji: "🔧", text: "고장 난 리프트는 눌러서 수리하세요. 낡은 리프트는 리모델링하면 빨라지고 덜 고장나요.")
                }
                Section("손님") {
                    HelpRow(emoji: "⛷️", text: "손님마다 실력이 달라요. 초보 40% · 중급자 35% · 상급자 20% · 전문가 5%. 실력에 맞는 코스를 타면 기뻐해요.")
                    HelpRow(emoji: "💬", text: "손님 머리 위 이모지는 기분이에요. 눌러 보면 무슨 생각인지 볼 수 있어요. 하루가 끝나면 '손님의 목소리'로 불만을 알려 줘요.")
                    HelpRow(emoji: "⭐", text: "가끔 인플루언서가 와요. 만족시키면 평점과 손님이 크게 늘어요.")
                }
                Section("⛷️ 직접 타기 (3D)") {
                    HelpRow(emoji: "🎿", text: "아래 '직접 타기'를 누르고 코스를 고르면, 내가 만든 코스를 3D로 직접 타고 내려가요. 손님들도 같이 타고 있어요.")
                    HelpRow(emoji: "👉", text: "화면을 좌우로 밀면 방향이 바뀌어요. '기울여 조종'을 켜면 폰을 기울여서 조종해요. 브레이크는 누르고 있는 동안 속도가 줄어요.")
                    HelpRow(emoji: "❄️", text: "눈꽃을 모으고 깃발 문 사이로 지나가세요. 나무에 부딪히면 넘어져요.")
                    HelpRow(emoji: "🌀", text: "점프대나 점프 버튼으로 뜬 다음 좌우로 밀면 회전! 180°마다 보너스, 착지를 못 하면 넘어져요.")
                    HelpRow(emoji: "🎁", text: "도착하면 기록과 별점이 나오고, 하루 3번까지 보상금을 받아요.")
                }
                Section("건물") {
                    HelpRow(emoji: "🏠", text: "스키하우스·카페·렌탈샵은 베이스에, 전망 레스토랑은 산 위쪽에 지어요.")
                    HelpRow(emoji: "❄️", text: "제설기는 반경 4칸 코스가 얼음판이 되는 걸 막아요. 포근한 날과 눈이 적을 때 중요해요.")
                    HelpRow(emoji: "🏂", text: "점프대는 중급 이상 코스 위에 지어요. 지나가는 손님이 점프해요!")
                    HelpRow(emoji: "💡", text: "야간 조명이 있으면 21시까지 열고, 사흘마다 불꽃놀이를 해요.")
                }
                Section("날씨와 이벤트") {
                    HelpRow(emoji: "❄️", text: "눈이 많이 온 다음 날은 파우더 데이! 손님이 1.6배.")
                    HelpRow(emoji: "🌪️", text: "눈보라 날은 11~13시에 리프트가 멈춰요(곤돌라·무빙워크 제외).")
                    HelpRow(emoji: "🦶", text: "예티 발자국 소식이 들리면 숲을 잘 살펴보세요. 예티를 누르면 특종 사진!")
                }
                Section("조작") {
                    HelpRow(emoji: "👆", text: "한 손가락 드래그: 화면 이동 (코스 도구에서는 두 손가락) · 두 손가락 벌리기: 확대")
                    HelpRow(emoji: "⏩", text: "위쪽 버튼으로 일시정지·1x·2x·3x 속도를 바꿔요.")
                }
                Section {
                    Text("이 게임의 산, 캐릭터, 그림은 모두 코드로 만든 오리지널이에요. 실제 스키장과는 관계가 없어요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("게임 방법")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
        }
    }
}

struct HelpRow: View {
    let emoji: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(emoji).font(.system(size: 20))
            Text(text).font(.system(size: 14))
        }
        .padding(.vertical, 2)
    }
}
