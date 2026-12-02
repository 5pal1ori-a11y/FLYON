import Foundation

/// 서버로 보내는 대화 한 줄 (server/worker.js 의 buildMessages 와 짝)
struct WireMessage: Encodable {
    struct Call: Encodable {
        let id: String
        let name: String
        let arguments: JSONValue
    }

    let role: String
    let content: String
    var tool_calls: [Call]?
    var tool_call_id: String?
}

enum AgentEvent {
    case text(String)
    case tool(id: String, name: String, arguments: JSONValue)
    case done
}

enum AgentAPIError: Error {
    case notConfigured
    case offline
    case rateLimited
    case unavailable
    case tooLarge
    case empty

    /// 사용자에게 보여 줄 문장
    var message: String {
        switch self {
        case .notConfigured: return "AI 서버 주소가 설정되지 않았어요."
        case .offline: return "인터넷에 연결되어 있지 않거나 서버에 닿지 않아요. 연결을 확인하고 다시 시도해 주세요."
        case .rateLimited: return "요청이 너무 많아요. 1분쯤 뒤에 다시 시도해 주세요."
        case .unavailable: return "지금은 AI가 답할 수 없어요. 잠시 후 다시 시도해 주세요."
        case .tooLarge: return "대화나 첨부한 내용이 너무 길어요. 새 대화에서 나눠서 요청해 주세요."
        case .empty: return "답을 받지 못했어요. 다시 시도해 주세요."
        }
    }
}

/// AONE AI 서버 호출. 앱에는 AI 키가 없고, 서버 주소만 Info.plist 에 있다.
enum AgentAPI {
    static var baseURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "AoneAPIBaseURL") as? String,
              !value.isEmpty, let url = URL(string: value) else { return nil }
        return url
    }

    private struct ChatBody: Encodable {
        let messages: [WireMessage]
        let memory: [String]
        let now: String
        let timezone: String
    }

    private struct RawEvent: Decodable {
        let t: String
        let v: String?
        let id: String?
        let name: String?
        let args: JSONValue?
        let code: String?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 180
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static func nowText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss (EEEE)"
        return formatter.string(from: Date())
    }

    private static func apiError(for status: Int) -> AgentAPIError {
        switch status {
        case 429: return .rateLimited
        case 413: return .tooLarge
        default: return .unavailable
        }
    }

    /// 에이전트 한 단계를 실행하고 답을 조각으로 받는다.
    static func stream(messages: [WireMessage], memory: [String]) -> AsyncThrowingStream<AgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let base = baseURL else { throw AgentAPIError.notConfigured }
                    var request = URLRequest(url: base.appendingPathComponent("v1/chat"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "content-type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "accept")
                    request.httpBody = try JSONEncoder().encode(
                        ChatBody(messages: messages, memory: memory, now: nowText(), timezone: TimeZone.current.identifier))

                    let result: (URLSession.AsyncBytes, URLResponse)
                    do {
                        result = try await session.bytes(for: request)
                    } catch {
                        throw AgentAPIError.offline
                    }
                    let (bytes, response) = result
                    guard let http = response as? HTTPURLResponse else { throw AgentAPIError.unavailable }
                    guard http.statusCode == 200 else { throw apiError(for: http.statusCode) }

                    var finished = false
                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let data = payload.data(using: .utf8),
                              let event = try? decoder.decode(RawEvent.self, from: data) else { continue }
                        switch event.t {
                        case "text":
                            if let value = event.v, !value.isEmpty { continuation.yield(.text(value)) }
                        case "tool":
                            if let id = event.id, let name = event.name {
                                continuation.yield(.tool(id: id, name: name, arguments: event.args ?? .object([:])))
                            }
                        case "done":
                            finished = true
                            continuation.yield(.done)
                        case "error":
                            throw event.code == "empty" ? AgentAPIError.empty : AgentAPIError.unavailable
                        default:
                            break
                        }
                    }
                    // 서버가 끝을 알리지 않고 끊긴 경우
                    if !finished { throw AgentAPIError.offline }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 대화 제목. 실패하면 nil (앱이 첫 문장으로 대신한다).
    static func title(for text: String) async -> String? {
        guard let base = baseURL else { return nil }
        var request = URLRequest(url: base.appendingPathComponent("v1/title"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try? JSONEncoder().encode(["text": String(text.prefix(1000))])
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONDecoder().decode([String: String].self, from: data),
              let title = object["title"], !title.isEmpty else { return nil }
        return title
    }

    /// 서버가 응답하는지 확인한다.
    static func isReachable() async -> Bool {
        guard let base = baseURL else { return false }
        var request = URLRequest(url: base)
        request.timeoutInterval = 10
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
