import Foundation
import UserNotifications

/// 로컬 알림 예약.
///
/// 서버 푸시를 쓰지 않는다. 앱을 열 때마다 앞으로 7일 치 알림을 기기 안에서 다시 예약한다.
/// (기기 토큰을 서버에 저장하지 않으므로 개인정보 수집이 없다 — docs/LEGAL.md)
/// 내용은 실제로 받아 온 시간표·급식·일정으로만 만들고, 정보가 없는 날은 알림을 보내지 않는다.
@MainActor
enum NotificationScheduler {
    private static let daysAhead = 7

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isAllowed(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional
    }

    static func reschedule(app: AppState) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        let settings = app.notificationSettings
        guard settings.isAnyEnabled, let profile = app.profile else { return }
        guard isAllowed(await authorizationStatus()) else { return }

        let repository = app.repository
        let now = Date()
        let today = SDCalendar.startOfDay(now)
        // 저녁 알림은 "다음 날" 내용을 쓰므로 하루 더 본다.
        let days = (0...daysAhead).map { SDCalendar.addDays($0, to: today) }

        // 필요한 데이터 모으기 (캐시가 신선하면 네트워크를 쓰지 않는다)
        var timetableByWeek: [String: [TimetableEntry]] = [:]
        if settings.morningTimetable || settings.eveningTimetable {
            for weekStart in Set(days.map { SDCalendar.startOfWeek($0) }) {
                let fetched = try? await repository.timetable(profile: profile, weekStart: weekStart)
                timetableByWeek[SDCalendar.ymd(weekStart)] = fetched?.value ?? []
            }
        }
        var meals: [String: [Meal]] = [:]
        if settings.meal {
            for month in Set(days.map { SDCalendar.startOfMonth($0) }) {
                let fetched = try? await repository.meals(school: profile.school, month: month)
                for meal in fetched?.value ?? [] { meals[meal.date, default: []].append(meal) }
            }
        }
        var schoolEvents: [SchoolEvent] = []
        if settings.exam || settings.schoolEvent {
            for month in Set(days.map { SDCalendar.startOfMonth($0) }) {
                let fetched = try? await repository.events(school: profile.school, month: month)
                schoolEvents += (fetched?.value ?? []).filter { $0.applies(toGrade: profile.grade) }
            }
        }
        if Task.isCancelled { return }

        func periodsText(on day: Date) -> String? {
            let entries = timetableByWeek[SDCalendar.ymd(SDCalendar.startOfWeek(day))] ?? []
            let periods = app.periods(on: day, weekEntries: entries)
            guard !periods.isEmpty else { return nil }
            return periods.map { "\($0.period) \($0.subject)" }.joined(separator: " · ")
        }

        var requests: [UNNotificationRequest] = []
        for day in days.prefix(daysAhead) {
            let ymd = SDCalendar.ymd(day)
            let next = SDCalendar.addDays(1, to: day)
            let nextYMD = SDCalendar.ymd(next)

            // 아침
            if settings.morningTimetable, let text = periodsText(on: day) {
                requests.append(request("timetable", day: day, minutes: settings.morningMinutes, title: "오늘의 시간표", body: text))
            }
            if settings.meal {
                let list = meals[ymd] ?? []
                if let meal = list.first(where: { $0.typeCode == 2 }) ?? list.first, !meal.dishes.isEmpty {
                    let names = meal.dishes.map(\.name)
                    let hasFavorite = names.contains { app.favoriteDishes.contains($0) }
                    requests.append(request(
                        "meal", day: day, minutes: settings.morningMinutes,
                        title: hasFavorite ? "오늘 급식에 좋아하는 메뉴가 나와요" : "오늘의 급식",
                        body: names.joined(separator: ", ")
                    ))
                }
            }
            if settings.customEvent {
                let mine = app.customEvents.filter { $0.date == ymd }
                if !mine.isEmpty {
                    requests.append(request(
                        "custom", day: day, minutes: settings.morningMinutes,
                        title: "오늘 일정", body: mine.map(\.name).joined(separator: ", ")
                    ))
                }
            }

            // 저녁 (다음 날 안내)
            if settings.eveningTimetable, let text = periodsText(on: next) {
                requests.append(request("tomorrow", day: day, minutes: settings.eveningMinutes, title: "내일 시간표", body: text))
            }
            let tomorrowEvents = schoolEvents.filter { $0.date == nextYMD }
            if settings.exam {
                let exams = tomorrowEvents.filter { $0.kind == .exam }
                if !exams.isEmpty {
                    requests.append(request(
                        "exam", day: day, minutes: settings.eveningMinutes,
                        title: "내일 시험이 있어요", body: exams.map(\.name).joined(separator: ", ")
                    ))
                }
            }
            if settings.schoolEvent {
                let others = tomorrowEvents.filter { $0.kind != .exam }
                if !others.isEmpty {
                    requests.append(request(
                        "event", day: day, minutes: settings.eveningMinutes,
                        title: "내일 학교 일정", body: others.map(\.name).joined(separator: ", ")
                    ))
                }
            }
        }

        for item in requests {
            // 이미 지난 시각은 예약하지 않는다.
            guard let trigger = item.trigger as? UNCalendarNotificationTrigger,
                  let fireDate = SDCalendar.calendar.date(from: trigger.dateComponents), fireDate > now else { continue }
            try? await center.add(item)
        }
    }

    private static func request(_ kind: String, day: Date, minutes: Int, title: String, body: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        var components = SDCalendar.calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = minutes / 60
        components.minute = minutes % 60
        components.timeZone = SDCalendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: "sd-\(kind)-\(SDCalendar.ymd(day))", content: content, trigger: trigger)
    }
}
