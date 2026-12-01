import SwiftUI

/// 커뮤니티 로그인 상태. 세션 토큰은 키체인에, 닉네임은 UserDefaults에 둔다.
@MainActor
@Observable
final class CommunityStore {
    private(set) var session: String?
    private(set) var nickname: String?
    /// 커뮤니티에 등록된 학교. 앱에 등록한 학교와 다르면 바꿀지 물어본다.
    private(set) var schoolID: String?

    private let defaults = UserDefaults.standard
    private enum Key {
        static let nickname = "community.nickname.v1"
        static let schoolID = "community.schoolID.v1"
    }

    /// 구독한 게시판 (이 기기에만 저장)
    private(set) var subscribedChannels: [String] = UserDefaults.standard.stringArray(forKey: "community.subscribed.v1") ?? []

    func isSubscribed(_ channel: String) -> Bool { subscribedChannels.contains(channel) }

    func toggleSubscription(_ channel: String) {
        if let index = subscribedChannels.firstIndex(of: channel) {
            subscribedChannels.remove(at: index)
        } else {
            subscribedChannels.append(channel)
        }
        defaults.set(subscribedChannels, forKey: "community.subscribed.v1")
    }

    init() {
        session = CommunityKeychain.read()
        nickname = defaults.string(forKey: Key.nickname)
        schoolID = defaults.string(forKey: Key.schoolID)
    }

    var isJoined: Bool { session != nil }

    static func level(for school: School) -> String {
        switch school.level {
        case .elementary: return "초등"
        case .middle: return "중등"
        case .high, .none: return "고등"
        }
    }

    func join(identityToken: String, nickname: String, school: School) async throws {
        let response: JoinResponse = try await CommunityAPI.request("POST", "/join", body: [
            "identity_token": identityToken, "nickname": nickname,
            "age_confirmed": true, "agreed": true,
            "school_id": school.id, "school_name": school.name, "school_level": Self.level(for: school),
        ])
        save(session: response.session, nickname: response.nickname, schoolID: response.school_id)
    }

    /// 서버에 있는 내 정보로 맞춘다. 세션이 더 이상 유효하지 않으면 로그아웃 상태로 돌린다.
    func refresh() async {
        guard let session else { return }
        do {
            let me: MeResponse = try await CommunityAPI.request("GET", "/me", token: session)
            save(session: session, nickname: me.nickname, schoolID: me.school_id)
        } catch CommunityError.unauthorized {
            signOut()
        } catch {
            // 네트워크 문제 등은 그대로 둔다.
        }
    }

    func changeSchool(to school: School) async throws {
        guard let session else { throw CommunityError.unauthorized }
        let response: SchoolResponse = try await CommunityAPI.request("POST", "/school", body: [
            "school_id": school.id, "school_name": school.name, "school_level": Self.level(for: school),
        ], token: session)
        save(session: session, nickname: nickname, schoolID: response.school_id)
    }

    /// 탈퇴: 서버의 내 글·댓글·추천·신고·차단을 모두 지운다.
    func deleteAccount() async throws {
        guard let session else { return }
        let _: OKResponse = try await CommunityAPI.request("DELETE", "/me", token: session)
        signOut()
    }

    /// 이 기기에서만 로그아웃한다. (서버의 글은 남는다)
    func signOut() {
        save(session: nil, nickname: nil, schoolID: nil)
    }

    /// 서버가 401을 돌려줬을 때 호출한다.
    func handle(_ error: Error) {
        if case CommunityError.unauthorized = error { signOut() }
    }

    private func save(session: String?, nickname: String?, schoolID: String?) {
        self.session = session
        self.nickname = nickname
        self.schoolID = schoolID
        CommunityKeychain.write(session)
        defaults.set(nickname, forKey: Key.nickname)
        defaults.set(schoolID, forKey: Key.schoolID)
    }
}
