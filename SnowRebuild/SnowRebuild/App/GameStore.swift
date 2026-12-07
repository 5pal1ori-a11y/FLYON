import SwiftUI
import UIKit

enum Tool: Equatable {
    case browse
    case slope
    case lift(LiftKind)
    case building(BuildingKind)
    case demolish
    case ride

    var group: Int {
        switch self {
        case .browse: return 0
        case .slope: return 1
        case .lift: return 2
        case .building: return 3
        case .demolish: return 4
        case .ride: return 5
        }
    }
}

enum DemolishTarget: Hashable {
    case lift(Int)
    case slope(Int)
    case building(Int)
}

enum Pending {
    case slope([GridPos], SlopeQuote)
    case lift(LiftKind, LiftQuote)
    case demolish(DemolishTarget, name: String, refund: Double)
}

enum Selection: Equatable {
    case lift(Int)
    case slope(Int)
    case building(Int)
    case skier(Int)
}

enum SelAction: Hashable {
    case renovate(Int)
    case repair(Int)
    case demolish(DemolishTarget)
    case ride(Int)
}

struct SelInfo {
    var title: String
    var subtitle: String
    var lines: [String]
    var tint: Color
    var actions: [SelAction]
}

struct HUD {
    var day = 1
    var clock = "09:00"
    var hour: Double = 9
    var weather: Weather = .sunny
    var forecast: Weather = .cloudy
    var money: Double = 0
    var rating: Double = 0
    var live = 0
    var today = 0
    var mission = 0
    var ticket: Double = 6
    var snow: Double = 60
    var night = false
    var closeHour: Double = 17
}

struct Banner: Identifiable, Equatable {
    let id = UUID()
    let emoji: String
    let text: String
}

final class GameStore: ObservableObject {
    enum Screen { case menu, game }

    @Published var screen: Screen = .menu
    @Published var hud = HUD()
    @Published var tool: Tool = .browse {
        didSet {
            if oldValue != tool {
                pending = nil
                if tool != .browse { selection = nil }
                uiVersion += 1
            }
        }
    }
    @Published var pending: Pending? { didSet { uiVersion += 1 } }
    @Published var selection: Selection? {
        didSet {
            uiVersion += 1
            refreshSelection()
        }
    }
    @Published var selInfo: SelInfo?
    @Published var banner: Banner?
    @Published var toast: String?
    @Published var report: DayReport?
    @Published var speed = 1
    @Published var paused = false
    @Published var showMenu = false
    @Published var showHelp = false
    @Published var hasSave = false
    @Published var saveSummary = ""
    /// 3D 직접 타기 중이면 값이 있다
    @Published var ride: RideController?

    /// 화면(SpriteKit)이 다시 그려야 할 표시가 바뀌면 올라간다
    var uiVersion = 0
    var sim: ResortSim?
    var scene: GameScene?
    private var bannerQueue: [Banner] = []
    private var hudTimer: Double = 0
    private var toastId = 0

    init() {
        refreshSaveInfo()
        #if DEBUG
        if let demo = UserDefaults.standard.string(forKey: "screenshotScreen") {
            runDemo(demo)
        }
        #endif
    }

    // MARK: 저장

    static var saveURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snowrebuild-save.json")
    }

    static func loadSave() -> ResortSave? {
        guard let data = try? Data(contentsOf: saveURL) else { return nil }
        return try? JSONDecoder().decode(ResortSave.self, from: data)
    }

    func save() {
        guard let sim else { return }
        if let data = try? JSONEncoder().encode(sim.s) {
            try? data.write(to: GameStore.saveURL, options: .atomic)
        }
        refreshSaveInfo()
    }

    func refreshSaveInfo() {
        if let s = GameStore.loadSave() {
            hasSave = true
            saveSummary = "\(s.day)일차 · ★\(String(format: "%.1f", s.rating)) · \(won(s.money))"
        } else {
            hasSave = false
            saveSummary = ""
        }
    }

    // MARK: 게임 시작·종료

    func newGame() {
        startGame(ResortSim.newGame(seed: UInt64.random(in: 1...UInt64.max)))
        showBanner(Banner(emoji: "🏚️", text: "낡은 스키장을 인수했어요! 첫 미션부터 차근차근"))
    }

    func continueGame() {
        guard let s = GameStore.loadSave() else { return }
        startGame(s)
    }

    func startGame(_ save: ResortSave) {
        let sim = ResortSim(save: save)
        sim.onEvent = { [weak self] e in self?.handle(e) }
        self.sim = sim
        let scene = GameScene(store: self)
        self.scene = scene
        tool = .browse
        pending = nil
        selection = nil
        report = nil
        banner = nil
        bannerQueue = []
        speed = 1
        paused = false
        refreshHUD()
        screen = .game
        if save.day > seasonDays && !save.seasonOver {
            sim.s.seasonOver = true
        }
    }

    func exitToMenu() {
        save()
        showMenu = false
        screen = .menu
        scene = nil
        sim = nil
    }

    // MARK: 진행

    /// SpriteKit 화면이 매 프레임 부른다
    func frame(_ dt: Double) {
        guard let sim else { return }
        if report == nil && !showMenu && !showHelp && !paused && ride == nil {
            sim.step(dt * Double(speed))
        }
        hudTimer += dt
        if hudTimer >= 0.2 {
            hudTimer = 0
            refreshHUD()
            if selection != nil { refreshSelection() }
        }
    }

    func refreshHUD() {
        guard let sim else { return }
        var h = HUD()
        h.day = sim.s.day
        h.hour = sim.clock
        let hr = Int(sim.clock)
        let mn = Int((sim.clock - Double(hr)) * 6) * 10
        h.clock = String(format: "%02d:%02d", min(hr, 23), mn)
        h.weather = sim.s.weather
        h.forecast = sim.s.forecast
        h.money = sim.s.money
        h.rating = sim.s.rating
        h.live = sim.liveCount()
        h.today = sim.stats.guests
        h.mission = sim.s.missionIndex
        h.ticket = sim.s.ticketPrice
        h.snow = sim.s.snowDepth
        h.night = sim.nightOpen
        h.closeHour = sim.closeHour
        hud = h
    }

    func cycleSpeed() {
        if paused {
            paused = false
            return
        }
        speed = speed >= 3 ? 1 : speed + 1
    }

    func nextDay() {
        guard let sim, let r = report else { return }
        if r.day >= seasonDays && !sim.s.seasonOver {
            sim.s.seasonOver = true
        }
        sim.startDay()
        report = nil
        save()
        refreshHUD()
        if sim.s.weather == .powder {
            showBanner(Banner(emoji: "❄️", text: "파우더 데이! 손님이 몰려와요"))
        } else if sim.s.weather == .blizzard {
            showBanner(Banner(emoji: "🌪️", text: "눈보라 예보: 11~13시 리프트 정지 (곤돌라 제외)"))
        } else if sim.s.weather == .warm {
            showBanner(Banner(emoji: "🌡️", text: "포근한 날: 제설기가 없는 코스는 얼음판이 돼요"))
        }
    }

    private func handle(_ e: SimEvent) {
        switch e {
        case .banner(let emoji, let text):
            showBanner(Banner(emoji: emoji, text: text))
        case .mission(let i):
            let m = missions[i]
            showBanner(Banner(emoji: "🎯", text: "미션 완료! \(m.title) · 보상 \(won(m.reward))"))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .dayEnded(let r):
            pending = nil
            report = r
            save()
        case .fireworks:
            scene?.fireworks()
        case .yetiPhoto:
            scene?.flash()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    func showBanner(_ b: Banner) {
        if banner == nil {
            banner = b
            let id = b.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { [weak self] in
                guard let self, self.banner?.id == id else { return }
                self.banner = nil
                if !self.bannerQueue.isEmpty {
                    let next = self.bannerQueue.removeFirst()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.showBanner(next) }
                }
            }
        } else if bannerQueue.count < 4 {
            bannerQueue.append(b)
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastId += 1
        let id = toastId
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self, self.toastId == id else { return }
            self.toast = nil
        }
    }

    // MARK: 건설

    func proposeSlope(_ path: [GridPos]) {
        guard let sim else { return }
        pending = .slope(path, sim.slopeQuote(path))
    }

    func proposeLift(_ kind: LiftKind, _ a: GridPos, _ b: GridPos) {
        guard let sim else { return }
        guard a != b else { showToast("같은 칸이에요. 다른 칸을 눌러 주세요"); return }
        pending = .lift(kind, sim.liftQuote(kind, a, b))
    }

    func proposeDemolish(_ target: DemolishTarget) {
        guard let sim else { return }
        switch target {
        case .lift(let id):
            pending = .demolish(target, name: sim.liftById[id]?.name ?? "리프트", refund: sim.refund(lift: id))
        case .slope(let id):
            pending = .demolish(target, name: "\(sim.slopeById[id]?.name ?? "") 코스", refund: sim.refund(slope: id))
        case .building(let id):
            let name = sim.s.buildings.first { $0.id == id }?.kind.name ?? "건물"
            pending = .demolish(target, name: name, refund: sim.refund(building: id))
        }
    }

    func confirmPending() {
        guard let sim, let p = pending else { return }
        switch p {
        case .slope(let path, let q):
            if sim.buildSlope(path) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                scene?.puff(at: path)
                showToast("\(q.difficulty.symbol) \(q.difficulty.name) 코스 완성!")
            } else {
                showToast(q.reason ?? "지을 수 없어요")
            }
        case .lift(let kind, let q):
            if sim.buildLift(kind, q.bottom, q.top) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                scene?.puff(at: [q.bottom, q.top])
                showToast("\(kind.emoji) \(kind.name) 개통!")
            } else {
                showToast(q.reason ?? "지을 수 없어요")
            }
        case .demolish(let target, _, _):
            switch target {
            case .lift(let id): sim.demolishLift(id)
            case .slope(let id): sim.demolishSlope(id)
            case .building(let id): sim.demolishBuilding(id)
            }
            selection = nil
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
        pending = nil
        refreshHUD()
    }

    func cancelPending() {
        pending = nil
    }

    func placeBuilding(_ kind: BuildingKind, at p: GridPos) {
        guard let sim else { return }
        if let problem = sim.buildingProblem(kind, at: p) {
            showToast(problem)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        sim.placeBuilding(kind, at: p)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        scene?.puff(at: [p])
        showToast("\(kind.emoji) \(kind.name) 완공!")
        refreshHUD()
    }

    func photographYeti() {
        sim?.photographYeti()
    }

    func perform(_ a: SelAction) {
        guard let sim else { return }
        switch a {
        case .renovate(let id):
            if sim.renovate(id) {
                showToast("리모델링 완료! 속도가 빨라졌어요")
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } else {
                showToast("돈이 부족해요")
            }
        case .repair(let id):
            if sim.repair(id) {
                showToast("🔧 수리 완료!")
            } else {
                showToast("돈이 부족해요")
            }
        case .demolish(let t):
            proposeDemolish(t)
        case .ride(let id):
            startRide(id)
        }
        refreshSelection()
        refreshHUD()
    }

    // MARK: 3D 직접 타기

    func startRide(_ slopeId: Int) {
        guard let sim, let slope = sim.slopeById[slopeId], slope.path.count >= 3 else {
            showToast("이 코스는 너무 짧아서 탈 수 없어요")
            return
        }
        ride?.stop()
        pending = nil
        ride = RideController(store: self, sim: sim, slope: slope)
    }

    func retryRide() {
        guard let id = ride?.slope.id else { return }
        startRide(id)
    }

    func endRide() {
        ride?.stop()
        ride = nil
        tool = .browse
        refreshHUD()
    }

    func setTicket(_ price: Double) {
        sim?.s.ticketPrice = clamp(price, 3, 12)
        refreshHUD()
    }

    // MARK: 선택 정보

    func refreshSelection() {
        guard let sim, let sel = selection else {
            selInfo = nil
            return
        }
        switch sel {
        case .lift(let id):
            guard let l = sim.liftById[id] else { selInfo = nil; return }
            let rt = sim.liftRT[id]
            let tops = sim.slopesStarting(near: l.top)
            let perHour = Int(Double(l.kind.seats) / l.kind.interval * ResortSim.secondsPerHour)
            var lines = [
                "길이 \(Int(l.length.rounded()))칸 · 1시간에 \(perHour)명 수송",
                "줄 선 손님 \(rt?.queue.count ?? 0)명 · 하루 유지비 \(won(l.upkeep))",
                tops.isEmpty ? "⚠️ 정상에서 시작하는 코스가 없어요" : "정상 코스: " + tops.map { "\($0.difficulty.symbol)\($0.name)" }.joined(separator: " "),
            ]
            if sim.isBroken(id) { lines.insert("🔧 고장으로 멈췄어요!", at: 0) }
            if l.old { lines.insert("낡아서 느리고 자주 고장나요", at: 0) }
            var actions: [SelAction] = []
            if l.old { actions.append(.renovate(id)) }
            if sim.isBroken(id) { actions.append(.repair(id)) }
            actions.append(.demolish(.lift(id)))
            selInfo = SelInfo(title: "\(l.kind.emoji) \(l.name)", subtitle: l.kind.name + (l.old ? " · 낡음" : ""), lines: lines,
                              tint: Color(uiColor: l.kind.uiColor), actions: actions)
        case .slope(let id):
            guard let sl = sim.slopeById[id] else { selInfo = nil; return }
            let riders = sim.skiers.values.filter {
                if case .skiing(let sid, _, _) = $0.phase { return sid == id }
                return false
            }.count
            var lines = ["길이 \(sl.path.count)칸 · 지금 \(riders)명이 타는 중"]
            if !sim.s.lifts.contains(where: { $0.top.dist(sl.start) <= 1.6 }) && !sim.s.slopes.contains(where: { $0.end.dist(sl.start) <= 1.6 }) {
                lines.append("⚠️ 시작점이 리프트 정상과 이어지지 않았어요")
            }
            if sim.isIcy(id) { lines.append("🧊 얼음판! 근처(4칸)에 제설기가 필요해요") }
            switch sl.difficulty {
            case .green: lines.append("초보부터 모두 즐겨요")
            case .blue: lines.append("초보는 무서워해요")
            case .red: lines.append("상급자 이상에게 인기")
            case .black: lines.append("전문가만 좋아해요. 초보는 넘어져요")
            }
            selInfo = SelInfo(title: "\(sl.difficulty.symbol) \(sl.name)", subtitle: "\(sl.difficulty.name) 코스", lines: lines,
                              tint: sl.difficulty.color, actions: [.ride(id), .demolish(.slope(id))])
        case .building(let id):
            guard let b = sim.s.buildings.first(where: { $0.id == id }) else { selInfo = nil; return }
            selInfo = SelInfo(title: "\(b.kind.emoji) \(b.kind.name)", subtitle: b.kind.rule,
                              lines: ["하루 유지비 \(won(b.kind.upkeep))"], tint: .orange, actions: [.demolish(.building(id))])
        case .skier(let id):
            guard let sk = sim.skiers[id], sk.isOnMountain else { selInfo = nil; return }
            let mood = sk.satisfaction
            let face = mood >= 80 ? "😍" : mood >= 65 ? "😀" : mood >= 50 ? "🙂" : mood >= 35 ? "😕" : "😡"
            var lines = [
                "기분 \(face) \(Int(clamp(mood, 0, 100)))점 · \(sk.runsDone)번 탔고 \(max(0, sk.runsLeft))번 더 탈 예정",
                sk.stateText + (sk.spent > 0 ? " · 쓴 돈 \(won(sk.spent))" : ""),
            ]
            if let th = sk.thought { lines.insert("💬 \"\(th)\"", at: 0) }
            selInfo = SelInfo(title: sk.nickname, subtitle: sk.skill.skierName + (sk.isVIP ? " · ⭐ 인플루언서" : "") + " (\(sk.skill.symbol) 이하 코스 선호)",
                              lines: lines, tint: Color(uiColor: sk.isVIP ? Palette.vip : Palette.jackets[sk.jacket]), actions: [])
        }
    }

    // MARK: 화면 캡처용 데모

    #if DEBUG
    private func runDemo(_ screen: String) {
        if screen == "menu" { return }
        startGame(GameStore.demoSave())
        guard let sim else { return }
        sim.step(ResortSim.secondsPerHour * 3)
        refreshHUD()
        switch screen {
        case "build":
            tool = .lift(.chair4)
        case "slope":
            tool = .slope
            let top = sim.s.lifts.first { $0.kind == .chair4 }?.top ?? GridPos(10, 10)
            let path = ResortSim.autoPath(sim.s.terrain, from: GridPos(top.c - 1, top.r), steep: false)
            proposeSlope(path)
        case "report":
            var guardN = 0
            while !sim.dayEnded && guardN < 2000 {
                sim.step(1)
                guardN += 1
            }
        case "help":
            showHelp = true
        case "ride":
            if let sl = sim.s.slopes.first(where: { $0.difficulty >= .blue && $0.path.count > 12 }) ?? sim.s.slopes.first {
                startRide(sl.id)
            }
        case "skier":
            if let sk = sim.skiers.values.first(where: { if case .skiing = $0.phase { return true }; return false }) {
                sk.thought = "최고의 코스! 😍"
                selection = .skier(sk.id)
            }
        default:
            showBanner(Banner(emoji: "🦶", text: "예티 발자국 발견! 숲 어딘가에 있어요. 찾아서 눌러 보세요"))
        }
    }

    static func demoSave() -> ResortSave {
        let base = ResortSim.newGame(seed: 20_261_207)
        let sim = ResortSim(save: base)
        sim.s.money = 80000
        sim.s.rating = 3.8
        _ = sim.renovate(1)
        let t = sim.s.terrain
        let bt = Terrain.baseTop

        func firstOK(_ cands: [GridPos]) -> GridPos? { cands.first { t.inBounds($0) && t.kindAt($0) != .rock } }

        if let gb = firstOK([GridPos(3, bt), GridPos(4, bt), GridPos(2, bt)]),
           let gt = firstOK((1...7).map { GridPos($0, 2) }) {
            sim.buildLift(.gondola, gb, gt)
            sim.buildSlope(ResortSim.autoPath(sim.s.terrain, from: GridPos(gt.c + 1, gt.r), steep: false))
            sim.buildSlope(ResortSim.autoPath(sim.s.terrain, from: GridPos(gt.c + 1, gt.r + 1), steep: true, drift: 1))
            sim.placeBuilding(.restaurant, at: GridPos(gt.c - 1, gt.r))
        }
        if let cb = firstOK([GridPos(Terrain.cols - 4, bt), GridPos(Terrain.cols - 3, bt)]),
           let ct = firstOK((10...15).reversed().map { GridPos($0, 11) }) {
            sim.buildLift(.chair4, cb, ct)
            sim.buildSlope(ResortSim.autoPath(sim.s.terrain, from: GridPos(ct.c + 1, ct.r), steep: true))
        }
        if let cb = firstOK([GridPos(7, bt + 1), GridPos(8, bt + 1)]) {
            sim.buildLift(.carpet, cb, GridPos(cb.c, bt - 3))
            sim.buildSlope(ResortSim.autoPath(sim.s.terrain, from: GridPos(cb.c + 1, bt - 3), steep: false))
        }
        sim.placeBuilding(.lodge, at: GridPos(9, Terrain.rows - 2))
        sim.placeBuilding(.cafe, at: GridPos(11, Terrain.rows - 2))
        sim.placeBuilding(.rental, at: GridPos(13, Terrain.rows - 2))
        sim.placeBuilding(.patrol, at: GridPos(5, Terrain.rows - 2))
        sim.placeBuilding(.lights, at: GridPos(15, Terrain.rows - 2))
        for sl in sim.s.slopes where sl.difficulty >= .blue && sl.path.count > 10 {
            sim.placeBuilding(.snowpark, at: sl.path[sl.path.count / 2])
            break
        }
        for sl in sim.s.slopes {
            let mid = sl.path[sl.path.count / 3]
            for dc in [2, -2, 3, -3] where sim.buildingProblem(.snowmaker, at: GridPos(mid.c + dc, mid.r)) == nil {
                sim.placeBuilding(.snowmaker, at: GridPos(mid.c + dc, mid.r))
                break
            }
        }
        sim.s.day = 6
        sim.s.money = 23400
        sim.checkMissions()
        sim.s.money = 23400
        return sim.s
    }
    #endif
}
