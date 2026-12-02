import Foundation
import SwiftUI

// 앱 상태와 저장. 모든 학습 기록은 기기 안 파일(Application Support/say.json)에만 저장한다.
// 계정·서버 저장이 없다. (개인정보를 수집하지 않는 구조)

enum ReviewKind: String, Codable {
    case wrong          // 문제를 틀린 표현
    case pronunciation  // 발음 연습이 더 필요한 문장
}

struct ReviewItem: Codable, Identifiable {
    var en: String
    var ko: String
    var kind: ReviewKind
    var isWord: Bool
    var misses: Int
    var lastMiss: Date

    var id: String { kind.rawValue + "|" + en }
}

struct SavedWord: Codable, Identifiable {
    var word: String
    var ko: String
    var example: String
    var exampleKo: String
    var savedAt: Date

    var id: String { word.lowercased() }
}

struct CorrectionRecord: Codable, Identifiable {
    var id: UUID
    var said: String
    var better: String
    var note: String
    var tag: String
    var date: Date
}

/// 최근 학습 기록 한 건
struct RecentRecord: Codable, Identifiable {
    var id: UUID
    var title: String
    var kind: String   // lesson | review | talk | pronunciation | drill
    var xp: Int
    var date: Date
}

/// 회화 분석 점수 기록
struct ReportRecord: Codable {
    var grammar: Int
    var vocabulary: Int
    var naturalness: Int
    var date: Date
}

struct SaveData: Codable {
    var onboarded = false
    var nickname = ""
    var goal = ""
    var startLevel = 1
    var dailyMinutes = 10
    var topics: [String] = []

    var completed: [String: Int] = [:]       // 레슨 id → 완료 횟수
    var xpByDay: [String: Int] = [:]         // "yyyy-MM-dd" → XP
    var totalXP = 0
    var studySeconds = 0
    var goalBonusDay = ""                    // 일일 목표 보너스를 받은 날
    var learnedWords: [String] = []

    var reviewItems: [ReviewItem] = []
    var reviewSessions = 0
    var lastReviewDay = ""
    var savedWords: [SavedWord] = []

    var talkCount = 0
    var talkSeconds = 0
    var talkTurns = 0
    var corrections: [CorrectionRecord] = []

    var answersByKind: [String: Int] = [:]   // 유형별 푼 문제 수
    var missesByKind: [String: Int] = [:]    // 유형별 틀린 문제 수

    var achievements: [String: Date] = [:]
    var reminderOn = false
    var reminderHour = 19
    var reminderMinute = 0

    // 아래는 나중에 추가한 항목. 이전 버전의 저장 파일도 읽을 수 있게 모두 옵셔널로 둔다.
    var avatar: Int?
    var wordLevels: [String: Int]?      // 저장한 단어의 복습 단계: 0 새 단어, 1 익히는 중, 2 외움
    var pronunciation: [Int]?           // 최근 발음 연습 점수 (0...100)
    var recent: [RecentRecord]?
    var reports: [ReportRecord]?
    var streakReminderOn: Bool?
    var accountID: String?              // 로그인한 계정 (토큰은 키체인에 둔다)
    var syncedAt: Date?
}

struct Achievement: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let current: Int
    let target: Int
    let earned: Date?

    var progress: Double { min(1, Double(current) / Double(max(1, target))) }
}

struct League {
    let name: String
    let minXP: Int
    let icon: String

    static let all: [League] = [
        League(name: "Bronze", minXP: 0, icon: "shield.fill"),
        League(name: "Silver", minXP: 150, icon: "shield.lefthalf.filled"),
        League(name: "Gold", minXP: 400, icon: "star.circle.fill"),
        League(name: "Platinum", minXP: 800, icon: "rosette"),
        League(name: "Diamond", minXP: 1500, icon: "diamond.fill"),
    ]
}

enum XP {
    static let lesson = 20
    static let talk = 30
    static let review = 10
    static let dailyGoal = 50
}

final class AppStore: ObservableObject {
    @Published var data: SaveData
    /// 계정·동기화 관련 안내 (로그인 만료 등). 프로필 화면에 보여 준다.
    @Published var accountNotice = ""
    private var syncTask: Task<Void, Never>?
    private static let tokenKey = "say.token"

    private let fileURL: URL
    private let calendar = Calendar.current

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("say.json")
        if DebugShot.isActive {
            data = DebugShot.sampleData(calendar: Calendar.current) { AppStore.dayFormatter.string(from: $0) }
        } else if let raw = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(SaveData.self, from: raw) {
            data = decoded
        } else {
            data = SaveData()
        }
    }

    func save() {
        if DebugShot.isActive { return }
        if let raw = try? JSONEncoder().encode(data) {
            try? raw.write(to: fileURL, options: .atomic)
        }
        scheduleSync()
    }

    /// 이 기기의 기록을 모두 지운다. 로그인도 풀린다. (서버 기록은 '계정 삭제'로 지운다)
    func resetAll() {
        syncTask?.cancel()
        Keychain.set(nil, for: AppStore.tokenKey)
        data = SaveData()
        save()
    }

    // MARK: - 계정 · 동기화

    var isLoggedIn: Bool {
        if DebugShot.isActive { return false }
        return data.accountID != nil && Keychain.get(AppStore.tokenKey) != nil
    }

    private var token: String? { Keychain.get(AppStore.tokenKey) }

    /// 서버에 올리는 백업. 회화에서 말한 문장(교정 기록)은 올리지 않는다.
    private var backupBlob: String {
        var copy = data
        copy.corrections = []
        guard let raw = try? JSONEncoder().encode(copy) else { return "" }
        return String(data: raw, encoding: .utf8) ?? ""
    }

    /// Apple 로 로그인한 뒤 서버 계정과 연결한다. 실패하면 안내 문구를 돌려준다.
    @MainActor
    func signIn(identityToken: String) async -> String? {
        do {
            let login = try await AccountAPI.login(identityToken: identityToken, nickname: data.nickname, avatar: data.avatar ?? 0)
            Keychain.set(login.token, for: AppStore.tokenKey)
            // 서버에 더 많이 진행한 기록이 있으면 그 기록을 가져온다. (다른 기기에서 하던 기록)
            if let blob = login.blob, let raw = blob.data(using: .utf8),
               var remote = try? JSONDecoder().decode(SaveData.self, from: raw), remote.totalXP > data.totalXP {
                remote.corrections = data.corrections
                remote.onboarded = true
                data = remote
            }
            data.accountID = login.user_id
            accountNotice = ""
            save()
            _ = await syncNow()
            return nil
        } catch let error as AccountError {
            return error.message
        } catch {
            return AccountError.server.message
        }
    }

    @MainActor
    @discardableResult
    func syncNow() async -> Bool {
        guard isLoggedIn, let token else { return false }
        do {
            try await AccountAPI.sync(token: token, blob: backupBlob, totalXP: data.totalXP, weeklyXP: weeklyXP, nickname: data.nickname, avatar: data.avatar ?? 0)
            data.syncedAt = Date()
            if let raw = try? JSONEncoder().encode(data) { try? raw.write(to: fileURL, options: .atomic) }
            return true
        } catch let error as AccountError {
            if case .unauthorized = error { expireLogin() }
            if case .nickname = error { accountNotice = error.message }
            return false
        } catch {
            return false
        }
    }

    /// 기록이 바뀌면 잠시 뒤에 한 번만 서버에 올린다.
    private func scheduleSync() {
        guard isLoggedIn else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if Task.isCancelled { return }
            _ = await self?.syncNow()
        }
    }

    @MainActor
    func leagueBoard() async throws -> LeagueBoard {
        guard let token else { throw AccountError.unauthorized }
        do {
            return try await AccountAPI.league(token: token)
        } catch let error as AccountError {
            if case .unauthorized = error { expireLogin() }
            throw error
        }
    }

    func reportUser(_ userID: String) async {
        guard let token else { return }
        try? await AccountAPI.report(token: token, userID: userID)
    }

    @MainActor
    private func expireLogin() {
        Keychain.set(nil, for: AppStore.tokenKey)
        data.accountID = nil
        accountNotice = AccountError.unauthorized.message
        if let raw = try? JSONEncoder().encode(data) { try? raw.write(to: fileURL, options: .atomic) }
    }

    /// 로그아웃. 이 기기의 기록은 그대로 두고, 마지막으로 한 번 서버에 올린다.
    @MainActor
    func signOut() async {
        syncTask?.cancel()
        _ = await syncNow()
        Keychain.set(nil, for: AppStore.tokenKey)
        data.accountID = nil
        data.syncedAt = nil
        save()
    }

    /// 계정 삭제. 서버의 계정·백업·리그 기록을 모두 지운다. 이 기기의 기록은 남는다.
    @MainActor
    func deleteAccount() async -> Bool {
        guard let token else { return false }
        syncTask?.cancel()
        do {
            try await AccountAPI.delete(token: token)
        } catch let error as AccountError {
            if case .unauthorized = error {} else { return false }
        } catch {
            return false
        }
        Keychain.set(nil, for: AppStore.tokenKey)
        data.accountID = nil
        data.syncedAt = nil
        save()
        return true
    }

    // MARK: - 날짜

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func key(_ date: Date) -> String { AppStore.dayFormatter.string(from: date) }
    var todayKey: String { key(Date()) }

    /// 이번 주 월요일부터 일요일까지
    var weekDates: [Date] {
        var cal = calendar
        cal.firstWeekday = 2
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today)
        let offset = (weekday + 5) % 7
        guard let monday = cal.date(byAdding: .day, value: -offset, to: today) else { return [today] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }

    // MARK: - XP · 목표 · 연속 학습

    var xpToday: Int { data.xpByDay[todayKey] ?? 0 }

    var goalXP: Int {
        switch data.dailyMinutes {
        case ..<8: return 30
        case ..<13: return 50
        case ..<18: return 80
        default: return 120
        }
    }

    var goalProgress: Double { min(1, Double(xpToday) / Double(goalXP)) }
    var goalReached: Bool { xpToday >= goalXP }

    var weeklyXP: Int { weekDates.reduce(0) { $0 + (data.xpByDay[key($1)] ?? 0) } }

    func xp(on date: Date) -> Int { data.xpByDay[key(date)] ?? 0 }

    var streak: Int {
        var count = 0
        var day = calendar.startOfDay(for: Date())
        // 오늘 아직 안 했으면 어제까지의 기록을 센다.
        if xp(on: day) == 0 {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        while xp(on: day) > 0 {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    var studiedToday: Bool { xpToday > 0 }

    /// XP 를 더한다. 오늘 목표를 처음 넘기면 보너스를 주고 true 를 돌려준다.
    @discardableResult
    func addXP(_ amount: Int) -> Bool {
        let before = xpToday
        data.xpByDay[todayKey] = before + amount
        data.totalXP += amount
        var bonus = false
        if before < goalXP, before + amount >= goalXP, data.goalBonusDay != todayKey {
            data.goalBonusDay = todayKey
            data.xpByDay[todayKey] = before + amount + XP.dailyGoal
            data.totalXP += XP.dailyGoal
            bonus = true
        }
        checkAchievements()
        save()
        refreshStreakReminder()
        return bonus
    }

    // MARK: - 주간 목표 · 최근 기록 · 달력

    /// 주간 목표: 하루 목표를 일주일에 5번 채우는 양
    var weeklyGoalXP: Int { goalXP * 5 }
    var weeklyGoalProgress: Double { min(1, Double(weeklyXP) / Double(max(1, weeklyGoalXP))) }

    var recent: [RecentRecord] { data.recent ?? [] }

    func addRecent(title: String, kind: String, xp: Int) {
        var list = data.recent ?? []
        list.insert(RecentRecord(id: UUID(), title: title, kind: kind, xp: xp, date: Date()), at: 0)
        data.recent = Array(list.prefix(20))
        save()
    }

    var talkedToday: Bool {
        recent.contains { $0.kind == "talk" && key($0.date) == todayKey }
    }

    /// 그 달에 학습한 날 수와 모은 XP
    func monthStats(_ month: Date) -> (days: Int, xp: Int) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        let prefix = f.string(from: month)
        var days = 0
        var xp = 0
        for (day, value) in data.xpByDay where day.hasPrefix(prefix) && value > 0 {
            days += 1
            xp += value
        }
        return (days, xp)
    }

    func refreshStreakReminder() {
        if data.streakReminderOn == true {
            Reminder.scheduleStreak(studiedToday: studiedToday, streak: streak)
        }
    }

    // MARK: - 프로필

    static let avatarColors: [Color] = [
        Color(hex: 0x2457F5), Color(hex: 0x27B77A), Color(hex: 0xFFB547),
        Color(hex: 0xE5484D), Color(hex: 0x7C5CFC), Color(hex: 0x191B23),
    ]

    var avatarColor: Color {
        let index = data.avatar ?? 0
        return AppStore.avatarColors[min(max(0, index), AppStore.avatarColors.count - 1)]
    }

    // MARK: - 단어 복습 단계 · 발음 · 회화 분석

    func wordLevel(_ word: SavedWord) -> Int { data.wordLevels?[word.id] ?? 0 }

    func setWordLevel(_ word: SavedWord, _ level: Int) {
        var levels = data.wordLevels ?? [:]
        levels[word.id] = min(2, max(0, level))
        data.wordLevels = levels
        save()
    }

    func recordPronunciation(_ score: Int) {
        var list = data.pronunciation ?? []
        list.insert(score, at: 0)
        data.pronunciation = Array(list.prefix(30))
        save()
    }

    func recordReport(_ report: TutorReport) {
        var list = data.reports ?? []
        list.insert(ReportRecord(grammar: report.grammar, vocabulary: report.vocabulary, naturalness: report.naturalness, date: Date()), at: 0)
        data.reports = Array(list.prefix(20))
        save()
    }

    struct Skill: Identifiable {
        let id: String
        let name: String
        let score: Int?      // nil 이면 아직 기록이 부족하다
        let basis: String
    }

    /// 영역별 수준. 각각 어떤 기록으로 계산했는지 함께 보여 준다.
    var skills: [Skill] {
        let reports = data.reports ?? []
        func average(_ values: [Int]) -> Int? {
            values.isEmpty ? nil : values.reduce(0, +) / values.count
        }
        let pronunciation = data.pronunciation ?? []
        var solved = 0
        var missed = 0
        for (kind, total) in data.answersByKind {
            solved += total
            missed += data.missesByKind[kind] ?? 0
        }
        let totalWords = max(1, Course.shared.allWords.count)
        return [
            Skill(id: "grammar", name: "문법", score: average(reports.map { $0.grammar }), basis: "AI 회화 분석 \(reports.count)회"),
            Skill(id: "natural", name: "자연스러움", score: average(reports.map { $0.naturalness }), basis: "AI 회화 분석 \(reports.count)회"),
            Skill(id: "pron", name: "발음", score: average(pronunciation), basis: "발음 연습 \(pronunciation.count)문장"),
            Skill(id: "vocab", name: "어휘", score: data.learnedWords.isEmpty ? nil : min(100, data.learnedWords.count * 100 / totalWords), basis: "배운 단어 \(data.learnedWords.count)/\(totalWords)개"),
            Skill(id: "quiz", name: "문제 정답률", score: solved >= 5 ? (solved - missed) * 100 / solved : nil, basis: "푼 문제 \(solved)개"),
        ]
    }

    /// 회화 교정에서 유형별로 몇 번 틀렸는지 (많은 순)
    var grammarStats: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for record in data.corrections { counts[record.tag, default: 0] += 1 }
        return counts
            .map { (name: AppStore.tagNames[$0.key] ?? "그 밖의 표현", count: $0.value) }
            .sorted { $0.count > $1.count }
    }

    var league: League {
        League.all.last { weeklyXP >= $0.minXP } ?? League.all[0]
    }

    var nextLeague: League? {
        League.all.first { $0.minXP > weeklyXP }
    }

    // MARK: - 학습 경로

    func isCompleted(_ lesson: Lesson) -> Bool { (data.completed[lesson.id] ?? 0) > 0 }

    /// 앞 레슨을 끝냈거나, 시작 레벨 이하 레벨의 첫 레슨이면 열려 있다.
    func isUnlocked(_ lesson: Lesson) -> Bool {
        let course = Course.shared
        guard let index = course.position(of: lesson.id) else { return false }
        if index == 0 { return true }
        let previous = course.allLessons[index - 1]
        if isCompleted(previous) { return true }
        if lesson.level <= data.startLevel, previous.level != lesson.level { return true }
        return false
    }

    /// 다음에 할 레슨: 시작 레벨부터 아직 끝내지 않은 첫 레슨
    var nextLesson: Lesson? {
        let lessons = Course.shared.allLessons
        if let found = lessons.first(where: { $0.level >= data.startLevel && !isCompleted($0) && isUnlocked($0) }) {
            return found
        }
        return lessons.first { !isCompleted($0) && isUnlocked($0) }
    }

    var currentLevel: Int { nextLesson?.level ?? Course.shared.levels.last?.id ?? 1 }

    var completedLessonCount: Int { data.completed.values.filter { $0 > 0 }.count }

    func progress(of chapter: Chapter) -> (done: Int, total: Int) {
        (chapter.lessons.filter { isCompleted($0) }.count, chapter.lessons.count)
    }

    func progress(of level: CourseLevel) -> Double {
        let lessons = level.lessons
        guard !lessons.isEmpty else { return 0 }
        return Double(lessons.filter { isCompleted($0) }.count) / Double(lessons.count)
    }

    /// 레슨 완료 처리. 일일 목표 보너스를 받았으면 true.
    func completeLesson(_ lesson: Lesson, seconds: Int) -> Bool {
        data.completed[lesson.id, default: 0] += 1
        data.studySeconds += seconds
        for word in lesson.words where !data.learnedWords.contains(word.en.lowercased()) {
            data.learnedWords.append(word.en.lowercased())
        }
        return addXP(lesson.kind == .mission ? XP.talk : XP.lesson)
    }

    // MARK: - 복습 기록

    func recordAnswer(kind: ExerciseKind, correct: Bool) {
        data.answersByKind[kind.rawValue, default: 0] += 1
        if !correct { data.missesByKind[kind.rawValue, default: 0] += 1 }
    }

    func recordMiss(_ phrase: Phrase, kind: ReviewKind, isWord: Bool) {
        if let i = data.reviewItems.firstIndex(where: { $0.en == phrase.en && $0.kind == kind }) {
            data.reviewItems[i].misses += 1
            data.reviewItems[i].lastMiss = Date()
        } else {
            data.reviewItems.append(ReviewItem(en: phrase.en, ko: phrase.ko, kind: kind, isWord: isWord, misses: 1, lastMiss: Date()))
        }
        save()
    }

    /// 복습에서 맞히면 약점 점수를 낮추고, 0이 되면 목록에서 뺀다.
    func recordReviewHit(_ phrase: Phrase) {
        for i in data.reviewItems.indices.reversed() where data.reviewItems[i].en == phrase.en {
            data.reviewItems[i].misses -= 1
            if data.reviewItems[i].misses <= 0 { data.reviewItems.remove(at: i) }
        }
        save()
    }

    /// 우선순위: 많이 틀렸고 최근에 틀린 것부터
    var prioritizedReview: [ReviewItem] {
        let now = Date()
        return data.reviewItems.sorted { a, b in
            score(a, now: now) > score(b, now: now)
        }
    }

    private func score(_ item: ReviewItem, now: Date) -> Double {
        let days = now.timeIntervalSince(item.lastMiss) / 86400
        return Double(item.misses) * 2 + max(0, 3 - days)
    }

    func finishReview(seconds: Int) -> Bool {
        data.reviewSessions += 1
        data.lastReviewDay = todayKey
        data.studySeconds += seconds
        return addXP(XP.review)
    }

    // MARK: - 단어장

    func isSaved(_ word: String) -> Bool {
        data.savedWords.contains { $0.id == word.lowercased() }
    }

    func saveWord(_ word: SavedWord) {
        guard !isSaved(word.word) else { return }
        data.savedWords.insert(word, at: 0)
        save()
    }

    func removeWord(_ word: SavedWord) {
        data.savedWords.removeAll { $0.id == word.id }
        save()
    }

    // MARK: - AI 회화 기록

    /// 회화 종료 기록. XP 를 받았는지와 목표 보너스 여부를 돌려준다.
    func finishTalk(turns: Int, seconds: Int, corrections: [CorrectionRecord], missionLesson: Lesson?) -> (xp: Int, bonus: Bool) {
        data.talkTurns += turns
        data.talkSeconds += seconds
        data.corrections.insert(contentsOf: corrections, at: 0)
        if data.corrections.count > 60 { data.corrections = Array(data.corrections.prefix(60)) }
        // 3번 이상 주고받아야 회화 1회로 인정한다.
        guard turns >= 3 else {
            save()
            return (0, false)
        }
        data.talkCount += 1
        if let missionLesson {
            let bonus = completeLesson(missionLesson, seconds: seconds)
            return (XP.talk, bonus)
        }
        data.studySeconds += seconds
        let bonus = addXP(XP.talk)
        return (XP.talk, bonus)
    }

    // MARK: - 업적

    var achievements: [Achievement] {
        let firstLevelDone = Course.shared.levels.contains { level in
            !level.lessons.isEmpty && level.lessons.allSatisfy { isCompleted($0) }
        }
        let defs: [(String, String, String, String, Int, Int)] = [
            ("first_lesson", "첫 걸음", "첫 레슨 완료", "figure.walk", completedLessonCount, 1),
            ("first_talk", "첫 대화", "AI 회화 1회 완료", "bubble.left.and.bubble.right.fill", data.talkCount, 1),
            ("streak_7", "일주일의 습관", "7일 연속 학습", "flame.fill", max(streak, data.achievements["streak_7"] != nil ? 7 : 0), 7),
            ("words_100", "단어 수집가", "단어 100개 학습", "character.book.closed.fill", data.learnedWords.count, 100),
            ("level_1", "레벨 클리어", "레벨 하나를 모두 완료", "flag.checkered", firstLevelDone ? 1 : 0, 1),
            ("talk_100", "수다쟁이", "AI 회화 100분 달성", "waveform", data.talkSeconds / 60, 100),
        ]
        return defs.map { def in
            Achievement(id: def.0, title: def.1, detail: def.2, icon: def.3, current: min(def.4, def.5), target: def.5, earned: data.achievements[def.0])
        }
    }

    private func checkAchievements() {
        for item in achievements where item.earned == nil && item.current >= item.target {
            data.achievements[item.id] = Date()
        }
    }

    // MARK: - 개인화 분석 (기기 안의 기록만으로 계산)

    struct Insight: Identifiable {
        let id: String
        let icon: String
        let text: String
    }

    private static let tagNames: [String: String] = [
        "article": "관사(a, an, the)",
        "tense": "시제",
        "preposition": "전치사",
        "word_choice": "단어 선택",
        "word_order": "어순",
        "plural": "단수·복수",
    ]

    private static let kindNames: [String: String] = [
        "word": "단어 뜻",
        "order": "문장 만들기",
        "listen": "듣기",
        "blank": "빈칸 채우기",
        "speak": "발음",
        "meaning": "문장 이해",
        "translate": "영어로 쓰기",
        "answer": "직접 답하기",
        "fix": "문장 고치기",
    ]

    var insights: [Insight] {
        var result: [Insight] = []

        // 회화 교정에서 반복되는 실수
        var tagCount: [String: Int] = [:]
        for record in data.corrections.prefix(30) { tagCount[record.tag, default: 0] += 1 }
        if let top = tagCount.filter({ $0.key != "other" && $0.value >= 2 }).max(by: { $0.value < $1.value }),
           let name = AppStore.tagNames[top.key] {
            result.append(Insight(id: "tag", icon: "text.badge.checkmark", text: "최근 회화에서 \(name) 실수가 \(top.value)번 있었어요."))
        }

        // 문제 유형별 정답률
        var worst: (String, Double)? = nil
        var best: (String, Double)? = nil
        for (kind, total) in data.answersByKind where total >= 5 {
            let rate = 1 - Double(data.missesByKind[kind] ?? 0) / Double(total)
            if worst == nil || rate < worst!.1 { worst = (kind, rate) }
            if best == nil || rate > best!.1 { best = (kind, rate) }
        }
        if let worst, worst.1 < 0.8, let name = AppStore.kindNames[worst.0] {
            result.append(Insight(id: "weak", icon: "exclamationmark.circle", text: "\(name) 문제의 정답률이 \(Int(worst.1 * 100))%예요. 복습에서 먼저 다뤄요."))
        }
        if let best, best.1 >= 0.9, best.0 != worst?.0, let name = AppStore.kindNames[best.0] {
            result.append(Insight(id: "strong", icon: "hand.thumbsup", text: "\(name) 문제는 정답률 \(Int(best.1 * 100))%로 잘하고 있어요."))
        }

        let pronunciation = data.reviewItems.filter { $0.kind == .pronunciation }.count
        if pronunciation >= 2 {
            result.append(Insight(id: "pron", icon: "mic", text: "발음 연습이 더 필요한 문장이 \(pronunciation)개 있어요."))
        }
        return result
    }

    var studyMinutes: Int { data.studySeconds / 60 }
}

// 화면 전환: 레슨·복습·회화는 전체 화면으로 띄운다.
enum Session: Identifiable {
    case lesson(Lesson)
    case review([ReviewItem])
    case talk(Scenario, mission: Lesson?)
    case drill([CorrectionRecord])
    case pronunciation
    case flashcards
    case practice

    var id: String {
        switch self {
        case .practice: return "practice"
        case .drill: return "drill"
        case .pronunciation: return "pronunciation"
        case .flashcards: return "flashcards"
        case .lesson(let lesson): return "lesson-" + lesson.id
        case .review: return "review"
        case .talk(let scenario, _): return "talk-" + scenario.id
        }
    }
}

final class Router: ObservableObject {
    @Published var session: Session?
    @Published var tab: Int = 0

    // 다음에 시작할 AI 회화의 설정 (자유 회화 주제, 역할 바꾸기)
    var talkTopic = ""
    var talkSwap = false

    func startTalk(_ scenario: Scenario, topic: String = "", swap: Bool = false, mission: Lesson? = nil) {
        talkTopic = topic
        talkSwap = swap
        session = .talk(scenario, mission: mission)
    }

    func start(_ lesson: Lesson) {
        if lesson.kind == .mission {
            startTalk(Scenario.find(lesson.scenarioID), mission: lesson)
        } else {
            session = .lesson(lesson)
        }
    }
}
