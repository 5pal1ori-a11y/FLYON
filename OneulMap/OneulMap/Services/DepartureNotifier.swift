import Foundation
import UserNotifications

/// 출발 시각 로컬 알림. 서버 푸시가 아니라 기기에서 예약한다.
/// 출발 시각은 앱에서 일정을 새로 고친 시점의 교통 상황으로 계산한 값이다.
enum DepartureNotifier {
    private static let prefix = "depart-"

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isAllowed() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    /// 기존 출발 알림을 지우고 주어진 일정으로 다시 예약한다. 예약한 개수를 돌려준다.
    @discardableResult
    static func reschedule(for events: [DayEvent]) async -> Int {
        await cancelAll()
        guard await isAllowed() else { return 0 }
        let center = UNUserNotificationCenter.current()
        var count = 0
        for event in events {
            guard let leaveAt = event.leaveAt, let travelTime = event.travelTime else { continue }
            let delay = leaveAt.timeIntervalSinceNow
            guard delay > 60 else { continue }

            let content = UNMutableNotificationContent()
            content.title = "지금 출발하세요"
            content.body = "\(event.title) · \(Format.clock(event.start)) 시작, 이동 약 \(Format.duration(travelTime))"
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let request = UNNotificationRequest(identifier: prefix + event.id, content: content, trigger: trigger)
            if (try? await center.add(request)) != nil { count += 1 }
        }
        return count
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}
