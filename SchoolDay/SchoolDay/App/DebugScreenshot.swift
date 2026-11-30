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

    /// 온보딩 화면을 찍는 경우 (학교 등록 전 상태)
    static var isOnboarding: Bool {
        guard let screen else { return false }
        return ["welcome", "search", "info"].contains(screen)
    }

    /// 스크린샷에 쓰는 학교. 값은 나이스 schoolInfo 실제 응답이며, 화면의 급식·시간표·일정은 실제로 조회한다.
    static let school = School(
        officeCode: "B10", officeName: "서울특별시교육청", code: "7010083", name: "서울고등학교",
        kind: "고등학교", region: "서울특별시", address: "서울특별시 서초구 효령로 197",
        phone: "02-582-8151", homepage: "http://seoul.sen.hs.kr", coeducation: "남", foundation: "공립"
    )
}
