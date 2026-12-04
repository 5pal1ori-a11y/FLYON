import EventKit
import Foundation

// 기기에서 실행하는 도구: 캘린더, 미리알림. (기억 저장은 AppModel 이 처리한다.)
// 데이터를 바꾸는 도구는 needsApproval 에 들어 있고, 사용자가 승인 화면에서 승인한 뒤에만 실행된다.
// 이 판단은 서버나 모델의 응답이 아니라 이 파일의 목록으로 한다.

struct DeviceOutcome {
    /// ok | error | rejected | unavailable
    let status: String
    /// 모델에게 돌려줄 결과(JSON 문자열)
    let content: String
    /// 진행 화면에 보여 줄 한 줄
    let detail: String

    static func error(_ message: String) -> DeviceOutcome {
        DeviceOutcome(status: "error", content: message, detail: message)
    }
    static func unavailable(_ message: String) -> DeviceOutcome {
        DeviceOutcome(status: "unavailable", content: message, detail: message)
    }
    static let rejected = DeviceOutcome(status: "rejected", content: "", detail: "승인하지 않음")
}

enum DeviceTools {
    static let approvalRequired: Set<String> = ["calendar_create_event", "reminder_create", "memory_save"]

    static func needsApproval(_ name: String) -> Bool { approvalRequired.contains(name) }

    private static let store = EKEventStore()

    // MARK: 권한

    static var calendarAuthorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var remindersAuthorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    static var calendarDenied: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .denied || status == .restricted || status == .writeOnly
    }
    static var remindersDenied: Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        return status == .denied || status == .restricted
    }

    static func requestCalendarAccess() async -> Bool {
        if calendarAuthorized { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    static func requestRemindersAccess() async -> Bool {
        if remindersAuthorized { return true }
        return (try? await store.requestFullAccessToReminders()) ?? false
    }

    // MARK: 날짜

    /// 모델이 넘긴 현지 시각 문자열을 해석한다. 예: 2026-12-05T15:00, 2026-12-05 15:00:00, 2026-12-05
    static func parseDate(_ raw: Any?) -> Date? {
        guard let text = (raw as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    static func display(_ date: Date, allDay: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = allDay ? "yyyy년 M월 d일 (E)" : "yyyy년 M월 d일 (E) a h:mm"
        return formatter.string(from: date)
    }

    private static func isoLocal(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.string(from: date)
    }

    private static func json(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func text(_ value: Any?) -> String {
        ((value as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 승인 화면 내용 (실제 실행 인자로 만든다)

    static func approvalRequest(for call: DeviceCall) -> ApprovalRequest? {
        let args = call.arguments
        switch call.name {
        case "calendar_create_event":
            let title = text(args["title"])
            guard !title.isEmpty, let start = parseDate(args["start"]) else { return nil }
            let allDay = (args["all_day"] as? Bool) ?? false
            let end = parseDate(args["end"]) ?? start.addingTimeInterval(3600)
            var fields = [ApprovalField(label: "제목", value: title), ApprovalField(label: "시작", value: display(start, allDay: allDay))]
            fields.append(ApprovalField(label: "종료", value: allDay ? "하루 종일" : display(max(end, start), allDay: false)))
            if !text(args["location"]).isEmpty { fields.append(ApprovalField(label: "장소", value: text(args["location"]))) }
            if !text(args["notes"]).isEmpty { fields.append(ApprovalField(label: "메모", value: text(args["notes"]))) }
            let calendarName = store.defaultCalendarForNewEvents?.title ?? "기본 캘린더"
            return ApprovalRequest(id: call.id, action: "캘린더에 일정 추가", target: "이 iPhone 의 캘린더 · \(calendarName)", changes: fields,
                                   outcome: "새 일정 1개가 추가됩니다. 기존 일정은 바뀌지 않습니다.",
                                   reversibility: "추가한 뒤 캘린더 앱에서 직접 지울 수 있습니다.")
        case "reminder_create":
            let title = text(args["title"])
            guard !title.isEmpty else { return nil }
            var fields = [ApprovalField(label: "할 일", value: title)]
            if let due = parseDate(args["due"]) { fields.append(ApprovalField(label: "기한", value: display(due))) }
            if !text(args["notes"]).isEmpty { fields.append(ApprovalField(label: "메모", value: text(args["notes"]))) }
            let listName = store.defaultCalendarForNewReminders()?.title ?? "기본 목록"
            return ApprovalRequest(id: call.id, action: "미리알림에 할 일 추가", target: "이 iPhone 의 미리알림 · \(listName)", changes: fields,
                                   outcome: "새 할 일 1개가 추가됩니다. 기존 할 일은 바뀌지 않습니다.",
                                   reversibility: "추가한 뒤 미리알림 앱에서 직접 지울 수 있습니다.")
        case "memory_save":
            let content = text(args["content"])
            guard !content.isEmpty else { return nil }
            return ApprovalRequest(id: call.id, action: "기억에 저장", target: "이 iPhone 안의 Next AI 기억", changes: [ApprovalField(label: "저장할 내용", value: content)],
                                   outcome: "앞으로의 답변에 이 내용이 참고됩니다. 답변을 만들 때 서버로 함께 전송됩니다.",
                                   reversibility: "메뉴 > 기억에서 언제든 고치거나 지울 수 있습니다.")
        default:
            return nil
        }
    }

    // MARK: 실행

    static func execute(_ call: DeviceCall, calendarEnabled: Bool, remindersEnabled: Bool) async -> DeviceOutcome {
        switch call.name {
        case "calendar_list_events", "calendar_create_event":
            guard calendarEnabled, calendarAuthorized else {
                return .unavailable("캘린더 연결이 꺼져 있습니다")
            }
            return call.name == "calendar_list_events" ? listEvents(call.arguments) : createEvent(call.arguments)
        case "reminders_list", "reminder_create":
            guard remindersEnabled, remindersAuthorized else {
                return .unavailable("미리알림 연결이 꺼져 있습니다")
            }
            return call.name == "reminders_list" ? await listReminders() : createReminder(call.arguments)
        default:
            return .error("이 기기에서 실행할 수 없는 작업입니다")
        }
    }

    private static func listEvents(_ args: [String: Any]) -> DeviceOutcome {
        guard let start = parseDate(args["start"]) else { return .error("조회할 기간을 해석하지 못했습니다") }
        var end = parseDate(args["end"]) ?? start.addingTimeInterval(86_400)
        if end <= start { end = start.addingTimeInterval(86_400) }
        if end.timeIntervalSince(start) > 366 * 86_400 { end = start.addingTimeInterval(366 * 86_400) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        let items: [[String: Any]] = events.prefix(60).map { event in
            var item: [String: Any] = [
                "title": event.title ?? "(제목 없음)",
                "start": isoLocal(event.startDate),
                "end": isoLocal(event.endDate),
                "all_day": event.isAllDay,
                "calendar": event.calendar?.title ?? "",
            ]
            if let location = event.location, !location.isEmpty { item["location"] = location }
            return item
        }
        let content = json(["count": events.count, "returned": items.count, "events": items])
        return DeviceOutcome(status: "ok", content: content, detail: "일정 \(events.count)건")
    }

    private static func createEvent(_ args: [String: Any]) -> DeviceOutcome {
        let title = text(args["title"])
        guard !title.isEmpty, let start = parseDate(args["start"]) else { return .error("일정 제목이나 시작 시각을 해석하지 못했습니다") }
        guard let calendar = store.defaultCalendarForNewEvents else { return .error("일정을 추가할 기본 캘린더가 없습니다") }
        let allDay = (args["all_day"] as? Bool) ?? false
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = max(parseDate(args["end"]) ?? start.addingTimeInterval(3600), start)
        event.isAllDay = allDay
        if !text(args["location"]).isEmpty { event.location = text(args["location"]) }
        if !text(args["notes"]).isEmpty { event.notes = text(args["notes"]) }
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            return .error("캘린더에 저장하지 못했습니다")
        }
        let content = json(["created": true, "title": title, "start": isoLocal(event.startDate), "end": isoLocal(event.endDate), "calendar": calendar.title])
        return DeviceOutcome(status: "ok", content: content, detail: "추가됨 · \(display(start, allDay: allDay))")
    }

    private static func listReminders() async -> DeviceOutcome {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let reminders: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                continuation.resume(returning: found ?? [])
            }
        }
        let calendar = Calendar.current
        let items: [[String: Any]] = reminders.prefix(80).map { reminder in
            var item: [String: Any] = ["title": reminder.title ?? "(제목 없음)", "list": reminder.calendar?.title ?? ""]
            if let components = reminder.dueDateComponents, let due = calendar.date(from: components) { item["due"] = isoLocal(due) }
            return item
        }
        let content = json(["count": reminders.count, "returned": items.count, "reminders": items])
        return DeviceOutcome(status: "ok", content: content, detail: "할 일 \(reminders.count)건")
    }

    private static func createReminder(_ args: [String: Any]) -> DeviceOutcome {
        let title = text(args["title"])
        guard !title.isEmpty else { return .error("할 일 제목이 비어 있습니다") }
        guard let list = store.defaultCalendarForNewReminders() else { return .error("할 일을 추가할 기본 목록이 없습니다") }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        if !text(args["notes"]).isEmpty { reminder.notes = text(args["notes"]) }
        var detail = "추가됨"
        if let due = parseDate(args["due"]) {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
            detail = "추가됨 · \(display(due))"
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            return .error("미리알림에 저장하지 못했습니다")
        }
        return DeviceOutcome(status: "ok", content: json(["created": true, "title": title, "list": list.title]), detail: detail)
    }
}
