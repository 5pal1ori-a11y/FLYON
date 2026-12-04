import Foundation

// Next AI 서버 호출. 앱에는 AI 키가 없고, 이 서버만 호출한다.
// 서버는 대화를 저장하지 않는다. 진행 상황은 SSE(event/data 줄)로 받는다.

struct DeviceCall {
    let id: String
    let name: String
    let arguments: [String: Any]
    let title: String
}

enum AgentEvent {
    case plan(title: String, isTask: Bool, steps: [String])
    case step(TaskStep)
    case usage(remaining: Int, limit: Int)
    case deviceTools(calls: [DeviceCall], state: [String: Any])
    case answer(text: String, sources: [SourceLink], verification: Verification)
    case failure(message: String)
    case done
}

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct ExtractedDocument {
    let kind: String
    let text: String
    let truncated: Bool
    let sheets: [String]
}

enum AgentAPI {
    static let baseURL: URL = {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "NextAIAPIBaseURL") as? String) ?? ""
        return URL(string: raw) ?? URL(string: "https://nextai-api.tyopal18.workers.dev")!
    }()

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral   // 응답을 디스크에 캐시하지 않는다
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 600
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static func errorMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any] else { return nil }
        return error["message"] as? String
    }

    static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.message }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "인터넷에 연결되어 있지 않습니다. 연결을 확인한 뒤 다시 시도해 주세요."
            case .timedOut:
                return "서버 응답이 너무 오래 걸려 중단했습니다. 다시 시도해 주세요."
            default:
                return "서버에 연결하지 못했습니다. 잠시 뒤 다시 시도해 주세요."
            }
        }
        return "요청을 처리하지 못했습니다. 다시 시도해 주세요."
    }

    /// 에이전트 실행. 이벤트를 순서대로 돌려준다.
    static func stream(body: [String: Any]) -> AsyncThrowingStream<AgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: baseURL.appendingPathComponent("v1/agent"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw APIError(message: "서버 응답을 해석하지 못했습니다.")
                    }
                    guard http.statusCode == 200 else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 20_000 { break }
                        }
                        throw APIError(message: errorMessage(from: data) ?? "서버가 요청을 처리하지 못했습니다 (\(http.statusCode)).")
                    }

                    var eventName = ""
                    for try await line in bytes.lines {
                        if line.hasPrefix("event:") {
                            eventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                            guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
                            if let event = parse(eventName, object) {
                                continuation.yield(event)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func parse(_ name: String, _ data: [String: Any]) -> AgentEvent? {
        switch name {
        case "plan":
            let title = (data["title"] as? String) ?? ""
            let steps = (data["steps"] as? [String]) ?? []
            return .plan(title: title, isTask: (data["mode"] as? String) == "task", steps: steps)
        case "step":
            guard let id = data["id"] as? String else { return nil }
            let status: StepStatus
            switch data["status"] as? String {
            case "done": status = .done
            case "failed": status = .failed
            default: status = .running
            }
            return .step(TaskStep(id: id, tool: (data["tool"] as? String) ?? "", title: (data["title"] as? String) ?? "", status: status, detail: (data["detail"] as? String) ?? ""))
        case "usage":
            guard let remaining = data["remaining_today"] as? Int, let limit = data["daily_limit"] as? Int else { return nil }
            return .usage(remaining: remaining, limit: limit)
        case "device_tools":
            guard let state = data["state"] as? [String: Any], let rawCalls = data["calls"] as? [[String: Any]] else { return nil }
            let calls: [DeviceCall] = rawCalls.compactMap { call in
                guard let id = call["id"] as? String, let name = call["name"] as? String else { return nil }
                return DeviceCall(id: id, name: name, arguments: (call["arguments"] as? [String: Any]) ?? [:], title: (call["title"] as? String) ?? name)
            }
            return .deviceTools(calls: calls, state: state)
        case "answer":
            let sources: [SourceLink] = ((data["sources"] as? [[String: Any]]) ?? []).compactMap { item in
                guard let url = item["url"] as? String else { return nil }
                return SourceLink(title: (item["title"] as? String) ?? url, url: url)
            }
            let raw = (data["verification"] as? [String: Any]) ?? [:]
            let verification = Verification(status: (raw["status"] as? String) ?? "skipped", notes: (raw["notes"] as? [String]) ?? [])
            return .answer(text: (data["text"] as? String) ?? "", sources: sources, verification: verification)
        case "error":
            return .failure(message: (data["message"] as? String) ?? "작업을 처리하지 못했습니다.")
        case "done":
            return .done
        default:
            return nil
        }
    }

    static func limits(deviceID: String) async throws -> Limits {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/limits"))
        request.setValue(deviceID, forHTTPHeaderField: "x-device-id")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limit = object["daily_limit"] as? Int, let remaining = object["remaining_today"] as? Int else {
            throw APIError(message: errorMessage(from: data) ?? "사용량을 확인하지 못했습니다.")
        }
        return Limits(dailyLimit: limit, remainingToday: remaining)
    }

    /// DOCX·XLSX 에서 글자를 꺼낸다. 서버는 파일을 저장하지 않는다.
    static func extract(data: Data, fileName: String) async throws -> ExtractedDocument {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/extract"))
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(fileName.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file", forHTTPHeaderField: "x-file-name")
        request.timeoutInterval = 60
        let (body, response) = try await session.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse else { throw APIError(message: "서버 응답을 해석하지 못했습니다.") }
        guard http.statusCode == 200, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let text = object["text"] as? String else {
            throw APIError(message: errorMessage(from: body) ?? "파일을 읽지 못했습니다.")
        }
        return ExtractedDocument(kind: (object["kind"] as? String) ?? "docx", text: text,
                                 truncated: (object["truncated"] as? Bool) ?? false, sheets: (object["sheets"] as? [String]) ?? [])
    }
}
