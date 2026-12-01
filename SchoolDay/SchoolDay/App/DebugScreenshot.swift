import Foundation

/// 시뮬레이터 스크린샷용 화면 지정. (.github/workflows/schoolday-screenshots.yml)
/// 실행 인자 `-screenshotScreen <이름>` 으로 원하는 화면을 바로 띄운다.
/// 릴리스 빌드에서는 항상 nil이라 아무 동작도 하지 않는다.
enum DebugScreenshot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }

    /// 스크린샷에서 수업 중 화면을 보여주기 위한 시각 지정. `-screenshotTime 1105` → 오늘 11:05
    static func now(_ date: Date) -> Date {
        #if DEBUG
        let raw = UserDefaults.standard.integer(forKey: "screenshotTime")
        guard raw > 0 else { return date }
        return SDCalendar.calendar.date(bySettingHour: raw / 100, minute: raw % 100, second: 0, of: date) ?? date
        #else
        return date
        #endif
    }

    /// 커뮤니티 화면 캡처용 예시 글. 실제 서버 데이터가 아니며 디버그 빌드의 스크린샷 모드에서만 쓴다.
    /// (Apple 로그인이 필요한 화면이라 시뮬레이터 캡처에서는 실제 글을 불러올 수 없다)
    static var samplePosts: [CommunityPost] {
        #if DEBUG
        let now = Date()
        func ago(_ minutes: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-minutes * 60)) }
        return [
            CommunityPost(id: "s1", channel: "study", title: "기말고사 수학 범위 정리해 봤어요", body: "공통수학2 도형의 방정식부터 함수까지예요. 단원별로 자주 나오는 유형을 적어 둘게요.",
                          nickname: "예시_수학좋아", level: "고등", created_at: ago(12), like_count: 24, comment_count: 7, liked: true, mine: false),
            CommunityPost(id: "s2", channel: "school", title: "오늘 급식 마늘보쌈 맛있었나요", body: "우리 학교는 상추가 모자랐어요. 다른 학교는 어땠는지 궁금해요.",
                          nickname: "예시_급식탐험대", level: "중등", created_at: ago(48), like_count: 15, comment_count: 12, liked: false, mine: false),
            CommunityPost(id: "s3", channel: "club", title: "밴드부 정기공연 준비 중이에요", body: "12월 셋째 주 금요일 강당에서 해요. 처음 서는 무대라 떨려요.",
                          nickname: "예시_드럼", level: "고등", created_at: ago(180), like_count: 9, comment_count: 3, liked: false, mine: true),
            CommunityPost(id: "s4", channel: "question", title: "체육복 안 가져왔을 때 어떻게 해요", body: "전학 와서 잘 몰라요. 빌릴 수 있는 곳이 있나요?",
                          nickname: "예시_새내기", level: "중등", created_at: ago(300), like_count: 4, comment_count: 5, liked: false, mine: false),
            CommunityPost(id: "s6", channel: "meal", title: "오늘 마늘보쌈 쌈장이 진짜 맛있었어요", body: "상추가 조금 모자랐지만 보쌈은 부드러웠어요. 메밀전병도 추천해요.",
                          nickname: "예시_점심파", level: "고등", created_at: ago(35), like_count: 11, comment_count: 4, liked: false, mine: false),
            CommunityPost(id: "s5", channel: "free", title: "겨울방학에 뭐 할 거예요", body: "저는 책 다섯 권 읽기가 목표예요.",
                          nickname: "예시_책벌레", level: "초등", created_at: ago(1500), like_count: 6, comment_count: 9, liked: false, mine: false),
        ]
        #else
        return []
        #endif
    }

    /// 온보딩 화면을 찍는 경우 (학교 등록 전 상태)
    static var isOnboarding: Bool {
        guard let screen else { return false }
        return ["welcome", "search", "info", "class"].contains(screen)
    }

    /// 스크린샷에 쓰는 학교. 값은 나이스 schoolInfo 실제 응답이며, 화면의 급식·시간표·일정은 실제로 조회한다.
    static let school = School(
        officeCode: "B10", officeName: "서울특별시교육청", code: "7010083", name: "서울고등학교",
        kind: "고등학교", region: "서울특별시", address: "서울특별시 서초구 효령로 197",
        phone: "02-582-8151", homepage: "http://seoul.sen.hs.kr", coeducation: "남", foundation: "공립"
    )
}
