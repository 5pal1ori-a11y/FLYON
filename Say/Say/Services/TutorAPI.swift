import Foundation
import UserNotifications

// AI 튜터 서버(Say/server/worker.js) 호출. 앱에는 AI 키가 없다.

struct TutorCorrection: Codable {
    let better: String
    let note_ko: String
    let tag: String
}

struct TutorSuggestion: Codable, Identifiable {
    let en: String
    let ko: String
    var id: String { en }
}

struct TutorReply: Codable {
    let reply: String
    let reply_ko: String
    let correction: TutorCorrection?
    let suggestions: [TutorSuggestion]
}

struct TutorDefinition: Codable {
    let word: String
    let ko: String
    let example: String
    let example_ko: String
}

struct TutorImprove: Codable, Identifiable {
    let said: String
    let better: String
    let note_ko: String
    var id: String { said + better }
}

/// 회화가 끝난 뒤 AI 가 매긴 분석
struct TutorReport: Codable {
    let grammar: Int
    let vocabulary: Int
    let naturalness: Int
    let summary_ko: String
    let improve: [TutorImprove]
    let expressions: [TutorSuggestion]
}

struct TutorGrade: Codable {
    let correct: Bool
    let better: String
    let note_ko: String
}

struct TutorTurn: Codable {
    let role: String   // "assistant" | "user"
    let text: String
}

enum TutorError: Error {
    case notConfigured
    case rateLimited
    case unavailable
    case network

    var message: String {
        switch self {
        case .notConfigured: return "AI 회화 서버가 아직 연결되지 않았어요."
        case .rateLimited: return "요청이 너무 많아요. 잠시 후 다시 시도해 주세요."
        case .unavailable: return "지금은 AI가 응답하지 못해요. 잠시 후 다시 시도해 주세요."
        case .network: return "인터넷 연결을 확인해 주세요."
        }
    }
}

enum TutorAPI {
    static var baseURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SayAPIBaseURL") as? String,
              !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    static var isConfigured: Bool { baseURL != nil }

    private struct ChatBody: Codable {
        let scenario: String
        let level: Int
        let history: [TutorTurn]
        let topic: String
        let swap: Bool
    }

    private struct GradeBody: Codable {
        let mode: String
        let ko: String
        let target: String
        let question: String
        let answer: String
    }

    private struct DefineBody: Codable {
        let word: String
        let sentence: String
    }

    static func chat(scenario: String, level: Int, history: [TutorTurn], topic: String = "", swap: Bool = false) async throws -> TutorReply {
        try await post("chat", body: ChatBody(scenario: scenario, level: level, history: history, topic: topic, swap: swap))
    }

    static func report(scenario: String, level: Int, history: [TutorTurn]) async throws -> TutorReport {
        try await post("report", body: ChatBody(scenario: scenario, level: level, history: history, topic: "", swap: false))
    }

    /// 한국어 문장을 영어로 옮긴 답을 채점한다.
    static func gradeTranslation(ko: String, target: String, answer: String) async throws -> TutorGrade {
        try await post("grade", body: GradeBody(mode: "translate", ko: ko, target: target, question: "", answer: answer))
    }

    /// 영어 질문에 직접 쓴 답을 채점한다.
    static func gradeAnswer(question: String, answer: String) async throws -> TutorGrade {
        try await post("grade", body: GradeBody(mode: "answer", ko: "", target: "", question: question, answer: answer))
    }

    static func define(word: String, sentence: String) async throws -> TutorDefinition {
        try await post("define", body: DefineBody(word: word, sentence: sentence))
    }

    private static func post<Body: Encodable, Output: Decodable>(_ path: String, body: Body) async throws -> Output {
        guard let base = baseURL else { throw TutorError.notConfigured }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw TutorError.network
        }
        guard let http = response as? HTTPURLResponse else { throw TutorError.network }
        if http.statusCode == 429 { throw TutorError.rateLimited }
        guard http.statusCode == 200 else { throw TutorError.unavailable }
        do {
            return try JSONDecoder().decode(Output.self, from: data)
        } catch {
            throw TutorError.unavailable
        }
    }
}

// 학습 알림: 서버 푸시 없이 기기 안의 로컬 알림만 쓴다. 기본은 꺼짐.
enum Reminder {
    private static let id = "say.daily.reminder"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(hour: Int, minute: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let content = UNMutableNotificationContent()
        content.title = "SAY!"
        content.body = "오늘의 영어 말하기 연습을 시작해 볼까요?"
        content.sound = .default
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    // 연속 학습 지키기 알림: 오늘 학습을 안 했으면 오늘 밤 9시, 했으면 내일 밤 9시에 한 번 울린다.
    // 앱을 열거나 학습할 때마다 다시 예약한다.
    private static let streakID = "say.streak.reminder"

    static func scheduleStreak(studiedToday: Bool, streak: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [streakID])
        let calendar = Calendar.current
        var day = Date()
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = 21
        components.minute = 0
        if studiedToday || (calendar.date(from: components) ?? day) <= Date() {
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            components = calendar.dateComponents([.year, .month, .day], from: day)
            components.hour = 21
            components.minute = 0
        }
        let content = UNMutableNotificationContent()
        content.title = "SAY!"
        content.body = streak > 0 ? "\(streak)일 연속 학습이 이어지고 있어요. 오늘도 한 문장만 말해 볼까요?" : "오늘 한 문장만 말해도 연속 학습이 시작돼요."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        center.add(UNNotificationRequest(identifier: streakID, content: content, trigger: trigger))
    }

    static func cancelStreak() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [streakID])
    }
}
