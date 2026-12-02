import Contacts
import EventKit
import Foundation
import MessageUI
import SwiftUI
import UIKit

/// iPhone 에 들어 있는 캘린더·미리 알림·연락처에 접근한다. 모두 기기 안에서 처리된다.
enum DeviceError: Error {
    case denied(String)       // 권한 없음 (무엇의 권한인지)
    case unavailable(String)

    var message: String {
        switch self {
        case .denied(let what): return "\(what) 접근 권한이 없어요. 연결 탭이나 iPhone 설정에서 허용해 주세요."
        case .unavailable(let why): return why
        }
    }
}

struct EventInfo {
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
}

struct ReminderInfo {
    let title: String
    let due: Date?
}

struct ContactInfo {
    let name: String
    let phones: [String]
    let emails: [String]
}

final class DeviceServices {
    static let shared = DeviceServices()

    private let events = EKEventStore()
    private let contacts = CNContactStore()

    // MARK: 권한 상태

    enum Permission {
        case granted, denied, notAsked

        var label: String {
            switch self {
            case .granted: return "허용됨"
            case .denied: return "거부됨"
            case .notAsked: return "허용 필요"
            }
        }
    }

    private static func map(_ status: EKAuthorizationStatus) -> Permission {
        switch status {
        case .fullAccess: return .granted
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    var calendarPermission: Permission { Self.map(EKEventStore.authorizationStatus(for: .event)) }
    var reminderPermission: Permission { Self.map(EKEventStore.authorizationStatus(for: .reminder)) }

    var contactsPermission: Permission {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: return .granted
        case .notDetermined: return .notAsked
        case .denied, .restricted: return .denied
        default: return .granted   // limited 등: 허용된 범위에서 동작
        }
    }

    @discardableResult
    func requestCalendar() async -> Bool {
        if calendarPermission == .granted { return true }
        return (try? await events.requestFullAccessToEvents()) ?? false
    }

    @discardableResult
    func requestReminders() async -> Bool {
        if reminderPermission == .granted { return true }
        return (try? await events.requestFullAccessToReminders()) ?? false
    }

    @discardableResult
    func requestContacts() async -> Bool {
        if contactsPermission == .granted { return true }
        return (try? await contacts.requestAccess(for: .contacts)) ?? false
    }

    // MARK: 캘린더

    func listEvents(from start: Date, to end: Date) async throws -> [EventInfo] {
        guard await requestCalendar() else { throw DeviceError.denied("캘린더") }
        let predicate = events.predicateForEvents(withStart: start, end: end, calendars: nil)
        return events.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(40)
            .map { EventInfo(title: $0.title ?? "(제목 없음)", start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, location: $0.location) }
    }

    func createEvent(title: String, start: Date, minutes: Int, location: String?, notes: String?) async throws {
        guard await requestCalendar() else { throw DeviceError.denied("캘린더") }
        guard let calendar = events.defaultCalendarForNewEvents else {
            throw DeviceError.unavailable("일정을 저장할 기본 캘린더가 없어요. 캘린더 앱에서 캘린더를 먼저 만들어 주세요.")
        }
        let event = EKEvent(eventStore: events)
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(TimeInterval(max(5, minutes) * 60))
        event.location = location
        event.notes = notes
        event.calendar = calendar
        do {
            try events.save(event, span: .thisEvent)
        } catch {
            throw DeviceError.unavailable("캘린더에 저장하지 못했어요.")
        }
    }

    // MARK: 미리 알림

    func listReminders() async throws -> [ReminderInfo] {
        guard await requestReminders() else { throw DeviceError.denied("미리 알림") }
        let predicate = events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let calendar = Calendar.current
        return await withCheckedContinuation { continuation in
            events.fetchReminders(matching: predicate) { reminders in
                let list = (reminders ?? []).prefix(40).map { reminder in
                    ReminderInfo(title: reminder.title ?? "(제목 없음)", due: reminder.dueDateComponents.flatMap { calendar.date(from: $0) })
                }
                continuation.resume(returning: Array(list))
            }
        }
    }

    func createReminder(title: String, due: Date?, notes: String?) async throws {
        guard await requestReminders() else { throw DeviceError.denied("미리 알림") }
        guard let calendar = events.defaultCalendarForNewReminders() else {
            throw DeviceError.unavailable("할 일을 저장할 기본 목록이 없어요. 미리 알림 앱에서 목록을 먼저 만들어 주세요.")
        }
        let reminder = EKReminder(eventStore: events)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = calendar
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        do {
            try events.save(reminder, commit: true)
        } catch {
            throw DeviceError.unavailable("미리 알림에 저장하지 못했어요.")
        }
    }

    // MARK: 연락처

    func searchContacts(_ query: String) async throws -> [ContactInfo] {
        guard await requestContacts() else { throw DeviceError.denied("연락처") }
        let store = contacts
        return try await Task.detached(priority: .userInitiated) { () throws -> [ContactInfo] in
            let keys: [CNKeyDescriptor] = [
                CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactEmailAddressesKey as CNKeyDescriptor,
            ]
            let found: [CNContact]
            do {
                found = try store.unifiedContacts(matching: CNContact.predicateForContacts(matchingName: query), keysToFetch: keys)
            } catch {
                throw DeviceError.unavailable("연락처를 읽지 못했어요.")
            }
            return found.prefix(8).map { contact in
                ContactInfo(
                    name: CNContactFormatter.string(from: contact, style: .fullName) ?? "(이름 없음)",
                    phones: contact.phoneNumbers.map { $0.value.stringValue },
                    emails: contact.emailAddresses.map { $0.value as String })
            }
        }.value
    }

    // MARK: 전화 앱 열기

    @MainActor
    func openDialer(_ number: String) async -> Bool {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        guard digits.count >= 3, let url = URL(string: "tel://\(digits)") else { return false }
        return await UIApplication.shared.open(url)
    }

    @MainActor
    static func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: 메일 작성 화면

struct MailDraft: Identifiable, Equatable {
    let id = UUID()
    let to: String
    let subject: String
    let body: String
}

enum MailOutcome {
    case sent, saved, cancelled, failed
}

/// iPhone 메일 작성 화면. 보내기 버튼은 사용자가 직접 누른다.
struct MailComposer: UIViewControllerRepresentable {
    let draft: MailDraft
    let onFinish: (MailOutcome) -> Void

    static var canSend: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([draft.to])
        controller.setSubject(draft.subject)
        controller.setMessageBody(draft.body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (MailOutcome) -> Void
        private var reported = false

        init(onFinish: @escaping (MailOutcome) -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            guard !reported else { return }
            reported = true
            switch result {
            case .sent: onFinish(.sent)
            case .saved: onFinish(.saved)
            case .cancelled: onFinish(.cancelled)
            default: onFinish(.failed)
            }
        }
    }
}
