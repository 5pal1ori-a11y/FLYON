import Foundation

/// 시뮬레이터 스크린샷용 화면 지정. (.github/workflows/say-screenshots.yml)
/// 실행 인자 `-screenshotScreen <이름>` 으로 원하는 화면을 예시 기록과 함께 바로 띄운다.
/// 릴리스 빌드에서는 항상 nil 이라 아무 동작도 하지 않는다.
enum DebugShot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }

    static var isActive: Bool { screen != nil }

    /// 화면 확인용 예시 기록. 파일로 저장하지 않는다.
    static func sampleData(calendar: Calendar, key: (Date) -> String) -> SaveData {
        var data = SaveData()
        guard let screen, !screen.hasPrefix("onboarding") else { return data }
        data.onboarded = true
        data.nickname = "Mina"
        data.goal = "travel"
        data.startLevel = 2
        data.dailyMinutes = 10
        data.topics = ["cafe", "travel", "friends"]
        for id in ["2-1-1", "2-1-2"] { data.completed[id] = 1 }
        let today = calendar.startOfDay(for: Date())
        for (offset, xp) in [(0, 30), (-1, 70), (-2, 50), (-3, 20)] {
            if let day = calendar.date(byAdding: .day, value: offset, to: today) { data.xpByDay[key(day)] = xp }
        }
        data.totalXP = 420
        data.studySeconds = 5400
        data.learnedWords = ["iced", "tea", "here", "please", "recommend", "cake", "large", "sugar"]
        data.reviewItems = [
            ReviewItem(en: "Can I get an iced coffee?", ko: "아이스 커피 한 잔 주시겠어요?", kind: .wrong, isWord: false, misses: 3, lastMiss: Date()),
            ReviewItem(en: "What do you recommend?", ko: "뭘 추천하세요?", kind: .pronunciation, isWord: false, misses: 2, lastMiss: Date()),
            ReviewItem(en: "For here or to go?", ko: "드시고 가세요, 가져가세요?", kind: .wrong, isWord: false, misses: 1, lastMiss: Date()),
            ReviewItem(en: "Do you have any cake?", ko: "케이크 있어요?", kind: .pronunciation, isWord: false, misses: 1, lastMiss: Date()),
        ]
        data.reviewSessions = 2
        data.lastReviewDay = key(today)
        data.savedWords = [
            SavedWord(word: "recommend", ko: "추천하다", example: "I recommend this book.", exampleKo: "이 책을 추천해요.", savedAt: Date()),
        ]
        data.talkCount = 3
        data.talkSeconds = 780
        data.talkTurns = 18
        data.corrections = [
            CorrectionRecord(id: UUID(), said: "I want one coffee ice please", better: "I'd like an iced coffee, please.", note: "'coffee ice'가 아니라 'iced coffee'라고 해요.", tag: "word_order", date: Date()),
            CorrectionRecord(id: UUID(), said: "I go to Busan yesterday", better: "I went to Busan yesterday.", note: "어제 일이라서 과거형 went를 써요.", tag: "tense", date: Date()),
            CorrectionRecord(id: UUID(), said: "She go to school", better: "She goes to school.", note: "주어가 she일 때는 goes를 써요.", tag: "tense", date: Date()),
        ]
        data.answersByKind = ["word": 12, "order": 10, "listen": 10, "blank": 8, "speak": 8]
        data.missesByKind = ["order": 4, "speak": 2]
        data.achievements = ["first_lesson": Date(), "first_talk": Date()]
        data.recent = [
            RecentRecord(id: UUID(), title: "고르고 물어보기", kind: "lesson", xp: 20, date: Date()),
            RecentRecord(id: UUID(), title: "발음 연습 5문장", kind: "pronunciation", xp: 10, date: Date()),
            RecentRecord(id: UUID(), title: "AI 회화 · 카페 주문", kind: "talk", xp: 30, date: Date().addingTimeInterval(-86400)),
        ]
        data.pronunciation = [80, 100, 75, 60, 100]
        data.reports = [ReportRecord(grammar: 62, vocabulary: 55, naturalness: 58, date: Date())]
        data.wordLevels = ["recommend": 1]
        return data
    }
}
