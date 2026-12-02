import Foundation
import UserNotifications

/// 자동화 알림. 정해진 시간에 기기 안 로컬 알림을 보내고, 알림을 누르면 앱이 그 작업을 실행한다.
/// (iOS 는 앱이 꺼진 상태에서 임의로 작업을 실행하게 두지 않는다. 서버 푸시는 쓰지 않는다.)
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// 사용자가 누른 알림의 자동화 id. RootView 가 읽고 비운다.
    @Published var openedAutomationID: UUID?

    private let center = UNUserNotificationCenter.current()

    func install() {
        center.delegate = self
    }

    func status() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// 알림 권한을 요청한다. 이미 거부했다면 false.
    func requestPermission() async -> Bool {
        let current = await status()
        if current == .authorized || current == .provisional { return true }
        if current == .denied { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    private static func identifiers(for id: UUID) -> [String] {
        (0...7).map { "automation-\(id.uuidString)-\($0)" }
    }

    func cancel(_ id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: Self.identifiers(for: id))
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    /// 자동화의 알림을 다시 등록한다. 꺼져 있으면 지우기만 한다.
    func schedule(_ automation: Automation) async {
        cancel(automation.id)
        guard automation.enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = automation.title
        content.body = "눌러서 AONE이 작업을 실행하게 하세요."
        content.sound = .default
        content.userInfo = ["automation": automation.id.uuidString]

        let days = automation.weekdays.filter { (1...7).contains($0) }
        let slots = days.isEmpty || days.count == 7 ? [0] : days
        for day in slots {
            var components = DateComponents()
            components.hour = automation.hour
            components.minute = automation.minute
            if day != 0 { components.weekday = day }
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "automation-\(automation.id.uuidString)-\(day)", content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    // 앱이 켜져 있을 때도 배너로 보여 준다.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let value = response.notification.request.content.userInfo["automation"] as? String,
              let id = UUID(uuidString: value) else { return }
        await MainActor.run { self.openedAutomationID = id }
    }
}
