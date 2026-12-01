import SwiftUI

/// 앱 전역 상태: 등록한 학교·학생 정보, 화면 설정, 사용자가 직접 입력한 데이터, 탭 이동.
/// 모든 값은 기기(UserDefaults)에만 저장하며 서버로 보내지 않는다.
@MainActor
@Observable
final class AppState {
    private(set) var profile: StudentProfile?
    private(set) var appearance: Appearance
    private(set) var periodSettings: PeriodSettings

    // 사용자가 직접 입력한 데이터
    /// 키: "요일(1=월…5=금)-교시"
    private(set) var timetableEdits: [String: TimetableEdit]
    private(set) var favoriteDishes: Set<String>
    private(set) var dislikedDishes: Set<String>
    private(set) var customEvents: [SchoolEvent]
    private(set) var notificationSettings: NotificationSettings

    var selectedTab: AppTab = .home
    var mealMode: MealMode = .daily
    /// 홈 탭 안에서 열려 있는 화면 (학사 일정, 학교 정보, 알림 설정)
    var homePath: [HomeRoute] = []
    /// 다른 탭에서 커뮤니티의 특정 게시판을 열어 달라고 할 때 (예: 홈의 "급식 이야기")
    var pendingCommunityChannel: String?

    /// 홈에서 사용자가 접어 둔 섹션
    private(set) var collapsedHomeSections: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "home.collapsed.v1") ?? [])

    func toggleHomeSection(_ id: String) {
        if collapsedHomeSections.contains(id) { collapsedHomeSections.remove(id) } else { collapsedHomeSections.insert(id) }
        UserDefaults.standard.set(collapsedHomeSections.sorted(), forKey: "home.collapsed.v1")
    }

    func openCommunity(channel: String?) {
        pendingCommunityChannel = channel
        selectedTab = .community
    }
    /// 값이 바뀌면 각 화면이 데이터를 다시 불러온다.
    private(set) var refreshToken = 0

    @ObservationIgnored let repository = SchoolRepository()
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Key {
        static let profile = "profile.v1"
        static let appearance = "appearance.v1"
        static let periodSettings = "periodSettings.v1"
        static let timetableEdits = "timetableEdits.v1"
        static let favoriteDishes = "favoriteDishes.v1"
        static let dislikedDishes = "dislikedDishes.v1"
        static let customEvents = "customEvents.v1"
        static let notificationSettings = "notificationSettings.v1"
    }

    init() {
        let defaults = UserDefaults.standard
        let savedProfile: StudentProfile? = Self.decode(defaults.data(forKey: Key.profile))
        profile = savedProfile
        appearance = Appearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        periodSettings = Self.decode(defaults.data(forKey: Key.periodSettings))
            ?? PeriodSettings.default(for: savedProfile?.school.level)
        timetableEdits = Self.decode(defaults.data(forKey: Key.timetableEdits)) ?? [:]
        favoriteDishes = Set(defaults.stringArray(forKey: Key.favoriteDishes) ?? [])
        dislikedDishes = Set(defaults.stringArray(forKey: Key.dislikedDishes) ?? [])
        customEvents = Self.decode(defaults.data(forKey: Key.customEvents)) ?? []
        notificationSettings = Self.decode(defaults.data(forKey: Key.notificationSettings)) ?? NotificationSettings()
        applyScreenshotMode()
    }

    /// 스크린샷 모드(디버그 전용)일 때 학교와 시작 화면을 맞춘다. 저장하지는 않는다.
    private func applyScreenshotMode() {
        guard let screen = DebugScreenshot.screen else { return }
        #if DEBUG
        // UI 테스트가 서로 영향을 주지 않도록 직접 입력한 데이터를 비우고 시작한다. (-debugResetUserData 1)
        if UserDefaults.standard.bool(forKey: "debugResetUserData") {
            timetableEdits = [:]
            collapsedHomeSections = []
            customEvents = []
            favoriteDishes = []
            dislikedDishes = []
            for key in [Key.timetableEdits, Key.customEvents, Key.favoriteDishes, Key.dislikedDishes, "timetable.showsWeek", "home.collapsed.v1"] {
                defaults.removeObject(forKey: key)
            }
        }
        #endif
        if DebugScreenshot.isOnboarding {
            profile = nil
            return
        }
        profile = StudentProfile(school: DebugScreenshot.school, grade: 1, classNumber: "1", number: nil)
        periodSettings = .default(for: .high)
        switch screen {
        case "timetable", "timetable-edit", "timetable-share", "timetable-week": selectedTab = .timetable
        case "meal", "meal-monthly": selectedTab = .meal
        case "meal-weekly":
            selectedTab = .meal
            mealMode = .weekly
        case "my": selectedTab = .my
        case "community", "community-feed", "community-channels", "community-popular": selectedTab = .community
        case "schedule", "schedule-add": homePath = [.schedule]
        case "notifications": homePath = [.notifications]
        case "school-info": homePath = [.schoolInfo]
        default: break
        }
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    // MARK: 학교 · 설정

    func saveProfile(_ newProfile: StudentProfile) {
        let levelChanged = profile?.school.level != newProfile.school.level
        let classChanged = profile?.cacheKey != newProfile.cacheKey
        profile = newProfile
        defaults.set(try? JSONEncoder().encode(newProfile), forKey: Key.profile)
        // 학교급이 바뀌면 수업 길이 기본값(40/45/50분)도 맞춰 준다.
        if levelChanged {
            savePeriodSettings(.default(for: newProfile.school.level))
        }
        // 학교·학년·반이 바뀌면 이전 반 기준으로 고친 시간표는 맞지 않으므로 지운다.
        if classChanged, !timetableEdits.isEmpty {
            resetTimetableEdits()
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

    /// 딥링크: schoolday://home | timetable | meal | schedule | my
    func handle(url: URL) {
        guard url.scheme == "schoolday", profile != nil else { return }
        switch url.host {
        case "timetable": selectedTab = .timetable
        case "meal": selectedTab = .meal
        case "community": selectedTab = .community
        case "my": selectedTab = .my
        case "schedule":
            selectedTab = .home
            homePath = [.schedule]
        default:
            selectedTab = .home
            homePath = []
        }
    }

    // MARK: 시간표 직접 수정

    private static func editKey(weekday: Int, period: Int) -> String { "\(weekday)-\(period)" }

    func timetableEdit(weekday: Int, period: Int) -> TimetableEdit? {
        timetableEdits[Self.editKey(weekday: weekday, period: period)]
    }

    func setTimetableEdit(_ edit: TimetableEdit?, weekday: Int, period: Int) {
        timetableEdits[Self.editKey(weekday: weekday, period: period)] = edit
        defaults.set(try? JSONEncoder().encode(timetableEdits), forKey: Key.timetableEdits)
    }

    func resetTimetableEdits() {
        timetableEdits = [:]
        defaults.removeObject(forKey: Key.timetableEdits)
    }

    /// 학교 시간표에 직접 수정한 내용을 덮어쓴 결과.
    /// 그 주에 학교 시간표가 있는데 해당 날짜만 비어 있으면(공휴일·휴업일) 쉬는 날로 보고 수정 내용도 적용하지 않는다.
    func periods(on date: Date, weekEntries: [TimetableEntry]) -> [DisplayPeriod] {
        let weekday = SDCalendar.weekdayIndex(date)
        guard weekday <= 5 else { return [] }
        let ymd = SDCalendar.ymd(date)
        let school = weekEntries.filter { $0.date == ymd }
        if school.isEmpty && !weekEntries.isEmpty { return [] }

        var result: [Int: DisplayPeriod] = [:]
        for entry in school {
            result[entry.period] = DisplayPeriod(
                period: entry.period, subject: entry.subject, memo: "", isEdited: false, colorIndex: nil
            )
        }
        for (key, edit) in timetableEdits {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2, parts[0] == weekday else { continue }
            let original = result[parts[1]]
            let subject = edit.subject.isEmpty ? (original?.subject ?? "") : edit.subject
            guard !subject.isEmpty else { continue }
            result[parts[1]] = DisplayPeriod(
                period: parts[1], subject: subject, memo: edit.memo,
                isEdited: original == nil || subject != original?.subject || edit.startMinutes != nil,
                colorIndex: edit.colorIndex, room: edit.room ?? "",
                customStart: edit.startMinutes, customEnd: edit.endMinutes
            )
        }
        return result.values.sorted { $0.period < $1.period }
    }

    // MARK: 급식 메뉴 표시

    func mark(for dishName: String) -> DishMark {
        if favoriteDishes.contains(dishName) { return .favorite }
        if dislikedDishes.contains(dishName) { return .disliked }
        return .none
    }

    func setMark(_ mark: DishMark, for dishName: String) {
        favoriteDishes.remove(dishName)
        dislikedDishes.remove(dishName)
        switch mark {
        case .favorite: favoriteDishes.insert(dishName)
        case .disliked: dislikedDishes.insert(dishName)
        case .none: break
        }
        defaults.set(favoriteDishes.sorted(), forKey: Key.favoriteDishes)
        defaults.set(dislikedDishes.sorted(), forKey: Key.dislikedDishes)
    }

    // MARK: 직접 등록한 일정

    func addCustomEvent(date: Date, title: String, note: String, kind: EventKind = .personal) {
        let event = SchoolEvent(
            date: SDCalendar.ymd(date), name: title, detail: note,
            dayType: "", excludedGrades: [], customID: UUID(), customKind: kind.rawValue
        )
        customEvents.append(event)
        saveCustomEvents()
    }

    /// 직접 등록한 일정 수정 (같은 id를 유지한다)
    func updateCustomEvent(_ event: SchoolEvent, date: Date, title: String, note: String, kind: EventKind) {
        guard let index = customEvents.firstIndex(where: { $0.id == event.id }) else { return }
        customEvents[index] = SchoolEvent(
            date: SDCalendar.ymd(date), name: title, detail: note,
            dayType: "", excludedGrades: [], customID: event.customID, customKind: kind.rawValue
        )
        saveCustomEvents()
    }

    private func saveCustomEvents() {
        customEvents.sort { ($0.date, $0.name) < ($1.date, $1.name) }
        defaults.set(try? JSONEncoder().encode(customEvents), forKey: Key.customEvents)
    }

    func deleteCustomEvent(_ event: SchoolEvent) {
        customEvents.removeAll { $0.id == event.id }
        defaults.set(try? JSONEncoder().encode(customEvents), forKey: Key.customEvents)
    }

    // MARK: 알림

    func saveNotificationSettings(_ newValue: NotificationSettings) {
        notificationSettings = newValue
        defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.notificationSettings)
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

    /// 운영자 문의 주소. 빌드 설정 SUPPORT_EMAIL 로 넣는다. (커뮤니티 운영에 필수 — docs/LEGAL.md)
    static var supportEmail: String? {
        let value = (Bundle.main.object(forInfoDictionaryKey: "SupportEmail") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}
