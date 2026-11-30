import SwiftUI

/// 앱 전역 상태: 등록한 학교·학생 정보, 화면 설정, 탭 이동.
/// 모든 값은 기기(UserDefaults)에만 저장하며 서버로 보내지 않는다.
@MainActor
@Observable
final class AppState {
    private(set) var profile: StudentProfile?
    private(set) var appearance: Appearance
    private(set) var periodSettings: PeriodSettings

    var selectedTab: AppTab = .home
    var mealMode: MealMode = .daily
    /// 값이 바뀌면 각 화면이 데이터를 다시 불러온다.
    private(set) var refreshToken = 0

    @ObservationIgnored let repository = SchoolRepository()
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Key {
        static let profile = "profile.v1"
        static let appearance = "appearance.v1"
        static let periodSettings = "periodSettings.v1"
    }

    init() {
        let defaults = UserDefaults.standard
        let savedProfile: StudentProfile? = Self.decode(defaults.data(forKey: Key.profile))
        profile = savedProfile
        appearance = Appearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        periodSettings = Self.decode(defaults.data(forKey: Key.periodSettings))
            ?? PeriodSettings.default(for: savedProfile?.school.level)
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func saveProfile(_ newProfile: StudentProfile) {
        let levelChanged = profile?.school.level != newProfile.school.level
        profile = newProfile
        defaults.set(try? JSONEncoder().encode(newProfile), forKey: Key.profile)
        // 학교급이 바뀌면 수업 길이 기본값(40/45/50분)도 맞춰 준다.
        if levelChanged {
            savePeriodSettings(.default(for: newProfile.school.level))
        }
        refreshToken += 1
    }

    func setAppearance(_ newValue: Appearance) {
        appearance = newValue
        defaults.set(newValue.rawValue, forKey: Key.appearance)
    }

    func savePeriodSettings(_ newValue: PeriodSettings) {
        periodSettings = newValue
        defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.periodSettings)
    }

    /// 저장된 학교 데이터를 지우고 다시 불러온다.
    func refreshAllData() async {
        await repository.clearCache()
        refreshToken += 1
    }

    func open(_ tab: AppTab) {
        selectedTab = tab
    }

    private static func decode<Value: Decodable>(_ data: Data?) -> Value? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    static let dataSource = "나이스 교육정보 개방 포털 (open.neis.go.kr)"
}
