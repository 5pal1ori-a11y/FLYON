import Foundation

// 학습 콘텐츠 모델. Resources/course.txt 를 읽어 레벨 > 챕터 > 레슨 구조로 만든다.

struct Phrase: Hashable, Codable {
    let en: String
    let ko: String
}

enum LessonKind {
    case normal    // 표현·단어 학습
    case bonus     // 챕터 복습 챌린지
    case mission   // AI 대화 미션
}

struct Lesson: Identifiable, Hashable {
    let id: String
    let title: String
    let kind: LessonKind
    let level: Int
    let chapterID: String
    let chapterTitle: String
    let phrases: [Phrase]
    let words: [Phrase]
    let scenarioID: String?
    var goal: String = ""

    static func == (lhs: Lesson, rhs: Lesson) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var kindLabel: String {
        switch kind {
        case .normal: return "표현 학습"
        case .bonus: return "보너스 복습"
        case .mission: return "AI 대화 미션"
        }
    }
}

struct Chapter: Identifiable {
    let id: String
    let title: String
    let level: Int
    let lessons: [Lesson]
}

struct CourseLevel: Identifiable {
    let id: Int
    let name: String
    let nameKo: String
    let chapters: [Chapter]

    var lessons: [Lesson] { chapters.flatMap { $0.lessons } }
}

final class Course {
    static let shared = Course()

    let levels: [CourseLevel]
    let allLessons: [Lesson]
    let allPhrases: [Phrase]
    let allWords: [Phrase]
    private let lessonIndex: [String: Int]

    private init() {
        var text = ""
        if let url = Bundle.main.url(forResource: "course", withExtension: "txt"),
           let loaded = try? String(contentsOf: url, encoding: .utf8) {
            text = loaded
        }
        let parsed = Course.parse(text)
        levels = parsed
        allLessons = parsed.flatMap { $0.lessons }
        allPhrases = allLessons.filter { $0.kind == .normal }.flatMap { $0.phrases }
        allWords = allLessons.filter { $0.kind == .normal }.flatMap { $0.words }
        var index: [String: Int] = [:]
        for (i, lesson) in allLessons.enumerated() { index[lesson.id] = i }
        lessonIndex = index
    }

    func lesson(id: String) -> Lesson? {
        guard let i = lessonIndex[id] else { return nil }
        return allLessons[i]
    }

    func position(of id: String) -> Int? { lessonIndex[id] }

    func level(_ id: Int) -> CourseLevel? { levels.first { $0.id == id } }

    func chapter(id: String) -> Chapter? {
        for level in levels {
            if let found = level.chapters.first(where: { $0.id == id }) { return found }
        }
        return nil
    }

    // MARK: - course.txt 해석
    //
    //   # 1 | Beginner | 입문          레벨
    //   ## 첫 만남 | friends           챕터 (| 뒤는 AI 대화 미션 상황)
    //   ### 인사하기                   레슨
    //   > 처음 만난 사람과 인사한다     학습 목표
    //   Hello. | 안녕하세요.           표현
    //   + hello=안녕하세요; ...        단어
    //
    // 챕터 끝에는 보너스 복습과 AI 대화 미션 레슨을 자동으로 붙인다.

    private struct RawLesson {
        var title: String
        var goal: String = ""
        var phrases: [Phrase] = []
        var words: [Phrase] = []
    }

    private struct RawChapter {
        var title: String
        var scenario: String
        var lessons: [RawLesson] = []
    }

    private struct RawLevel {
        var id: Int
        var name: String
        var nameKo: String
        var chapters: [RawChapter] = []
    }

    private static func parts(_ line: String) -> [String] {
        line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func parse(_ text: String) -> [CourseLevel] {
        var raw: [RawLevel] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("### ") {
                guard !raw.isEmpty, !raw[raw.count - 1].chapters.isEmpty else { continue }
                let c = raw[raw.count - 1].chapters.count - 1
                raw[raw.count - 1].chapters[c].lessons.append(RawLesson(title: String(line.dropFirst(4))))
            } else if line.hasPrefix("## ") {
                guard !raw.isEmpty else { continue }
                let p = parts(String(line.dropFirst(3)))
                raw[raw.count - 1].chapters.append(RawChapter(title: p[0], scenario: p.count > 1 ? p[1] : "daily"))
            } else if line.hasPrefix("# ") {
                let p = parts(String(line.dropFirst(2)))
                guard p.count >= 3, let id = Int(p[0]) else { continue }
                raw.append(RawLevel(id: id, name: p[1], nameKo: p[2]))
            } else {
                guard !raw.isEmpty, !raw[raw.count - 1].chapters.isEmpty else { continue }
                let c = raw[raw.count - 1].chapters.count - 1
                guard !raw[raw.count - 1].chapters[c].lessons.isEmpty else { continue }
                let l = raw[raw.count - 1].chapters[c].lessons.count - 1
                if line.hasPrefix("> ") {
                    raw[raw.count - 1].chapters[c].lessons[l].goal = String(line.dropFirst(2))
                } else if line.hasPrefix("+ ") {
                    for pair in line.dropFirst(2).components(separatedBy: ";") {
                        let kv = pair.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) }
                        if kv.count == 2, !kv[0].isEmpty {
                            raw[raw.count - 1].chapters[c].lessons[l].words.append(Phrase(en: kv[0], ko: kv[1]))
                        }
                    }
                } else {
                    let p = parts(line)
                    if p.count == 2 {
                        raw[raw.count - 1].chapters[c].lessons[l].phrases.append(Phrase(en: p[0], ko: p[1]))
                    }
                }
            }
        }

        var result: [CourseLevel] = []
        for level in raw {
            var chapters: [Chapter] = []
            for (ci, chapter) in level.chapters.enumerated() {
                let chapterID = "\(level.id)-\(ci + 1)"
                var lessons: [Lesson] = []
                for (li, lesson) in chapter.lessons.enumerated() {
                    lessons.append(Lesson(
                        id: "\(chapterID)-\(li + 1)", title: lesson.title, kind: .normal, level: level.id,
                        chapterID: chapterID, chapterTitle: chapter.title,
                        phrases: lesson.phrases, words: lesson.words, scenarioID: nil, goal: lesson.goal
                    ))
                }
                let chapterPhrases = chapter.lessons.flatMap { $0.phrases }
                let chapterWords = chapter.lessons.flatMap { $0.words }
                lessons.append(Lesson(
                    id: "\(chapterID)-bonus", title: "복습 챌린지", kind: .bonus, level: level.id,
                    chapterID: chapterID, chapterTitle: chapter.title,
                    phrases: chapterPhrases, words: chapterWords, scenarioID: nil
                ))
                lessons.append(Lesson(
                    id: "\(chapterID)-mission", title: "AI와 실전 대화", kind: .mission, level: level.id,
                    chapterID: chapterID, chapterTitle: chapter.title,
                    phrases: [], words: [], scenarioID: chapter.scenario
                ))
                chapters.append(Chapter(id: chapterID, title: chapter.title, level: level.id, lessons: lessons))
            }
            result.append(CourseLevel(id: level.id, name: level.name, nameKo: level.nameKo, chapters: chapters))
        }
        return result
    }
}

// MARK: - AI 회화 상황

struct Scenario: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let partner: String

    static let all: [Scenario] = [
        Scenario(id: "daily", title: "일상 대화", subtitle: "주말 계획, 취미, 날씨 이야기", icon: "sun.max.fill", partner: "이웃 Sam"),
        Scenario(id: "cafe", title: "카페 주문", subtitle: "음료와 디저트 주문하기", icon: "cup.and.saucer.fill", partner: "바리스타"),
        Scenario(id: "restaurant", title: "레스토랑", subtitle: "자리 안내부터 계산까지", icon: "fork.knife", partner: "서버"),
        Scenario(id: "travel", title: "여행", subtitle: "길 묻고 추천 받기", icon: "map.fill", partner: "현지인"),
        Scenario(id: "airport", title: "공항", subtitle: "체크인과 입국 심사", icon: "airplane", partner: "공항 직원"),
        Scenario(id: "hotel", title: "호텔", subtitle: "체크인과 요청하기", icon: "bed.double.fill", partner: "프런트 직원"),
        Scenario(id: "shopping", title: "쇼핑", subtitle: "사이즈, 색상, 가격 묻기", icon: "bag.fill", partner: "매장 직원"),
        Scenario(id: "work", title: "직장 생활", subtitle: "회의와 일정 조율", icon: "briefcase.fill", partner: "동료"),
        Scenario(id: "friends", title: "친구와 대화", subtitle: "근황과 약속 잡기", icon: "person.2.fill", partner: "친구 Alex"),
        Scenario(id: "interview", title: "면접", subtitle: "자주 나오는 면접 질문", icon: "person.crop.rectangle.fill", partner: "면접관"),
    ]

    /// 주제 제한 없는 자유 회화 (목록에는 넣지 않는다)
    static let free = Scenario(id: "free", title: "자유 회화", subtitle: "원하는 주제로 이야기하기", icon: "bubble.left.and.bubble.right.fill", partner: "AI 파트너")

    /// 역할극: 내가 직원·면접관 역할을 맡을 수 있는 상황과 역할 이름 (내 역할, AI 역할)
    static let swappable: [String: (String, String)] = [
        "cafe": ("바리스타", "손님"),
        "restaurant": ("서버", "손님"),
        "travel": ("현지 가이드", "여행객"),
        "airport": ("체크인 직원", "여행객"),
        "hotel": ("프런트 직원", "투숙객"),
        "shopping": ("매장 직원", "손님"),
        "interview": ("면접관", "지원자"),
    ]

    static func find(_ id: String?) -> Scenario {
        if id == "free" { return free }
        return all.first { $0.id == id } ?? all[0]
    }
}
