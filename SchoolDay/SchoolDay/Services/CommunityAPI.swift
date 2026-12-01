import Foundation
import Security

// MARK: - 모델

struct CommunityPost: Decodable, Identifiable, Hashable {
    let id: String
    let channel: String
    let title: String
    let body: String
    let nickname: String
    /// 글쓴이 학교급 (초등 · 중등 · 고등). 학교 이름은 서버가 내보내지 않는다.
    let level: String
    let created_at: String
    var like_count: Int
    var comment_count: Int
    var liked: Bool
    let mine: Bool
}

struct CommunityComment: Decodable, Identifiable, Hashable {
    let id: String
    let body: String
    let nickname: String
    let level: String?
    let created_at: String
    let mine: Bool
    let is_author: Bool
    /// 답글이면 원래 댓글의 id
    let parent_id: String?
}

struct CommunityChannel: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String

    static let all: [CommunityChannel] = [
        .init(id: "free", title: "자유게시판", systemImage: "bubble.left"),
        .init(id: "school", title: "학교생활", systemImage: "backpack"),
        .init(id: "study", title: "공부·시험", systemImage: "pencil.and.ruler"),
        .init(id: "question", title: "질문·답변", systemImage: "questionmark.bubble"),
        .init(id: "meal", title: "급식 이야기", systemImage: "fork.knife"),
        .init(id: "club", title: "동아리", systemImage: "person.3"),
        .init(id: "lost", title: "분실물", systemImage: "shippingbox"),
    ]

    static func title(for id: String) -> String { all.first { $0.id == id }?.title ?? id }
}

enum ReportReason: String, CaseIterable, Identifiable {
    case abuse, bullying, privacy, sexual, spam, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .abuse: return "욕설 · 비하"
        case .bullying: return "따돌림 · 괴롭힘"
        case .privacy: return "개인정보 노출"
        case .sexual: return "선정적인 내용"
        case .spam: return "광고 · 도배"
        case .other: return "그 밖의 문제"
        }
    }
}

enum CommunityError: LocalizedError {
    case notConfigured
    case message(String)
    case unauthorized
    case network

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "커뮤니티가 아직 준비되지 않았어요."
        case .message(let text): return text
        case .unauthorized: return "다시 로그인해 주세요."
        case .network: return "인터넷 연결을 확인해 주세요."
        }
    }
}

// MARK: - 서버 호출 (Supabase Edge Function: schoolday-community)

enum CommunityAPI {
    private static let ref = (Bundle.main.object(forInfoDictionaryKey: "SupabaseProjectRef") as? String) ?? ""
    private static let anon = (Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String) ?? ""

    /// 빌드에 서버 정보가 들어 있는지. 없으면 커뮤니티 탭은 준비 중 안내만 보여 준다.
    static var isConfigured: Bool { !ref.isEmpty && !anon.isEmpty }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    static func request<Response: Decodable>(
        _ method: String, _ path: String, query: [String: String] = [:],
        body: [String: Any]? = nil, token: String? = nil
    ) async throws -> Response {
        guard isConfigured,
              var components = URLComponents(string: "https://\(ref).supabase.co/functions/v1/schoolday-community\(path)")
        else { throw CommunityError.notConfigured }
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw CommunityError.notConfigured }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(anon, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(anon)", forHTTPHeaderField: "Authorization")
        if let token { request.setValue(token, forHTTPHeaderField: "x-schoolday-session") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CommunityError.network
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 { throw CommunityError.unauthorized }
            let message = (try? JSONDecoder().decode(ServerError.self, from: data))?.error
            throw CommunityError.message(message ?? "잠시 후 다시 시도해 주세요.")
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw CommunityError.message("정보를 읽는 중 문제가 생겼어요.")
        }
    }

    private struct ServerError: Decodable { let error: String }
}

// 응답 묶음
struct JoinResponse: Decodable { let session: String; let nickname: String; let school_id: String }
struct MeResponse: Decodable { let nickname: String; let school_id: String }
struct SchoolResponse: Decodable { let school_id: String }
struct PostsResponse: Decodable { let posts: [CommunityPost] }
struct PostResponse: Decodable { let post: CommunityPost }
struct PostDetailResponse: Decodable { let post: CommunityPost; let comments: [CommunityComment] }
struct CommentResponse: Decodable { let comment: CommunityComment }
struct LikeResponse: Decodable { let liked: Bool; let like_count: Int }
struct BlocksResponse: Decodable { struct Item: Decodable, Hashable { let nickname: String }; let blocks: [Item] }
struct OKResponse: Decodable { let ok: Bool }
struct MyComment: Decodable, Identifiable, Hashable { let id: String; let body: String; let created_at: String; let post: CommunityPost }
struct MyCommentsResponse: Decodable { let comments: [MyComment] }

// MARK: - 세션 보관 (키체인)

enum CommunityKeychain {
    private static let service = "schoolday.community"
    private static let account = "session"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String?) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - 시간 표시

enum CommunityTime {
    private static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let plain = ISO8601DateFormatter()

    /// "방금 전", "5분 전", "3시간 전", "2일 전", 그보다 오래되면 날짜
    static func relative(_ iso: String, now: Date = Date()) -> String {
        guard let date = withFraction.date(from: iso) ?? plain.date(from: iso) else { return "" }
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 60 { return "방금 전" }
        if seconds < 3600 { return "\(seconds / 60)분 전" }
        if seconds < 86_400 { return "\(seconds / 3600)시간 전" }
        if seconds < 7 * 86_400 { return "\(seconds / 86_400)일 전" }
        return SDCalendar.string(date, "M월 d일")
    }
}
