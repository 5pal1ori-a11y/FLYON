import SwiftUI
import Observation

enum AppTab: String, CaseIterable {
    case home, career, games, club, menu

    var title: String {
        switch self {
        case .home: return "홈"
        case .career: return "커리어"
        case .games: return "경기"
        case .club: return "구단"
        case .menu: return "메뉴"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .career: return "person.text.rectangle"
        case .games: return "sportscourt"
        case .club: return "shield"
        case .menu: return "square.grid.2x2"
        }
    }
}

enum MatchSpeed: String, CaseIterable {
    case fast, normal, detail
    var label: String { self == .fast ? "빠르게" : (self == .normal ? "보통" : "상세") }
    var delay: UInt64 { self == .fast ? 120_000_000 : (self == .normal ? 650_000_000 : 1_500_000_000) }
}

/// 관전 중인 경기. 엔진(Match)을 한 타석씩 진행시키고 화면은 그 상태만 그린다.
@Observable
final class LiveMatch: Identifiable {
    var match: Match
    let slot: GameSlot?          // nil이면 하부 리그 경기
    let label: String
    var prompt: MatchPrompt? = nil
    var speed: MatchSpeed = .normal
    var autoTactics = false
    var paused = false
    private var loop: Task<Void, Never>? = nil

    init(match: Match, slot: GameSlot?, label: String) {
        self.match = match
        self.slot = slot
        self.label = label
    }

    func start() {
        loop?.cancel()
        loop = Task { @MainActor [weak self] in
            while let me = self, !me.match.finished, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: me.speed.delay)
                if Task.isCancelled { return }
                if me.paused || me.prompt != nil { continue }
                me.tick()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func tick() {
        if match.finished { return }
        if !autoTactics, let p = match.prompt() {
            prompt = p
            return
        }
        match.step(nil)
    }

    func choose(_ t: Tactic) {
        prompt = nil
        match.step(t)
    }

    /// 남은 경기를 AI 판단으로 끝까지 진행
    func finishNow() {
        prompt = nil
        var guardCount = 0
        while !match.finished && guardCount < 2000 {
            guardCount += 1
            match.step(nil)
        }
    }
}

@Observable
final class GameStore {
    var save: SaveGame
    var tab: AppTab = .home
    var live: LiveMatch? = nil
    var busy = false
    var progress = ""
    var toast: String? = nil
    var showSplash = true
    var demo = false
    private var toastTask: Task<Void, Never>? = nil

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ninth-save-v1.json")
    }

    init() {
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "screenshotScreen") {
            save = SaveGame.fresh(seed: 20261204)
            demo = true
            showSplash = false
            applyDemo(screen)
            return
        }
        #endif
        if let data = try? Data(contentsOf: GameStore.fileURL), let s = try? JSONDecoder().decode(SaveGame.self, from: data) {
            save = s
        } else {
            save = SaveGame.fresh(seed: UInt64.random(in: 1...UInt64.max / 2))
        }
    }

    func persist() {
        if demo { return }
        if let data = try? JSONEncoder().encode(save) {
            try? data.write(to: GameStore.fileURL, options: .atomic)
        }
    }

    func resetAll() {
        live?.stop()
        live = nil
        save = SaveGame.fresh(seed: UInt64.random(in: 1...UInt64.max / 2))
        tab = .home
        persist()
    }

    func say(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: 편의 접근

    var world: World { save.world }
    var career: Career? { save.career }
    var user: Player? { save.user }
    var inOffseason: Bool { save.world.phase == .offseason && save.career != nil }

    var dateText: String {
        switch save.world.phase {
        case .regular: return "\(save.world.year) 시즌 · \(save.world.day + 1)일차 / \(save.world.seasonDays)"
        case .postseason: return "\(save.world.year) 포스트시즌"
        case .offseason: return "\(save.world.year) 오프시즌"
        }
    }

    /// 오늘 유저와 관련된 경기 설명
    var todayText: String {
        if let slot = save.userSlot() {
            let a = save.world.teams[slot.away]
            let h = save.world.teams[slot.home]
            return "\(a.name) vs \(h.name)"
        }
        if save.hasSubGame {
            if let u = user, !u.available { return "부상으로 결장합니다" }
            return "\(save.subLevelName) 경기"
        }
        return save.world.phase == .postseason ? "포스트시즌이 진행 중입니다" : "오늘은 경기가 없습니다"
    }

    var canWatch: Bool {
        if save.userSlot() != nil { return true }
        if save.hasSubGame, let u = user, u.available { return true }
        return false
    }

    // MARK: 진행

    func nextDay() {
        if busy || inOffseason { return }
        save.advanceDay()
        persist()
    }

    func watch() {
        if busy || inOffseason { return }
        if let slot = save.userSlot() {
            let m = save.world.prepare(slot, control: save.control, record: true)
            let label = slot.postseason ? "포스트시즌" : save.world.leagues[slot.league].name
            let l = LiveMatch(match: m, slot: slot, label: label)
            live = l
            l.start()
        } else if let m = save.prepareSubMatch(record: true) {
            let l = LiveMatch(match: m, slot: nil, label: save.subLevelName)
            live = l
            l.start()
        } else {
            save.advanceDay()
            say("오늘은 출전하지 않았습니다. " + save.lastNote)
            persist()
        }
    }

    func closeLive() {
        guard let l = live else { return }
        l.stop()
        if !l.match.finished { l.finishNow() }
        let res = l.match.result()
        if let slot = l.slot { save.finishLeagueGame(res, slot: slot) } else { save.finishSubGame(res) }
        live = nil
        persist()
    }

    /// 여러 날을 이어서 진행. 오프시즌·인생 이벤트가 생기면 멈춘다.
    func advance(days: Int) {
        if busy || inOffseason { return }
        busy = true
        Task { @MainActor in
            var n = 0
            while n < days && save.world.phase != .offseason && save.career != nil {
                save.advanceDay()
                n += 1
                progress = dateText
                if save.career?.pending != nil && days < 300 { break }
                if n % 3 == 0 { try? await Task.sleep(nanoseconds: 1_000_000) }
            }
            busy = false
            progress = ""
            persist()
        }
    }

    func resolveEvent(_ a: Bool) {
        save.resolveEvent(optionA: a)
        if let note = save.career?.weekNote, !note.isEmpty { say(note) }
        persist()
    }

    func choose(_ c: Choice) {
        save.choose(c)
        tab = .home
        persist()
    }

    func continueSeason() {
        save.choose(Choice(id: 0, kind: .stay, title: "", detail: ""))
        tab = .home
        persist()
    }

    func startCareer(card: PlayerCard, name: String, bonus: [Attr: Int]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        save.startCareer(card: card, name: trimmed.isEmpty ? "이름 없음" : String(trimmed.prefix(12)), bonus: bonus)
        tab = .home
        persist()
    }

    func drawCard() -> PlayerCard? {
        let c = save.drawCard()
        persist()
        return c
    }

    // MARK: 화면 캡처용 데모 (디버그 빌드 + 실행 인자 -screenshotScreen)

    private func applyDemo(_ screen: String) {
        if screen == "onboarding" { return }
        guard let card = save.cards.first(where: { !$0.pos.isPitcher }) ?? save.cards.first else { return }
        save.startCareer(card: card, name: "김도윤", bonus: [.contact: 2, .power: 2])
        if screen == "school" {
            for _ in 0..<14 { save.advanceDay() }
            save.career?.pending = nil
            return
        }
        // 프로 선수 상태를 바로 만든다
        if var c = save.career {
            var p = save.world.players[c.pid]
            for k in Attr.batting { p[k] = p[k] + 36 }
            p.age = 24
            p.proYears = 4
            save.world.players[c.pid] = p
            c.stage = .pro
            c.fans = 46
            c.money = 18000
            save.career = c
            save.world.sign(c.pid, to: 0, salary: 21000, years: 2)
            save.world.userActive = true
            save.world.autoLineup(0)
        }
        for _ in 0..<12 { save.advanceDay() }
        save.career?.pending = nil
        switch screen {
        case "career": tab = .career
        case "games": tab = .games
        case "club": tab = .club
        case "menu": tab = .menu
        case "match":
            watch()
            live?.speed = .fast
        default: tab = .home
        }
    }
}
