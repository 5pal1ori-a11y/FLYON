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
    }

    private struct DefineBody: Codable {
        let word: String
        let sentence: String
    }

    static func chat(scenario: String, level: Int, history: [TutorTurn]) async throws -> TutorReply {
        try await post("chat", body: ChatBody(scenario: scenario, level: level, history: history))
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
}
