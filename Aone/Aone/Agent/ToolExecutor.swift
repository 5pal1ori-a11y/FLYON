import Foundation

/// 도구의 표시 이름과 아이콘. (도구 정의 자체는 서버 server/worker.js 에 있다)
enum ToolCatalog {
    static func title(_ name: String) -> String {
        switch name {
        case "list_calendar_events": return "캘린더 확인"
        case "create_calendar_event": return "일정 추가"
        case "list_reminders": return "할 일 확인"
        case "create_reminder": return "할 일 추가"
        case "search_contacts": return "연락처 검색"
        case "compose_email": return "메일 작성"
        case "open_dialer": return "전화 앱 열기"
        case "search_documents": return "문서 검색"
        case "read_document": return "문서 읽기"
        case "create_document": return "문서 작성"
        case "save_memory": return "기억하기"
        case "create_automation": return "자동화 만들기"
        default: return name
        }
    }

    static func symbol(_ name: String) -> String {
        switch name {
        case "list_calendar_events", "create_calendar_event": return "calendar"
        case "list_reminders", "create_reminder": return "checklist"
        case "search_contacts": return "person.crop.circle"
        case "compose_email": return "envelope"
        case "open_dialer": return "phone"
        case "search_documents", "read_document", "create_document": return "doc.text"
        case "save_memory": return "brain"
        case "create_automation": return "clock.arrow.2.circlepath"
        default: return "gearshape"
        }
    }

    /// 실행 전에 사용자 승인이 필요한 도구. (무언가를 바꾸거나 밖으로 내보내는 것)
    static func needsApproval(_ name: String) -> Bool {
        ["create_calendar_event", "create_reminder", "compose_email", "open_dialer", "create_automation"].contains(name)
    }
}

/// 승인 카드에 보여 줄 내용
struct ApprovalRequest: Identifiable, Equatable {
    struct Line: Equatable {
        let label: String
        let value: String
    }

    let id: String          // 도구 호출 id
    let name: String
    let title: String
    let lines: [Line]
    let confirm: String
    /// 한 번 더 확인이 필요한 점 (예: 출처를 알 수 없는 메일 주소)
    var warning: String?
}

struct ToolOutcome {
    var status: ToolCall.Status
    var result: [String: Any]
    var summary: String
    var documentID: UUID?

    static func failed(_ message: String) -> ToolOutcome {
        ToolOutcome(status: .failed, result: ["status": "error", "message": message], summary: message)
    }

    var json: String {
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{\"status\":\"error\"}" }
        return text
    }
}

/// AI 가 요청한 도구를 기기에서 실제로 실행한다.
@MainActor
final class ToolExecutor {
    private let store: AppStore
    private let device = DeviceServices.shared

    init(store: AppStore) {
        self.store = store
    }

    // MARK: 날짜

    static func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        let value = text.trimmingCharacters(in: .whitespaces)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    static func display(_ date: Date, allDay: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = allDay ? "M월 d일 (E)" : "M월 d일 (E) a h:mm"
        return formatter.string(from: date)
    }

    private static func wire(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.string(from: date)
    }

    // MARK: 승인 카드

    func approval(for call: ToolCall) -> ApprovalRequest? {
        guard ToolCatalog.needsApproval(call.name) else { return nil }
        let args = call.arguments
        var lines: [ApprovalRequest.Line] = []
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { lines.append(.init(label: label, value: value)) }
        }
        switch call.name {
        case "create_calendar_event":
            add("제목", args["title"]?.text)
            add("시작", Self.parseDate(args["start"]?.text).map { Self.display($0) } ?? args["start"]?.text)
            add("길이", "\(args["duration_minutes"]?.int ?? 60)분")
            add("장소", args["location"]?.text)
            add("메모", args["notes"]?.text)
            return ApprovalRequest(id: call.id, name: call.name, title: "캘린더에 일정을 추가할까요?", lines: lines, confirm: "추가")
        case "create_reminder":
            add("할 일", args["title"]?.text)
            add("기한", Self.parseDate(args["due"]?.text).map { Self.display($0) })
            add("메모", args["notes"]?.text)
            return ApprovalRequest(id: call.id, name: call.name, title: "미리 알림에 할 일을 추가할까요?", lines: lines, confirm: "추가")
        case "compose_email":
            add("받는 사람", args["to"]?.text)
            add("제목", args["subject"]?.text)
            add("내용", args["body"]?.text)
            return ApprovalRequest(id: call.id, name: call.name, title: "이 내용으로 메일 작성 화면을 열까요?", lines: lines, confirm: "메일 열기")
        case "open_dialer":
            add("이름", args["name"]?.text)
            add("번호", args["number"]?.text)
            return ApprovalRequest(id: call.id, name: call.name, title: "전화 앱을 열까요? 통화는 직접 하셔야 해요.", lines: lines, confirm: "전화 앱 열기")
        case "create_automation":
            let draft = automation(from: args)
            add("이름", draft?.title)
            add("할 일", draft?.prompt)
            add("시간", draft?.scheduleText)
            return ApprovalRequest(id: call.id, name: call.name, title: "이 자동화를 만들까요?", lines: lines, confirm: "만들기")
        default:
            return nil
        }
    }

    private func automation(from args: JSONValue) -> Automation? {
        guard let title = args["title"]?.text, let prompt = args["prompt"]?.text,
              let hour = args["hour"]?.int, (0...23).contains(hour) else { return nil }
        let minute = min(59, max(0, args["minute"]?.int ?? 0))
        let weekdays = Array(Set((args["weekdays"]?.list ?? []).compactMap(\.int).filter { (1...7).contains($0) })).sorted()
        return Automation(title: String(title.prefix(40)), prompt: String(prompt.prefix(500)), hour: hour, minute: minute, weekdays: weekdays)
    }

    // MARK: 실행

    /// 승인이 끝난 도구를 실행한다. 메일 작성 화면은 `presentMail` 로 띄우고 결과를 기다린다.
    func execute(_ call: ToolCall, presentMail: (MailDraft) async -> MailOutcome) async -> ToolOutcome {
        let args = call.arguments
        do {
            switch call.name {
            case "list_calendar_events":
                guard let start = Self.parseDate(args["start"]?.text) else { return .failed("조회할 날짜를 이해하지 못했어요.") }
                var end = Self.parseDate(args["end"]?.text) ?? start.addingTimeInterval(86400)
                if end <= start { end = start.addingTimeInterval(86400) }
                let events = try await device.listEvents(from: start, to: end)
                let list: [[String: Any]] = events.map { event in
                    var item: [String: Any] = ["title": event.title, "start": Self.wire(event.start), "end": Self.wire(event.end), "all_day": event.isAllDay]
                    if let location = event.location, !location.isEmpty { item["location"] = location }
                    return item
                }
                return ToolOutcome(status: .done, result: ["status": "ok", "count": list.count, "events": list],
                                   summary: list.isEmpty ? "해당 기간에 일정이 없어요" : "일정 \(list.count)개를 확인했어요")

            case "create_calendar_event":
                guard let title = args["title"]?.text else { return .failed("일정 제목이 없어요.") }
                guard let start = Self.parseDate(args["start"]?.text) else { return .failed("일정 시간을 이해하지 못했어요.") }
                try await device.createEvent(title: title, start: start, minutes: args["duration_minutes"]?.int ?? 60,
                                             location: args["location"]?.text, notes: args["notes"]?.text)
                return ToolOutcome(status: .done, result: ["status": "created", "title": title, "start": Self.wire(start)],
                                   summary: "\(Self.display(start)) '\(title)' 일정을 추가했어요")

            case "list_reminders":
                let reminders = try await device.listReminders()
                let list: [[String: Any]] = reminders.map { reminder in
                    var item: [String: Any] = ["title": reminder.title]
                    if let due = reminder.due { item["due"] = Self.wire(due) }
                    return item
                }
                return ToolOutcome(status: .done, result: ["status": "ok", "count": list.count, "reminders": list],
                                   summary: list.isEmpty ? "남은 할 일이 없어요" : "할 일 \(list.count)개를 확인했어요")

            case "create_reminder":
                guard let title = args["title"]?.text else { return .failed("할 일 내용이 없어요.") }
                let due = Self.parseDate(args["due"]?.text)
                try await device.createReminder(title: title, due: due, notes: args["notes"]?.text)
                var result: [String: Any] = ["status": "created", "title": title]
                if let due { result["due"] = Self.wire(due) }
                return ToolOutcome(status: .done, result: result, summary: "'\(title)' 할 일을 추가했어요")

            case "search_contacts":
                guard let query = args["query"]?.text else { return .failed("찾을 이름이 없어요.") }
                let contacts = try await device.searchContacts(query)
                let list: [[String: Any]] = contacts.map { ["name": $0.name, "phones": $0.phones, "emails": $0.emails] }
                return ToolOutcome(status: .done, result: ["status": "ok", "count": list.count, "contacts": list],
                                   summary: list.isEmpty ? "'\(query)' 연락처를 찾지 못했어요" : "'\(query)' 연락처 \(list.count)명을 찾았어요")

            case "compose_email":
                guard let to = args["to"]?.text, to.contains("@") else { return .failed("받는 사람의 이메일 주소가 없어요.") }
                guard MailComposer.canSend else {
                    return .failed("이 iPhone의 메일 앱에 계정이 설정되어 있지 않아 메일 작성 화면을 열 수 없어요.")
                }
                let draft = MailDraft(to: to, subject: args["subject"]?.text ?? "", body: args["body"]?.text ?? "")
                switch await presentMail(draft) {
                case .sent:
                    return ToolOutcome(status: .done, result: ["status": "sent", "to": to, "note": "The user pressed send in Mail. Delivery is handled by the Mail app."],
                                       summary: "\(to) 님에게 메일을 보냈어요")
                case .saved:
                    return ToolOutcome(status: .done, result: ["status": "saved_as_draft", "to": to], summary: "메일을 임시 저장했어요 (보내지 않음)")
                case .cancelled:
                    return ToolOutcome(status: .denied, result: ["status": "cancelled", "message": "The user closed the mail composer without sending."], summary: "메일을 보내지 않고 닫았어요")
                case .failed:
                    return .failed("메일을 보내지 못했어요.")
                }

            case "open_dialer":
                guard let number = args["number"]?.text else { return .failed("전화번호가 없어요.") }
                guard await device.openDialer(number) else { return .failed("이 기기에서는 전화 앱을 열 수 없어요.") }
                return ToolOutcome(status: .done, result: ["status": "dialer_opened", "number": number, "note": "Only the phone app was opened. The user makes the call. The outcome of the call is unknown."],
                                   summary: "\(number) 번호로 전화 앱을 열었어요")

            case "search_documents":
                let found = store.searchDocuments(args["query"]?.text ?? "")
                let needle = (args["query"]?.text ?? "").lowercased().split(separator: " ").first.map(String.init)
                let list: [[String: Any]] = found.prefix(8).map { document in
                    ["id": document.id.uuidString, "title": document.title, "type": document.kindLabel,
                     "characters": document.text.count, "snippet": Self.snippet(document.text, around: needle)]
                }
                return ToolOutcome(status: .done, result: ["status": "ok", "count": list.count, "documents": list],
                                   summary: list.isEmpty ? "맞는 문서를 찾지 못했어요" : "문서 \(list.count)개를 찾았어요")

            case "read_document":
                guard let id = args["id"]?.text.flatMap({ UUID(uuidString: $0) }), let document = store.document(id) else {
                    return .failed("그 문서를 찾지 못했어요.")
                }
                let size = 5000
                let total = max(1, Int((Double(document.text.count) / Double(size)).rounded(.up)))
                let part = min(total, max(1, args["part"]?.int ?? 1))
                let text = String(document.text.dropFirst((part - 1) * size).prefix(size))
                return ToolOutcome(status: .done, result: ["status": "ok", "title": document.title, "part": part, "total_parts": total, "text": text],
                                   summary: total > 1 ? "'\(document.title)' \(part)/\(total) 부분을 읽었어요" : "'\(document.title)' 문서를 읽었어요")

            case "create_document":
                guard let title = args["title"]?.text, let content = args["content"]?.text else { return .failed("문서 제목이나 내용이 없어요.") }
                let document = store.addDocument(StoredDocument(title: String(title.prefix(80)), kind: "note", text: content, source: .created))
                return ToolOutcome(status: .done, result: ["status": "created", "id": document.id.uuidString, "title": document.title],
                                   summary: "'\(document.title)' 문서를 만들었어요", documentID: document.id)

            case "save_memory":
                guard let text = args["text"]?.text, store.addMemory(text) else { return .failed("기억할 내용이 없어요.") }
                return ToolOutcome(status: .done, result: ["status": "saved"], summary: "기억했어요: \(text)")

            case "create_automation":
                guard let automation = automation(from: args) else { return .failed("자동화 시간이나 내용을 이해하지 못했어요.") }
                guard await Notifier.shared.requestPermission() else {
                    return .failed("알림 권한이 없어 자동화를 만들 수 없어요. iPhone 설정에서 AONE 알림을 허용해 주세요.")
                }
                store.automations.insert(automation, at: 0)
                await Notifier.shared.schedule(automation)
                return ToolOutcome(status: .done, result: ["status": "created", "title": automation.title, "schedule": automation.scheduleText,
                                                           "note": "At that time the user gets a notification; the task runs when they tap it."],
                                   summary: "'\(automation.title)' 자동화를 만들었어요 (\(automation.scheduleText))")

            default:
                return .failed("지원하지 않는 작업이에요.")
            }
        } catch let error as DeviceError {
            return .failed(error.message)
        } catch {
            return .failed("작업을 실행하지 못했어요.")
        }
    }

    private static func snippet(_ text: String, around needle: String?) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        if let needle, !needle.isEmpty, let range = flat.lowercased().range(of: needle) {
            let offset = flat.lowercased().distance(from: flat.lowercased().startIndex, to: range.lowerBound)
            let start = max(0, offset - 60)
            return String(flat.dropFirst(start).prefix(200))
        }
        return String(flat.prefix(200))
    }
}
