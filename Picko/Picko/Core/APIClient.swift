import Foundation

struct APIError: LocalizedError, Equatable {
    let status: Int
    let code: String
    let message: String

    var errorDescription: String? { message }

    static let offline = APIError(status: 0, code: "offline", message: "네트워크에 연결할 수 없어요. 연결 상태를 확인한 뒤 다시 시도해 주세요.")
    static let notConfigured = APIError(status: 0, code: "not_configured", message: "서버 주소가 설정되지 않았어요.")
    static let decoding = APIError(status: 0, code: "decoding", message: "서버 응답을 이해하지 못했어요. 앱을 최신 버전으로 업데이트해 주세요.")

    var isUnauthorized: Bool { status == 401 }
}

private struct ErrorEnvelope: Decodable {
    struct Body: Decodable {
        let code: String
        let message: String
    }
    let error: Body
}

/// 백엔드 API 클라이언트. 앱은 이 서버만 호출한다(외부 공급처·LLM 을 직접 호출하지 않는다).
actor APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private var accessToken: String?
    private var refreshToken: String?
    private var refreshTask: Task<Bool, Never>?
    private var onSessionExpired: (@Sendable () async -> Void)?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
        accessToken = Keychain.get("accessToken")
        refreshToken = Keychain.get("refreshToken")
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = APIClient.parseDate(raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "날짜 형식이 아니에요: \(raw)")
        }
        return decoder
    }()

    static func parseDate(_ raw: String) -> Date? {
        // 서버는 "2026-12-03T09:15:13.794000Z" 처럼 마이크로초까지 내려준다 → 소수 초를 떼고 읽는다
        var text = raw
        if let dot = text.firstIndex(of: ".") {
            let tail = text[dot...].dropFirst()
            let rest = tail.drop { $0.isNumber }
            text = String(text[..<dot]) + String(rest)
        }
        if !(text.hasSuffix("Z") || text.contains("+") || text.dropFirst(11).contains("-")) {
            text += "Z"
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    var hasSession: Bool { refreshToken != nil }

    func setSessionExpiredHandler(_ handler: @escaping @Sendable () async -> Void) {
        onSessionExpired = handler
    }

    func setTokens(access: String?, refresh: String?) {
        accessToken = access
        refreshToken = refresh
        Keychain.set(access, for: "accessToken")
        Keychain.set(refresh, for: "refreshToken")
    }

    func currentRefreshToken() -> String? { refreshToken }

    // MARK: 요청
    func get<T: Decodable>(_ path: String, query: [String: String?] = [:]) async throws -> T {
        try await send("GET", path, query: query, body: nil as EmptyResponse?)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await send("POST", path, body: body)
    }

    func post<T: Decodable>(_ path: String) async throws -> T {
        try await send("POST", path, body: nil as EmptyResponse?)
    }

    func patch<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await send("PATCH", path, body: body)
    }

    func delete(_ path: String) async throws {
        let _: EmptyResponse = try await send("DELETE", path, body: nil as EmptyResponse?)
    }

    func postVoid<B: Encodable>(_ path: String, body: B) async throws {
        let _: EmptyResponse = try await send("POST", path, body: body)
    }

    /// multipart/form-data 업로드(사진 검색)
    func upload<T: Decodable>(_ path: String, fields: [String: String], fileField: String?, fileData: Data?, mimeType: String = "image/jpeg") async throws -> T {
        let boundary = "picko-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        if let fileField, let fileData {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileField)\"; filename=\"photo.jpg\"\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
            body.append(fileData)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return try await perform("POST", path, query: [:], bodyData: body, contentType: "multipart/form-data; boundary=\(boundary)", allowRefresh: true)
    }

    private func send<T: Decodable, B: Encodable>(_ method: String, _ path: String, query: [String: String?] = [:], body: B?) async throws -> T {
        var data: Data?
        if let body {
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            data = try encoder.encode(body)
        }
        return try await perform(method, path, query: query, bodyData: data, contentType: "application/json", allowRefresh: true)
    }

    private func perform<T: Decodable>(_ method: String, _ path: String, query: [String: String?], bodyData: Data?, contentType: String, allowRefresh: Bool) async throws -> T {
        guard let base = AppConfig.apiBaseURL else { throw APIError.notConfigured }
        guard var components = URLComponents(url: base.appendingPathComponent("api/v1" + path), resolvingAgainstBaseURL: false) else {
            throw APIError.notConfigured
        }
        let items = query.compactMap { key, value in value.map { URLQueryItem(name: key, value: $0) } }
        if !items.isEmpty { components.queryItems = items.sorted { $0.name < $1.name } }
        guard let url = components.url else { throw APIError.notConfigured }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(DeviceIdentity.id, forHTTPHeaderField: "X-Device-Id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bodyData {
            request.httpBody = bodyData
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.offline }

        if http.statusCode == 401, allowRefresh, accessToken != nil, !path.hasPrefix("/auth/") {
            if await refreshSession() {
                return try await perform(method, path, query: query, bodyData: bodyData, contentType: contentType, allowRefresh: false)
            }
            await onSessionExpired?()
        }
        guard (200..<300).contains(http.statusCode) else {
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) {
                throw APIError(status: http.statusCode, code: envelope.error.code, message: envelope.error.message)
            }
            throw APIError(status: http.statusCode, code: "http_\(http.statusCode)", message: "요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.")
        }
        if T.self == EmptyResponse.self, data.isEmpty || http.statusCode == 204 {
            return EmptyResponse() as! T
        }
        do {
            return try APIClient.decoder.decode(T.self, from: data)
        } catch {
            #if DEBUG
            print("디코딩 실패 \(path): \(error)")
            #endif
            throw APIError.decoding
        }
    }

    /// 리프레시 토큰은 1회용이라 동시에 여러 요청이 401 을 받아도 갱신은 한 번만 한다.
    private func refreshSession() async -> Bool {
        if let refreshTask { return await refreshTask.value }
        guard let token = refreshToken else { return false }
        let task = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            do {
                let result: TokenResponse = try await self.perform(
                    "POST", "/auth/refresh", query: [:],
                    bodyData: try JSONEncoder().encode(["refresh_token": token]), contentType: "application/json", allowRefresh: false)
                await self.setTokens(access: result.accessToken, refresh: result.refreshToken)
                return true
            } catch let error as APIError where error.status == 401 {
                await self.setTokens(access: nil, refresh: nil)
                return false
            } catch {
                return false   // 네트워크 오류면 토큰을 지우지 않는다
            }
        }
        refreshTask = task
        let ok = await task.value
        refreshTask = nil
        return ok
    }
}
