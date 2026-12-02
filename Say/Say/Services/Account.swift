import Foundation
import Security

// 계정 · 기록 백업 · 주간 리그. 서버는 Say/server/worker.js 의 /account/*.
// 로그인 토큰은 키체인에만 둔다. Apple 에서 이메일·이름은 받지 않는다.

enum Keychain {
    private static let service = "com.flight.flyon.say"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct AccountLogin: Codable {
    let token: String
    let user_id: String
    let nickname: String
    let avatar: Int
    let total_xp: Int
    let blob: String?
}

struct LeagueRow: Codable, Identifiable {
    let rank: Int
    let user_id: String
    let nickname: String
    let avatar: Int
    let xp: Int
    let me: Bool
    var id: String { user_id }
}

struct LeagueBoard: Codable {
    let week: String
    let rows: [LeagueRow]
    let my_xp: Int
    let my_rank: Int
    let players: Int
}

enum AccountError: Error {
    case unauthorized   // 다른 기기에서 로그인했거나 계정이 삭제됨
    case nickname       // 쓸 수 없는 닉네임
    case network
    case server

    var message: String {
        switch self {
        case .unauthorized: return "로그인이 만료됐어요. 다시 로그인해 주세요."
        case .nickname: return "이 닉네임은 쓸 수 없어요. 2~12자의 한글, 영문, 숫자로 바꿔 주세요."
        case .network: return "인터넷 연결을 확인해 주세요."
        case .server: return "서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }
}

enum AccountAPI {
    private struct Empty: Codable {}
    private struct Ok: Codable { let ok: Bool }
    private struct ErrorBody: Codable { let error: String }

    static func login(identityToken: String, nickname: String, avatar: Int) async throws -> AccountLogin {
        try await post("account/login", token: nil, body: ["identity_token": identityToken, "nickname": nickname, "avatar": avatar])
    }

    static func sync(token: String, blob: String, totalXP: Int, weeklyXP: Int, nickname: String, avatar: Int) async throws {
        let _: Ok = try await post("account/sync", token: token, body: [
            "blob": blob, "total_xp": totalXP, "weekly_xp": weeklyXP, "nickname": nickname, "avatar": avatar,
        ])
    }

    static func league(token: String) async throws -> LeagueBoard {
        try await post("account/league", token: token, body: [:])
    }

    static func report(token: String, userID: String) async throws {
        let _: Ok = try await post("account/report", token: token, body: ["user_id": userID])
    }

    static func delete(token: String) async throws {
        let _: Ok = try await post("account/delete", token: token, body: [:])
    }

    private static func post<Output: Decodable>(_ path: String, token: String?, body: [String: Any]) async throws -> Output {
        guard let base = TutorAPI.baseURL else { throw AccountError.server }
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AccountError.network
        }
        guard let http = response as? HTTPURLResponse else { throw AccountError.network }
        if http.statusCode == 401 { throw AccountError.unauthorized }
        if http.statusCode == 400, let body = try? JSONDecoder().decode(ErrorBody.self, from: data), body.error == "nickname_not_allowed" {
            throw AccountError.nickname
        }
        guard http.statusCode == 200, let output = try? JSONDecoder().decode(Output.self, from: data) else {
            throw AccountError.server
        }
        return output
    }
}
