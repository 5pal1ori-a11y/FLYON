import Foundation

/// 시뮬레이터 스크린샷용 화면 지정. (.github/workflows/aone-screenshots.yml)
/// 실행 인자 `-screenshotScreen <이름>` 으로 원하는 화면을 예시 기록과 함께 바로 띄운다.
/// 릴리스 빌드에서는 항상 nil 이라 아무 동작도 하지 않는다. 예시 기록은 파일로 저장하지 않는다.
enum DebugShot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }

    static var isActive: Bool { screen != nil }

    @MainActor
    static func fill(_ store: AppStore) {
        guard let screen else { return }
        store.settings.consented = screen != "consent"
        guard screen != "consent" else { return }
        store.settings.userName = "민아"
        store.memories = [
            MemoryItem(text: "회의는 오전 10시 이후를 선호함"),
            MemoryItem(text: "보고서는 한 장 요약을 먼저 받는 것을 좋아함"),
        ]
        let report = StoredDocument(
            title: "11월 매출 요약 보고서", kind: "note",
            text: "# 11월 매출 요약\n\n- 총매출은 전월보다 8% 늘었습니다.\n- 온라인 채널이 전체의 62%를 차지했습니다.\n- 반품률은 2.1%로 소폭 낮아졌습니다.\n\n## 다음 달 할 일\n\n1. 재고 회전이 느린 품목 정리\n2. 연말 프로모션 일정 확정",
            source: .created)
        store.documents = [
            report,
            StoredDocument(title: "임대차 계약서", kind: "pdf", text: "제1조 (목적) 임대인은 아래 부동산을 임차인에게 임대하고 …", source: .imported),
            StoredDocument(title: "2026 매출 데이터", kind: "xlsx", text: "월\t매출\t반품\n10월\t4200\t96\n11월\t4536\t95", source: .imported),
            StoredDocument(title: "회의 메모 사진", kind: "image", text: "12/5 주간 회의\n- 신규 기능 일정 공유\n- 디자인 시안 2차 검토", source: .imported),
        ]
        store.automations = [
            Automation(title: "아침 일정 요약", prompt: "오늘 내 일정과 할 일을 정리해 줘.", hour: 8, minute: 0, weekdays: [2, 3, 4, 5, 6],
                       runs: [AutomationRun(date: Date().addingTimeInterval(-86400))]),
            Automation(title: "주간 회고 문서", prompt: "이번 주 일정과 할 일을 바탕으로 회고 문서를 만들어 줘.", hour: 18, minute: 30, weekdays: [6], enabled: false),
        ]

        var done = ToolCall(id: "c1", name: "list_calendar_events", arguments: .object([:]))
        done.status = .done
        done.summary = "일정 2개를 확인했어요"
        var created = ToolCall(id: "c2", name: "create_document", arguments: .object(["title": .string("11월 매출 요약 보고서")]))
        created.status = .done
        created.summary = "'11월 매출 요약 보고서' 문서를 만들었어요"
        created.documentID = report.id
        var waiting = ToolCall(id: "c3", name: "create_calendar_event", arguments: .object([
            "title": .string("치과 예약"), "start": .string("2026-12-03T15:00:00"), "duration_minutes": .number(60),
        ]))
        waiting.status = screen == "chat-approval" ? .waitingApproval : .done
        waiting.summary = screen == "chat-approval" ? nil : "12월 3일 오후 3:00 '치과 예약' 일정을 추가했어요"

        var conversation = Conversation(title: "내일 일정 정리", titleGenerated: true)
        conversation.items = [
            ChatItem(role: .user, text: "내일 일정 알려 주고, 오후 3시에 치과 예약 일정도 넣어 줘."),
            ChatItem(role: .assistant, text: "", toolCalls: [done, waiting]),
        ]
        if screen != "chat-approval" {
            conversation.items.append(ChatItem(role: .assistant, text: "내일 일정은 2개예요.\n\n- 오전 10:00 주간 회의\n- 오후 1:00 점심 약속\n\n요청하신 **치과 예약**은 오후 3시에 추가했습니다."))
        }
        var second = Conversation(title: "매출 보고서 작성", titleGenerated: true)
        second.updatedAt = Date().addingTimeInterval(-7200)
        second.items = [
            ChatItem(role: .user, text: "2026 매출 데이터를 분석해서 보고서를 만들어 줘.", date: Date().addingTimeInterval(-7200)),
            ChatItem(role: .assistant, text: "보고서를 문서 보관함에 저장했습니다.", toolCalls: [created], date: Date().addingTimeInterval(-7200)),
        ]
        store.conversations = [conversation, second]

        switch screen {
        case "chat", "chat-approval": store.currentConversationID = conversation.id
        case "documents", "document": store.tab = .documents
        case "automations": store.tab = .automations
        case "integrations": store.tab = .integrations
        case "settings": store.tab = .settings
        default: break
        }
    }
}
