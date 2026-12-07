import Foundation
import CoreGraphics

// MARK: - 손님

enum WalkGoal {
    case lift(Int)
    case exit
    case base
}

enum SkierPhase {
    case walking(target: CGPoint, then: WalkGoal)
    case queue(lift: Int)
    case riding(lift: Int, t: Double, down: Bool)
    case skiing(slope: Int, seg: Int, t: Double)
    case resting(left: Double)
    case gone
}

final class Skier {
    let id: Int
    let skill: Difficulty
    let jacket: Int
    let nickname: String
    var isVIP = false
    var pos: CGPoint
    /// 진행 방향(격자 좌표 기준 라디안, y는 아래로 증가)
    var heading: Double = Double.pi / 2
    var phase: SkierPhase = .resting(left: 0)
    var satisfaction: Double = 65
    var runsLeft: Int
    var runsDone = 0
    var waited: Double = 0
    var thought: String?
    var thoughtAge: Double = 0
    var jump: Double = 0
    var fall: Double = 0
    var spent: Double = 0
    var traveled: Double = 0
    let wigglePhase: Double
    var complainedLodge = false
    var complainedQueue = false
    var suit: Double = 0
    var fearful = false

    init(id: Int, skill: Difficulty, pos: CGPoint, runs: Int) {
        self.id = id
        self.skill = skill
        self.pos = pos
        self.runsLeft = runs
        self.jacket = Int.random(in: 0..<Palette.jacketCount)
        self.nickname = Skier.makeName()
        self.wigglePhase = Double.random(in: 0..<(2 * Double.pi))
    }

    static func makeName() -> String {
        let a = ["용감한", "졸린", "신난", "수줍은", "배고픈", "씩씩한", "느긋한", "번개같은", "엉뚱한", "꼼꼼한", "행복한", "추위 타는"]
        let b = ["펭귄", "수달", "산토끼", "다람쥐", "북극여우", "부엉이", "판다", "고양이", "강아지", "너구리", "물개", "햄스터"]
        return "\(a.randomElement()!) \(b.randomElement()!)"
    }

    var isOnMountain: Bool {
        switch phase {
        case .gone, .resting: return false
        default: return true
        }
    }

    var stateText: String {
        switch phase {
        case .walking(_, let goal):
            switch goal {
            case .lift: return "리프트로 걸어가는 중"
            case .exit: return "집에 가는 중"
            case .base: return "베이스로 걸어 내려가는 중"
            }
        case .queue: return "리프트 줄 서는 중"
        case .riding(_, _, let down): return down ? "리프트 타고 내려가는 중" : "리프트 타고 올라가는 중"
        case .skiing: return fall > 0 ? "넘어짐!" : (fearful ? "벌벌 떨며 내려가는 중" : "스키 타는 중")
        case .resting: return "스키하우스에서 쉬는 중"
        case .gone: return "떠남"
        }
    }
}

// MARK: - 리프트 운행 상태

final class LiftRuntime {
    var queue: [Int] = []
    var timer: Double = 0
    var brokenUntil: Double = -1
    /// 의자 애니메이션용 누적 이동 거리(칸)
    var travel: Double = 0
}

struct Yeti {
    var pos: CGPoint
    var target: CGPoint
    var left: Double
}

enum DayEventKind {
    case yeti, vip, group, breakdown, fireworks
}

enum SimEvent {
    case banner(String, String)
    case mission(Int)
    case dayEnded(DayReport)
    case fireworks
    case yetiPhoto
}

struct DayStats {
    var guests = 0
    var departed = 0
    var satSum: Double = 0
    var tickets: Double = 0
    var shops: Double = 0
    var bonus: Double = 0
    var voices: [String: Int] = [:]
}

// MARK: - 견적

enum ExtendResult {
    case ok, uphill, rock, outside
}

struct SlopeQuote {
    var difficulty: Difficulty
    var steepness: Double
    var cost: Double
    var cleared: Int
    var connectedTop: Bool
    var connectedEnd: Bool
    var valid: Bool
    var reason: String?
}

struct LiftQuote {
    var bottom: GridPos
    var top: GridPos
    var length: Double
    var cost: Double
    var valid: Bool
    var reason: String?
}

// MARK: - 시뮬레이션

final class ResortSim {
    static let secondsPerHour = 15.0
    static let maxSkiers = 240
    static let renovateCost = 900.0
    static let repairCost = 200.0

    var s: ResortSave
    var clock: Double = 9
    var skiers: [Int: Skier] = [:]
    var liftRT: [Int: LiftRuntime] = [:]
    var yeti: Yeti?
    var dayEnded = false
    var stats = DayStats()
    var demandToday: Double = 0
    var structureVersion = 0
    var terrainVersion = 0
    var onEvent: ((SimEvent) -> Void)?

    private var nextSkierId = 1
    private var spawnAcc: Double = 0
    private var todayEvents: [(hour: Double, kind: DayEventKind)] = []
    private var missionTimer: Double = 0
    /// 오늘 보상을 받은 직접 타기 횟수 (하루 3번까지 보상)
    var ridesToday = 0
    private var snowparkTiles: Set<GridPos> = []
    private var icySlopes: Set<Int> = []

    init(save: ResortSave) {
        s = save
        rebuildIndex()
        startDay()
    }

    // MARK: 새 게임

    static func newGame(seed: UInt64) -> ResortSave {
        var t = Terrain(seed: seed)
        let bottom = GridPos(Terrain.cols / 2, Terrain.baseTop)
        var top = GridPos(bottom.c, Terrain.baseTop - 14)
        // 낡은 리프트 꼭대기는 바위가 아닌 곳으로
        for dc in [0, 1, -1, 2, -2, 3, -3] {
            let p = GridPos(bottom.c + dc, top.r)
            if t.inBounds(p) && t.kindAt(p) != .rock { top = p; break }
        }
        t.setKind(top, .snow)
        t.setKind(bottom, .base)
        let oldLift = Lift(id: 1, kind: .chair2, bottom: bottom, top: top, old: true, name: "옛날 1번 리프트")

        // 옛 코스: 가장 가파른 길로만 내려가는 위험한 코스
        let start = GridPos(min(Terrain.cols - 1, top.c + 1), top.r)
        let path = ResortSim.autoPath(t, from: start, steep: true)
        for p in path where !t.isBase(p) { t.setKind(p, .snow) }
        let (diff, _) = ResortSim.difficulty(t, path)
        let oldSlope = Slope(id: 2, path: path, difficulty: diff, name: "옛 낭떠러지", cost: 0)

        return ResortSave(
            seed: seed, terrain: t, money: 6000, day: 1, rating: 2.2, hype: 0, ticketPrice: 6,
            lifts: [oldLift], slopes: [oldSlope], buildings: [], nextId: 3, snowDepth: 60,
            weather: .sunny, forecast: .cloudy, missionIndex: 0, yetiPhotos: 0,
            bestDayGuests: 0, lastDayGuests: 0, totalGuests: 0, totalProfit: 0,
            seasonOver: false, history: []
        )
    }

    /// 아래·대각선 아래로만 내려가는 길 (steep: 가장 가파르게 / 아니면 가장 완만하게)
    static func autoPath(_ t: Terrain, from start: GridPos, steep: Bool, drift: Int = 0) -> [GridPos] {
        var path = [start]
        var cur = start
        while cur.r < Terrain.baseTop + 1 {
            var best: GridPos?
            var bestScore = -Double.infinity
            for dc in [-1, 0, 1] {
                let n = GridPos(cur.c + dc, cur.r + 1)
                guard t.inBounds(n), t.kindAt(n) != .rock else { continue }
                let st = t.steepness(cur, n)
                guard st >= 0.15 else { continue }
                var score = steep ? st : -st
                if drift != 0 && dc == drift { score += 0.6 }
                if score > bestScore { bestScore = score; best = n }
            }
            guard let next = best else { break }
            path.append(next)
            cur = next
        }
        return path
    }

    static func difficulty(_ t: Terrain, _ path: [GridPos]) -> (Difficulty, Double) {
        var st: [Double] = []
        if path.count >= 2 {
            for i in 0..<(path.count - 1) where !t.isBase(path[i + 1]) || !t.isBase(path[i]) {
                st.append(t.steepness(path[i], path[i + 1]))
            }
        }
        guard !st.isEmpty else { return (.green, 0) }
        st.sort()
        let v = st[Int(Double(st.count - 1) * 0.85)]
        return (Difficulty.from(steepness: v), v)
    }

    // MARK: 색인

    private(set) var liftById: [Int: Lift] = [:]
    private(set) var slopeById: [Int: Slope] = [:]

    private func rebuildIndex() {
        liftById = Dictionary(uniqueKeysWithValues: s.lifts.map { ($0.id, $0) })
        slopeById = Dictionary(uniqueKeysWithValues: s.slopes.map { ($0.id, $0) })
        for l in s.lifts where liftRT[l.id] == nil { liftRT[l.id] = LiftRuntime() }
        for id in liftRT.keys where liftById[id] == nil { liftRT[id] = nil }
        snowparkTiles = Set(s.buildings.filter { $0.kind == .snowpark }.map { $0.pos })
        updateIce()
        structureVersion += 1
    }

    private func updateIce() {
        let makers = s.buildings.filter { $0.kind == .snowmaker }.map { $0.pos }
        icySlopes = []
        guard s.snowDepth < 25 || s.weather == .warm else { return }
        for sl in s.slopes {
            let covered = sl.path.contains { p in makers.contains { $0.dist(p) <= 4 } }
            if !covered { icySlopes.insert(sl.id) }
        }
    }

    func isIcy(_ slopeId: Int) -> Bool { icySlopes.contains(slopeId) }

    func has(_ k: BuildingKind) -> Bool { s.buildings.contains { $0.kind == k } }

    var nightOpen: Bool { has(.lights) }
    var closeHour: Double { nightOpen ? 21 : 17 }

    func slopesStarting(near p: GridPos) -> [Slope] {
        s.slopes.filter { $0.start.dist(p) <= 1.6 }
    }

    func liftsBottom(near p: GridPos) -> [Lift] {
        s.lifts.filter { $0.bottom.dist(p) <= 1.6 }
    }

    func suitability(_ d: Difficulty, _ skill: Difficulty) -> Double {
        if d > skill { return -1 }
        switch skill.rawValue - d.rawValue {
        case 0: return 3
        case 1: return 2
        default: return 1
        }
    }

    /// 리프트 정상에서 이 손님이 탈 만한 코스의 최고 적합도 (코스가 없으면 -2)
    func bestTopSuit(_ lift: Lift, _ skill: Difficulty) -> Double {
        let options = slopesStarting(near: lift.top)
        if options.isEmpty { return -2 }
        return options.map { suitability($0.difficulty, skill) }.max() ?? -2
    }

    func isStopped(_ lift: Lift) -> Bool {
        if let rt = liftRT[lift.id], rt.brokenUntil > clock { return true }
        if s.weather == .blizzard && clock >= 11 && clock < 13 && lift.kind != .gondola && lift.kind != .carpet {
            return true
        }
        return false
    }

    func isBroken(_ id: Int) -> Bool { (liftRT[id]?.brokenUntil ?? -1) > clock }

    // MARK: 하루 시작·끝

    func startDay() {
        clock = 9
        ridesToday = 0
        dayEnded = false
        stats = DayStats()
        spawnAcc = 0
        yeti = nil
        skiers.removeAll()
        for rt in liftRT.values {
            rt.queue.removeAll()
            rt.brokenUntil = -1
            rt.timer = 0
        }
        updateIce()
        demandToday = computeDemand()
        todayEvents = []
        if s.day == 2 || Double.random(in: 0..<1) < 0.3 {
            todayEvents.append((hour: Double.random(in: 10...14.5), kind: DayEventKind.yeti))
        }
        if s.day >= 3 && Double.random(in: 0..<1) < 0.25 {
            todayEvents.append((hour: Double.random(in: 10...12.5), kind: DayEventKind.vip))
        }
        if s.day >= 2 && Double.random(in: 0..<1) < 0.22 {
            todayEvents.append((hour: Double.random(in: 9.8...11.5), kind: DayEventKind.group))
        }
        let anyOld = s.lifts.contains { $0.old }
        if !s.lifts.isEmpty && Double.random(in: 0..<1) < (anyOld ? 0.55 : 0.18) {
            todayEvents.append((hour: Double.random(in: 10...15), kind: DayEventKind.breakdown))
        }
        if nightOpen && s.day % 3 == 0 {
            todayEvents.append((hour: 19.5, kind: DayEventKind.fireworks))
        }
        todayEvents.sort { $0.hour < $1.hour }
        structureVersion += 1
    }

    func computeDemand() -> Double {
        let ratingMult = 0.35 + 0.33 * s.rating
        let priceMult = exp(-(s.ticketPrice - 6) * 0.17)
        let kinds = Set(s.slopes.map { $0.difficulty }).count
        let varietyMult = 0.55 + 0.2 * Double(kinds)
        let growth = 1 + Double(min(s.day, seasonDays) - 1) * 0.025
        let liftFactor = s.lifts.isEmpty ? 0.3 : 1.0
        return 45 * ratingMult * priceMult * varietyMult * s.weather.demand * (1 + s.hype) * growth * liftFactor
    }

    /// 예상 손님 수 (요금 화면용)
    func previewDemand(price: Double) -> Int {
        let old = s.ticketPrice
        s.ticketPrice = price
        let d = computeDemand()
        s.ticketPrice = old
        return Int(d.rounded())
    }

    private func endDay() {
        dayEnded = true
        for sk in skiers.values {
            if case .gone = sk.phase { continue }
            depart(sk)
        }
        skiers.removeAll()
        for rt in liftRT.values { rt.queue.removeAll() }
        yeti = nil

        var upkeep = 40.0
        for l in s.lifts { upkeep += l.upkeep }
        for b in s.buildings {
            upkeep += b.kind.upkeep * ((b.kind == .snowmaker && s.weather == .warm) ? 2 : 1)
        }
        s.money -= upkeep

        let avg = stats.departed > 0 ? stats.satSum / Double(stats.departed) : 50
        let before = s.rating
        if stats.departed > 0 {
            let target = 1 + 4 * clamp((avg - 35) / 55, 0, 1)
            s.rating = clamp(s.rating * 0.6 + target * 0.4, 1, 5)
        }
        let voices = stats.voices.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key) ×\($0.value)" }

        var depth = s.snowDepth + s.weather.snowDelta
        let makers = s.buildings.filter { $0.kind == .snowmaker }.count
        if !s.weather.isSnowing { depth += min(4, Double(makers)) }
        s.snowDepth = clamp(depth, 5, 160)
        s.hype *= 0.5
        s.lastDayGuests = stats.guests
        s.bestDayGuests = max(s.bestDayGuests, stats.guests)
        s.totalGuests += stats.guests

        let tomorrow = s.forecast
        let report = DayReport(
            day: s.day, weather: s.weather, guests: stats.guests, tickets: stats.tickets, shops: stats.shops,
            bonus: stats.bonus, upkeep: upkeep, avgSatisfaction: avg, ratingBefore: before, ratingAfter: s.rating,
            voices: Array(voices), tomorrow: tomorrow, snowDepth: s.snowDepth
        )
        s.totalProfit += report.profit
        s.history.append(report)
        if s.history.count > 60 { s.history.removeFirst(s.history.count - 60) }

        s.day += 1
        s.weather = tomorrow
        s.forecast = ResortSim.rollWeather(after: tomorrow)
        checkMissions()
        onEvent?(.dayEnded(report))
    }

    static func rollWeather(after w: Weather) -> Weather {
        if (w == .snowy && Double.random(in: 0..<1) < 0.5) || (w == .blizzard && Double.random(in: 0..<1) < 0.6) {
            return .powder
        }
        let table: [(Weather, Double)] = [(.sunny, 28), (.cloudy, 22), (.snowy, 18), (.blizzard, 6), (.warm, 12), (.cold, 14)]
        var roll = Double.random(in: 0..<100)
        for (k, wgt) in table {
            if roll < wgt { return k }
            roll -= wgt
        }
        return .sunny
    }

    // MARK: 진행

    func step(_ dt: Double) {
        guard !dayEnded else { return }
        var remaining = dt
        while remaining > 0 && !dayEnded {
            let h = min(0.05, remaining)
            remaining -= h
            tick(h)
        }
    }

    private func tick(_ dt: Double) {
        clock += dt / ResortSim.secondsPerHour

        while let first = todayEvents.first, clock >= first.hour {
            todayEvents.removeFirst()
            fire(first.kind)
        }

        let arrivalsEnd = closeHour - 1.5
        if clock < arrivalsEnd {
            let perSec = demandToday / ((arrivalsEnd - 9) * ResortSim.secondsPerHour)
            spawnAcc += perSec * dt
            while spawnAcc >= 1 {
                spawnAcc -= 1
                spawnGuest()
            }
        }

        let open = clock < closeHour
        for lift in s.lifts { updateLift(lift, dt, open: open) }

        var goneIds: [Int] = []
        for sk in skiers.values {
            update(sk, dt)
            if case .gone = sk.phase { goneIds.append(sk.id) }
        }
        for id in goneIds { skiers[id] = nil }

        if var y = yeti {
            y.left -= dt
            if y.left <= 0 {
                yeti = nil
            } else {
                let d = distance(y.pos, y.target)
                if d < 0.1 {
                    y.target = CGPoint(x: clamp(Double(y.pos.x) + Double.random(in: -2...2), 1, Double(Terrain.cols - 1)),
                                       y: clamp(Double(y.pos.y) + Double.random(in: -2...2), 2, Double(Terrain.baseTop - 2)))
                } else {
                    let step = min(d, 0.5 * dt)
                    y.pos = lerpPoint(y.pos, y.target, step / d)
                }
                yeti = y
            }
        }

        missionTimer += dt
        if missionTimer >= 1 {
            missionTimer = 0
            checkMissions()
        }

        if clock >= closeHour && (skiers.isEmpty || clock >= closeHour + 1.5) {
            endDay()
        }
    }

    private func fire(_ kind: DayEventKind) {
        switch kind {
        case .yeti:
            var spots: [GridPos] = []
            for r in 3..<(Terrain.baseTop - 3) {
                for c in 1..<(Terrain.cols - 1) where s.terrain.kindAt(GridPos(c, r)) == .forest {
                    spots.append(GridPos(c, r))
                }
            }
            let p = spots.randomElement() ?? GridPos(Int.random(in: 2..<(Terrain.cols - 2)), Int.random(in: 4..<18))
            yeti = Yeti(pos: p.center, target: p.center, left: 32)
            onEvent?(.banner("🦶", "예티 발자국 발견! 숲 어딘가에 있어요. 찾아서 눌러 보세요"))
        case .vip:
            let best = s.slopes.map { $0.difficulty }.max() ?? .red
            if let sk = spawnGuest(skill: best) {
                sk.isVIP = true
                sk.runsLeft = 4
                onEvent?(.banner("⭐", "인플루언서 방문! \(best.skierName)예요. 만족시키면 대박"))
            }
        case .group:
            for _ in 0..<20 { spawnGuest(skill: .green) }
            onEvent?(.banner("🚌", "단체 강습생 20명 도착! 초급 코스가 필요해요"))
        case .breakdown:
            let olds = s.lifts.filter { $0.old && $0.kind != .carpet }
            let pool = olds.isEmpty ? s.lifts.filter { $0.kind != .carpet } : olds
            guard let l = pool.randomElement(), let rt = liftRT[l.id] else { return }
            rt.brokenUntil = clock + 2
            onEvent?(.banner("🔧", "\(l.name) 고장! 리프트를 눌러 수리하세요"))
        case .fireworks:
            for sk in skiers.values where sk.isOnMountain {
                sk.satisfaction += 4
                if Double.random(in: 0..<1) < 0.3 { say(sk, "불꽃놀이 최고 🎆") }
            }
            onEvent?(.fireworks)
            onEvent?(.banner("🎆", "야간 불꽃놀이! 손님들이 환호해요"))
        }
    }

    // MARK: 손님 행동

    @discardableResult
    func spawnGuest(skill: Difficulty? = nil) -> Skier? {
        guard skiers.count < ResortSim.maxSkiers else { return nil }
        let sk: Difficulty
        if let skill {
            sk = skill
        } else {
            let roll = Double.random(in: 0..<1)
            sk = roll < 0.4 ? .green : roll < 0.75 ? .blue : roll < 0.95 ? .red : .black
        }
        let pos = CGPoint(x: Double.random(in: 1.5..<Double(Terrain.cols) - 1.5), y: Double(Terrain.rows) - 0.3)
        let skier = Skier(id: nextSkierId, skill: sk, pos: pos, runs: Int.random(in: 2...6))
        nextSkierId += 1
        skiers[skier.id] = skier
        stats.guests += 1
        stats.tickets += s.ticketPrice
        s.money += s.ticketPrice
        if s.ticketPrice >= 10 { skier.satisfaction -= 6 }
        if has(.rental) && Double.random(in: 0..<1) < 0.35 {
            earn(skier, 2)
        }
        decideAtBase(skier)
        return skier
    }

    private func earn(_ sk: Skier, _ amount: Double) {
        sk.spent += amount
        stats.shops += amount
        s.money += amount
    }

    func say(_ sk: Skier, _ text: String, voice: Bool = false) {
        sk.thought = text
        sk.thoughtAge = 0
        if voice { stats.voices[text, default: 0] += 1 }
    }

    private func update(_ sk: Skier, _ dt: Double) {
        if sk.thought != nil {
            sk.thoughtAge += dt
            if sk.thoughtAge > 4 { sk.thought = nil }
        }
        if sk.jump > 0 { sk.jump -= dt }
        if sk.fall > 0 {
            sk.fall -= dt
            return
        }
        switch sk.phase {
        case .walking(let target, let goal):
            let onBase = s.terrain.nearBase(Terrain.tile(at: sk.pos))
            let speed = onBase ? 1.3 : 0.6
            let d = distance(sk.pos, target)
            if d <= speed * dt {
                sk.pos = target
                arrive(sk, goal)
            } else {
                let nx = Double(target.x - sk.pos.x) / d, ny = Double(target.y - sk.pos.y) / d
                sk.pos = CGPoint(x: Double(sk.pos.x) + nx * speed * dt, y: Double(sk.pos.y) + ny * speed * dt)
                sk.heading = atan2(ny, nx)
            }

        case .queue:
            sk.waited += dt
            if sk.waited > 20 {
                sk.satisfaction -= dt * 0.3
                if !sk.complainedQueue {
                    sk.complainedQueue = true
                    say(sk, "줄이 너무 길어요 😩", voice: true)
                }
            }

        case .riding(let id, let t0, let down):
            guard let lift = liftById[id] else { rescue(sk); return }
            var t = t0
            if !isStopped(lift) {
                t += lift.effectiveSpeed * dt / max(1, lift.length)
            } else if Double.random(in: 0..<1) < dt * 0.05 {
                say(sk, "리프트가 멈췄어요 🥶", voice: true)
                sk.satisfaction -= 2
            }
            if t >= 1 {
                if down {
                    sk.pos = lift.bottom.center
                    afterArrive(sk, at: lift.bottom, from: nil)
                } else {
                    atTop(sk, lift)
                }
            } else {
                sk.pos = ridePos(lift, t: t, down: down)
                let a = lift.bottom.center, b = lift.top.center
                sk.heading = down ? atan2(Double(a.y - b.y), Double(a.x - b.x)) : atan2(Double(b.y - a.y), Double(b.x - a.x))
                sk.phase = .riding(lift: id, t: t, down: down)
            }

        case .skiing(let id, let seg0, let t0):
            guard let slope = slopeById[id] else { rescue(sk); return }
            skiStep(sk, slope, seg0, t0, dt)

        case .resting(let left):
            if left - dt <= 0 {
                decideAtBase(sk)
            } else {
                sk.phase = .resting(left: left - dt)
            }

        case .gone:
            break
        }
    }

    private func skiStep(_ sk: Skier, _ slope: Slope, _ seg0: Int, _ t0: Double, _ dt: Double) {
        let path = slope.path
        var seg = seg0
        var t = t0
        let base: [Double] = [1.3, 1.8, 2.3, 2.8]
        var speed = base[sk.skill.rawValue] * (sk.fearful ? 0.5 : 1)
        if isIcy(slope.id) { speed *= 1.15 }
        var move = speed * dt
        while move > 0 && seg < path.count - 1 {
            let a = path[seg].center, b = path[seg + 1].center
            let len = distance(a, b)
            let need = (1 - t) * len
            if move >= need {
                move -= need
                seg += 1
                t = 0
                enteredTile(sk, path[seg])
                if sk.fall > 0 { break }
            } else {
                t += move / len
                move = 0
            }
        }
        if seg >= path.count - 1 {
            finishRun(sk, slope)
            return
        }
        let a = path[seg].center, b = path[seg + 1].center
        let len = max(0.001, distance(a, b))
        let dx = Double(b.x - a.x) / len, dy = Double(b.y - a.y) / len
        sk.traveled += speed * dt
        let amps: [Double] = [0.3, 0.27, 0.22, 0.17]
        let amp = sk.fearful ? 0.1 : amps[sk.skill.rawValue]
        let freq = 2.0 + Double(sk.skill.rawValue) * 0.6
        let w = sin(sk.wigglePhase + sk.traveled * freq)
        let p = lerpPoint(a, b, t)
        sk.pos = CGPoint(x: Double(p.x) - dy * w * amp, y: Double(p.y) + dx * w * amp)
        sk.heading = atan2(dy, dx) + cos(sk.wigglePhase + sk.traveled * freq) * 0.7
        sk.phase = .skiing(slope: slope.id, seg: seg, t: t)
    }

    private func enteredTile(_ sk: Skier, _ p: GridPos) {
        if snowparkTiles.contains(p) && sk.skill >= .blue && !sk.fearful {
            sk.jump = 0.9
            sk.satisfaction += 3
            if Double.random(in: 0..<1) < 0.35 { say(sk, ["와우! 🤸", "날았다! 🚀", "720도! 🌀"].randomElement()!) }
        }
        if sk.fearful && Double.random(in: 0..<1) < 0.12 {
            sk.fall = 1.6
            sk.satisfaction -= 5
            if has(.patrol) {
                say(sk, "패트롤 덕분에 괜찮아요 ⛑️")
            } else {
                sk.satisfaction -= 5
                say(sk, "넘어졌는데 패트롤이 없어요 🚑", voice: true)
            }
        }
    }

    private func finishRun(_ sk: Skier, _ slope: Slope) {
        sk.runsDone += 1
        sk.runsLeft -= 1
        let suit = sk.suit
        if suit >= 3 {
            sk.satisfaction += 8
            if Double.random(in: 0..<1) < 0.15 { say(sk, ["최고의 코스! 😍", "한 번 더! 🙌", "경치 좋다 🏔️"].randomElement()!) }
        } else if suit >= 2 {
            sk.satisfaction += 5
        } else if suit >= 1 {
            sk.satisfaction += 1
            if sk.skill >= .red && Double.random(in: 0..<1) < 0.5 { say(sk, "너무 쉬워요 🥱", voice: true) }
        } else {
            sk.satisfaction -= 6
        }
        if s.weather == .powder {
            sk.satisfaction += 5
            if Double.random(in: 0..<1) < 0.3 { say(sk, "파우더 최고! ❄️") }
        }
        if isIcy(slope.id) {
            sk.satisfaction -= 6
            if Double.random(in: 0..<1) < 0.6 { say(sk, "얼음판이에요 🧊", voice: true) }
        }
        sk.fearful = false
        sk.pos = slope.end.center
        afterArrive(sk, at: slope.end, from: slope.id)
    }

    private func atTop(_ sk: Skier, _ lift: Lift) {
        sk.pos = lift.top.center
        if lift.old && Double.random(in: 0..<1) < 0.25 {
            say(sk, "리프트가 덜컹거려요 😰", voice: true)
            sk.satisfaction -= 3
        }
        if s.buildings.contains(where: { $0.kind == .restaurant && $0.pos.dist(lift.top) <= 3.5 }) && Double.random(in: 0..<1) < 0.25 {
            earn(sk, 2.5)
            sk.satisfaction += 4
            if Double.random(in: 0..<1) < 0.4 { say(sk, "전망 맛집이네요 🍲") }
        }
        let options = slopesStarting(near: lift.top)
        guard let pick = chooseSlope(sk, options) else {
            say(sk, "내려갈 코스가 없어요 😟", voice: true)
            sk.satisfaction -= 15
            sk.runsLeft -= 1
            sk.phase = .riding(lift: lift.id, t: 0, down: true)
            return
        }
        if suitability(pick.difficulty, sk.skill) < 0 {
            say(sk, "너무 어려워요 😱", voice: true)
            sk.satisfaction -= 8
            if Double.random(in: 0..<1) < 0.4 {
                sk.runsLeft -= 1
                sk.phase = .riding(lift: lift.id, t: 0, down: true)
                return
            }
        }
        startSkiing(sk, pick)
    }

    private func chooseSlope(_ sk: Skier, _ options: [Slope]) -> Slope? {
        var best: Slope?
        var bestScore = -Double.infinity
        for o in options {
            var score = suitability(o.difficulty, sk.skill) + Double.random(in: 0..<0.9)
            if isIcy(o.id) { score -= 0.4 }
            if snowparkTiles.contains(where: { o.path.contains($0) }) && sk.skill >= .blue { score += 0.5 }
            if score > bestScore { bestScore = score; best = o }
        }
        return best
    }

    private func startSkiing(_ sk: Skier, _ slope: Slope) {
        sk.suit = suitability(slope.difficulty, sk.skill)
        sk.fearful = sk.suit < 0
        sk.pos = slope.start.center
        sk.phase = .skiing(slope: slope.id, seg: 0, t: 0)
    }

    private func afterArrive(_ sk: Skier, at p: GridPos, from slopeId: Int?) {
        if s.terrain.nearBase(p) {
            arriveBase(sk)
            return
        }
        let closing = clock >= closeHour - 0.25
        var bestSlope: Slope?
        var bestSlopeScore = -Double.infinity
        for o in slopesStarting(near: p) where o.id != slopeId {
            let score = suitability(o.difficulty, sk.skill) + Double.random(in: 0..<0.8)
            if score > bestSlopeScore { bestSlopeScore = score; bestSlope = o }
        }
        var bestLift: Lift?
        var bestLiftScore = -Double.infinity
        if sk.runsLeft > 0 && !closing {
            for l in liftsBottom(near: p) {
                let q = Double(liftRT[l.id]?.queue.count ?? 0)
                let score = bestTopSuit(l, sk.skill) - q * 0.05 + Double.random(in: 0..<0.8)
                if score > bestLiftScore { bestLiftScore = score; bestLift = l }
            }
        }
        if let l = bestLift, bestLiftScore > max(bestSlopeScore, 0) {
            sk.phase = .walking(target: queueSpot(l, index: liftRT[l.id]?.queue.count ?? 0), then: .lift(l.id))
        } else if let o = bestSlope, bestSlopeScore > -0.5 || bestLift == nil {
            if suitability(o.difficulty, sk.skill) < 0 {
                say(sk, "너무 어려워요 😱", voice: true)
                sk.satisfaction -= 6
            }
            startSkiing(sk, o)
        } else if let l = bestLift {
            sk.phase = .walking(target: queueSpot(l, index: liftRT[l.id]?.queue.count ?? 0), then: .lift(l.id))
        } else {
            say(sk, "길이 끊겼어요 🥾", voice: true)
            sk.satisfaction -= 10
            sk.phase = .walking(target: CGPoint(x: Double(sk.pos.x), y: Double(Terrain.baseTop) + 0.6), then: .base)
        }
    }

    private func arriveBase(_ sk: Skier) {
        if !has(.lodge) && !sk.complainedLodge && sk.runsDone > 0 {
            sk.complainedLodge = true
            sk.satisfaction -= 6
            say(sk, "쉴 곳이 없어요 🥶", voice: true)
        }
        if has(.cafe) && sk.runsDone > 0 && Double.random(in: 0..<1) < 0.35 {
            earn(sk, 0.8)
            sk.satisfaction += s.weather == .cold ? 6 : 3
            if Double.random(in: 0..<1) < 0.3 { say(sk, "핫초코 최고 ☕️") }
        }
        if let lodge = s.buildings.filter({ $0.kind == .lodge }).randomElement(), sk.runsDone > 0, sk.runsLeft > 0,
           Double.random(in: 0..<1) < 0.3 {
            sk.pos = lodge.pos.center
            sk.satisfaction += 2
            sk.phase = .resting(left: Double.random(in: 3...7))
            return
        }
        decideAtBase(sk)
    }

    private func decideAtBase(_ sk: Skier) {
        if sk.runsLeft <= 0 || clock >= closeHour - 0.25 {
            goExit(sk)
            return
        }
        let candidates = s.lifts.filter { s.terrain.nearBase($0.bottom) }
        guard !candidates.isEmpty else {
            say(sk, "탈 리프트가 없어요 😑", voice: true)
            sk.satisfaction -= 20
            sk.runsLeft = 0
            goExit(sk)
            return
        }
        var best = candidates[0]
        var bestScore = -Double.infinity
        for l in candidates {
            let q = Double(liftRT[l.id]?.queue.count ?? 0)
            let d = distance(sk.pos, l.bottom.center)
            var score = bestTopSuit(l, sk.skill) * 2 - q * 0.08 - d * 0.05 + Double.random(in: 0..<1.2)
            if isBroken(l.id) { score -= 3 }
            if score > bestScore { bestScore = score; best = l }
        }
        sk.phase = .walking(target: queueSpot(best, index: liftRT[best.id]?.queue.count ?? 0), then: .lift(best.id))
    }

    private func goExit(_ sk: Skier) {
        let x = clamp(Double(sk.pos.x) + Double.random(in: -2...2), 0.5, Double(Terrain.cols) - 0.5)
        if s.terrain.nearBase(Terrain.tile(at: sk.pos)) {
            sk.phase = .walking(target: CGPoint(x: x, y: Double(Terrain.rows) + 0.8), then: .exit)
        } else {
            sk.phase = .walking(target: CGPoint(x: Double(sk.pos.x), y: Double(Terrain.baseTop) + 0.6), then: .base)
        }
    }

    private func arrive(_ sk: Skier, _ goal: WalkGoal) {
        switch goal {
        case .lift(let id):
            if let rt = liftRT[id], liftById[id] != nil, clock < closeHour {
                rt.queue.append(sk.id)
                sk.waited = 0
                sk.complainedQueue = false
                sk.phase = .queue(lift: id)
            } else if s.terrain.nearBase(Terrain.tile(at: sk.pos)) {
                decideAtBase(sk)
            } else {
                goExit(sk)
            }
        case .exit:
            depart(sk)
        case .base:
            arriveBase(sk)
        }
    }

    private func depart(_ sk: Skier) {
        stats.departed += 1
        stats.satSum += clamp(sk.satisfaction, 0, 100)
        if sk.isVIP {
            if sk.satisfaction >= 75 {
                s.rating = min(5, s.rating + 0.15)
                s.hype += 0.4
                onEvent?(.banner("⭐", "인플루언서 극찬! \"여기 진짜 최고\" 평점 상승"))
            } else {
                s.rating = max(1, s.rating - 0.1)
                onEvent?(.banner("💢", "인플루언서 혹평... 평점 하락"))
            }
        }
        sk.phase = .gone
    }

    private func rescue(_ sk: Skier) {
        if s.terrain.nearBase(Terrain.tile(at: sk.pos)) {
            decideAtBase(sk)
        } else {
            sk.phase = .walking(target: CGPoint(x: Double(sk.pos.x), y: Double(Terrain.baseTop) + 0.6), then: .base)
        }
    }

    // MARK: 리프트 운행

    func liftDir(_ lift: Lift) -> (dx: Double, dy: Double) {
        let a = lift.bottom.center, b = lift.top.center
        let len = max(0.001, distance(a, b))
        return (Double(b.x - a.x) / len, Double(b.y - a.y) / len)
    }

    func ridePos(_ lift: Lift, t: Double, down: Bool) -> CGPoint {
        let a = lift.bottom.center, b = lift.top.center
        let d = liftDir(lift)
        let off = down ? -0.18 : 0.18
        let p = down ? lerpPoint(b, a, t) : lerpPoint(a, b, t)
        return CGPoint(x: Double(p.x) - d.dy * off, y: Double(p.y) + d.dx * off)
    }

    func queueSpot(_ lift: Lift, index i: Int) -> CGPoint {
        let a = lift.bottom.center
        let d = liftDir(lift)
        let back = 0.55 + 0.3 * Double(i % 12)
        let side = 0.32 * Double(i / 12) * ((i / 12) % 2 == 0 ? 1 : -1)
        return CGPoint(x: Double(a.x) - d.dx * back - d.dy * side, y: Double(a.y) - d.dy * back + d.dx * side)
    }

    private func updateLift(_ lift: Lift, _ dt: Double, open: Bool) {
        guard let rt = liftRT[lift.id] else { return }
        let stopped = isStopped(lift)
        if !stopped { rt.travel += lift.effectiveSpeed * dt }
        if !open {
            let ids = rt.queue
            rt.queue.removeAll()
            for id in ids { if let sk = skiers[id] { goExit(sk) } }
            return
        }
        if stopped { return }
        rt.timer += dt
        if rt.timer >= lift.kind.interval {
            rt.timer -= lift.kind.interval
            let n = min(lift.kind.seats, rt.queue.count)
            if n > 0 {
                for _ in 0..<n {
                    let id = rt.queue.removeFirst()
                    if let sk = skiers[id] {
                        sk.phase = .riding(lift: lift.id, t: 0, down: false)
                        sk.pos = ridePos(lift, t: 0, down: false)
                    }
                }
            }
        }
        for (i, id) in rt.queue.enumerated() {
            guard let sk = skiers[id] else { continue }
            let target = queueSpot(lift, index: i)
            let d = distance(sk.pos, target)
            if d > 0.02 {
                sk.pos = lerpPoint(sk.pos, target, min(1, dt * 4))
            }
            let dir = liftDir(lift)
            sk.heading = atan2(dir.dy, dir.dx)
        }
    }

    // MARK: 건설

    func canExtend(from a: GridPos, to b: GridPos) -> ExtendResult {
        guard s.terrain.inBounds(b) else { return .outside }
        if s.terrain.kindAt(b) == .rock { return .rock }
        if s.terrain.h(a) - s.terrain.h(b) < 0.15 { return .uphill }
        return .ok
    }

    func slopeQuote(_ path: [GridPos]) -> SlopeQuote {
        let (diff, st) = ResortSim.difficulty(s.terrain, path)
        let cleared = path.filter { s.terrain.kindAt($0) == .forest }.count
        let cost = Double(path.count) * 25 + Double(cleared) * 20
        let start = path.first ?? GridPos(0, 0), end = path.last ?? GridPos(0, 0)
        let connectedTop = s.lifts.contains { $0.top.dist(start) <= 1.6 } || s.slopes.contains { $0.end.dist(start) <= 1.6 }
        let connectedEnd = s.terrain.nearBase(end) || s.lifts.contains { $0.bottom.dist(end) <= 1.6 }
            || s.slopes.contains { $0.start.dist(end) <= 1.6 }
        var reason: String?
        if path.count < 4 { reason = "코스가 너무 짧아요 (4칸 이상)" }
        else if cost > s.money { reason = "돈이 부족해요" }
        return SlopeQuote(difficulty: diff, steepness: st, cost: cost, cleared: cleared, connectedTop: connectedTop,
                          connectedEnd: connectedEnd, valid: reason == nil, reason: reason)
    }

    @discardableResult
    func buildSlope(_ path: [GridPos]) -> Bool {
        let q = slopeQuote(path)
        guard q.valid else { return false }
        s.money -= q.cost
        var cleared = false
        for p in path where s.terrain.kindAt(p) == .forest {
            s.terrain.setKind(p, .snow)
            cleared = true
        }
        if cleared { terrainVersion += 1 }
        let names = ["은하수", "자작나무", "독수리", "여우길", "별빛", "눈꽃", "하늘다람쥐", "곰돌이", "번개", "설원", "무지개", "펭귄",
                     "늑대", "솔바람", "눈사람", "오로라", "썰매개", "산양", "고드름", "달빛"]
        let used = Set(s.slopes.map { $0.name })
        let name = names.first { !used.contains($0) } ?? "\(s.slopes.count + 1)번"
        s.slopes.append(Slope(id: s.nextId, path: path, difficulty: q.difficulty, name: name, cost: q.cost))
        s.nextId += 1
        rebuildIndex()
        return true
    }

    func liftQuote(_ kind: LiftKind, _ a: GridPos, _ b: GridPos) -> LiftQuote {
        let t = s.terrain
        let (bottom, top) = t.h(a) <= t.h(b) ? (a, b) : (b, a)
        let len = bottom.dist(top)
        let cost = kind.cost(length: len)
        var reason: String?
        if t.kindAt(bottom) == .rock || t.kindAt(top) == .rock { reason = "바위 위에는 정류장을 지을 수 없어요" }
        else if t.h(top) - t.h(bottom) < 0.5 { reason = "높이 차이가 거의 없어요" }
        else if len < kind.minLength { reason = "너무 짧아요" }
        else if len > kind.maxLength { reason = "\(kind.name)는 최대 \(Int(kind.maxLength))칸이에요 (지금 \(Int(len.rounded()))칸)" }
        else if s.lifts.contains(where: { $0.bottom == bottom || $0.top == top || $0.bottom == top || $0.top == bottom }) {
            reason = "다른 리프트 정류장과 겹쳐요"
        } else if s.buildings.contains(where: { $0.pos == bottom || $0.pos == top }) {
            reason = "건물과 겹쳐요"
        } else if cost > s.money { reason = "돈이 부족해요" }
        return LiftQuote(bottom: bottom, top: top, length: len, cost: cost, valid: reason == nil, reason: reason)
    }

    @discardableResult
    func buildLift(_ kind: LiftKind, _ a: GridPos, _ b: GridPos) -> Bool {
        let q = liftQuote(kind, a, b)
        guard q.valid else { return false }
        s.money -= q.cost
        var cleared = false
        for p in [q.bottom, q.top] where s.terrain.kindAt(p) == .forest {
            s.terrain.setKind(p, .snow)
            cleared = true
        }
        if cleared { terrainVersion += 1 }
        let n = s.lifts.filter { $0.kind == kind }.count + 1
        s.lifts.append(Lift(id: s.nextId, kind: kind, bottom: q.bottom, top: q.top, old: false, name: "\(kind.name) \(n)호"))
        s.nextId += 1
        rebuildIndex()
        return true
    }

    func buildingProblem(_ kind: BuildingKind, at p: GridPos) -> String? {
        let t = s.terrain
        guard t.inBounds(p) else { return "지도 밖이에요" }
        if t.kindAt(p) == .rock { return "바위 위에는 지을 수 없어요" }
        if s.buildings.contains(where: { $0.pos == p }) { return "이미 건물이 있어요" }
        if s.lifts.contains(where: { $0.bottom == p || $0.top == p }) { return "리프트 정류장 자리예요" }
        let onSlope = s.slopes.first { $0.path.contains(p) }
        switch kind {
        case .lodge, .rental, .cafe:
            if !t.isBase(p) { return "\(kind.name)은(는) 베이스(맨 아래 회색 구역)에 지어요" }
        case .restaurant:
            if p.r >= 12 { return "전망 레스토랑은 산 위쪽(위에서 12줄 안)에 지어요" }
            if onSlope != nil { return "코스 위에는 지을 수 없어요" }
        case .snowpark:
            guard let sl = onSlope else { return "점프대는 코스 위에 지어요" }
            if sl.difficulty < .blue { return "점프대는 중급(■) 이상 코스에만 지어요" }
        case .snowmaker, .patrol, .lights:
            if onSlope != nil { return "코스 위에는 지을 수 없어요. 코스 옆에 지어 주세요" }
        }
        if kind.cost > s.money { return "돈이 부족해요" }
        return nil
    }

    @discardableResult
    func placeBuilding(_ kind: BuildingKind, at p: GridPos) -> Bool {
        guard buildingProblem(kind, at: p) == nil else { return false }
        s.money -= kind.cost
        if s.terrain.kindAt(p) == .forest {
            s.terrain.setKind(p, .snow)
            terrainVersion += 1
        }
        s.buildings.append(Building(id: s.nextId, kind: kind, pos: p))
        s.nextId += 1
        rebuildIndex()
        return true
    }

    func liftValue(_ l: Lift) -> Double { l.kind.cost(length: l.length) }

    func refund(lift id: Int) -> Double { ((liftById[id].map { liftValue($0) } ?? 0) * 0.3).rounded() }
    func refund(slope id: Int) -> Double { ((slopeById[id]?.cost ?? 0) * 0.3).rounded() }
    func refund(building id: Int) -> Double {
        ((s.buildings.first { $0.id == id }?.kind.cost ?? 0) * 0.3).rounded()
    }

    func demolishLift(_ id: Int) {
        s.money += refund(lift: id)
        s.lifts.removeAll { $0.id == id }
        if let rt = liftRT[id] { rt.queue.removeAll() }
        rebuildIndex()
        for sk in skiers.values where involves(sk, lift: id, slope: nil) { rescue(sk) }
    }

    func demolishSlope(_ id: Int) {
        s.money += refund(slope: id)
        s.slopes.removeAll { $0.id == id }
        rebuildIndex()
        for sk in skiers.values where involves(sk, lift: nil, slope: id) { rescue(sk) }
    }

    func demolishBuilding(_ id: Int) {
        s.money += refund(building: id)
        s.buildings.removeAll { $0.id == id }
        rebuildIndex()
        for sk in skiers.values {
            if case .resting = sk.phase, !has(.lodge) { decideAtBase(sk) }
        }
    }

    private func involves(_ sk: Skier, lift: Int?, slope: Int?) -> Bool {
        switch sk.phase {
        case .queue(let l): return l == lift
        case .riding(let l, _, _): return l == lift
        case .walking(_, let goal):
            if case .lift(let l) = goal { return l == lift }
            return false
        case .skiing(let sl, _, _): return sl == slope
        default: return false
        }
    }

    func renovate(_ id: Int) -> Bool {
        guard let i = s.lifts.firstIndex(where: { $0.id == id }), s.lifts[i].old, s.money >= ResortSim.renovateCost else { return false }
        s.money -= ResortSim.renovateCost
        s.lifts[i].old = false
        s.lifts[i].name = s.lifts[i].name.replacingOccurrences(of: "옛날 ", with: "새 ")
        rebuildIndex()
        return true
    }

    func repair(_ id: Int) -> Bool {
        guard isBroken(id), s.money >= ResortSim.repairCost, let rt = liftRT[id] else { return false }
        s.money -= ResortSim.repairCost
        rt.brokenUntil = -1
        return true
    }

    func photographYeti() {
        guard yeti != nil else { return }
        yeti = nil
        s.yetiPhotos += 1
        s.money += 500
        stats.bonus += 500
        s.hype += 0.3
        onEvent?(.yetiPhoto)
        onEvent?(.banner("📸", "예티 특종! 상금 500만, 소문이 나서 손님이 늘어요"))
        checkMissions()
    }

    // MARK: 미션

    func missionDone(_ i: Int) -> Bool {
        let guests = max(s.lastDayGuests, stats.guests)
        switch i {
        case 0: return !s.lifts.contains { $0.old }
        case 1: return s.slopes.contains { $0.difficulty == .green && s.terrain.nearBase($0.end) }
        case 2: return has(.lodge)
        case 3: return guests >= 60
        case 4: return s.lifts.contains { $0.kind == .chair4 || $0.kind == .gondola }
        case 5: return Set(s.slopes.map { $0.difficulty }).count == 4
        case 6: return has(.snowpark)
        case 7: return s.yetiPhotos >= 1
        case 8: return nightOpen
        case 9: return s.rating >= 4.0
        case 10: return guests >= 200
        case 11: return s.rating >= 4.6
        default: return false
        }
    }

    func checkMissions() {
        while s.missionIndex < missions.count && missionDone(s.missionIndex) {
            let m = missions[s.missionIndex]
            s.money += m.reward
            stats.bonus += m.reward
            onEvent?(.mission(s.missionIndex))
            s.missionIndex += 1
        }
    }

    // MARK: 찾기

    func skier(near p: CGPoint, radius: Double = 0.6) -> Skier? {
        var best: Skier?
        var bestD = radius
        for sk in skiers.values {
            if case .resting = sk.phase { continue }
            if case .gone = sk.phase { continue }
            let d = distance(sk.pos, p)
            if d < bestD { bestD = d; best = sk }
        }
        return best
    }

    func lift(near p: CGPoint) -> Lift? {
        var best: Lift?
        var bestD = 0.55
        for l in s.lifts {
            let d = distanceToSegment(p, l.bottom.center, l.top.center)
            if d < bestD { bestD = d; best = l }
        }
        return best
    }

    func building(at p: GridPos) -> Building? { s.buildings.first { $0.pos == p } }

    func slope(at p: GridPos) -> Slope? { s.slopes.last { $0.path.contains(p) } }

    func liveCount() -> Int { skiers.values.filter { $0.isOnMountain }.count }
}
