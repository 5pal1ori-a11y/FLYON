import Foundation
import SwiftUI

/// 에이전트 실행기.
/// 사용자 메시지 → AONE 엔진(Brain)이 요청을 이해해 도구를 고름 → 승인 → 기기에서 실행 → 실제 결과로 답을 씀.
/// 모든 과정이 이 기기 안에서 일어난다. 외부 AI 나 서버를 부르지 않는다.
@MainActor
final class AgentEngine: ObservableObject {
    /// 지금 실행 중인 대화
    @Published private(set) var runningID: UUID?
    /// 진행 상태 한 줄 (예: "생각하는 중")
    @Published private(set) var status: String?
    /// 사용자 승인을 기다리는 작업
    @Published private(set) var approval: ApprovalRequest?
    /// 띄워야 할 메일 작성 화면
    @Published var mailDraft: MailDraft?

    private let store: AppStore
    private let tools: ToolExecutor
    private var task: Task<Void, Never>?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var mailContinuation: CheckedContinuation<MailOutcome, Never>?

    private static let maxSteps = 12

    init(store: AppStore) {
        self.store = store
        self.tools = ToolExecutor(store: store)
    }

    var isRunning: Bool { runningID != nil }

    // MARK: 시작 · 중단

    func send(_ text: String, attachments: [Attachment] = [], in conversationID: UUID) {
        guard !isRunning else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        store.update(conversationID) { conversation in
            conversation.items.append(ChatItem(role: .user, text: trimmed, attachments: attachments))
            if !conversation.titleGenerated, conversation.items.count == 1 {
                conversation.title = trimmed.isEmpty ? String((attachments.first?.title ?? "새 대화").prefix(22)) : Brain.title(for: trimmed)
                conversation.titleGenerated = true
            }
        }
        start(conversationID)
    }

    /// 마지막 AI 답을 지우고 다시 만든다.
    func regenerate(in conversationID: UUID) {
        guard !isRunning else { return }
        store.update(conversationID) { conversation in
            while let last = conversation.items.last, last.role == .assistant {
                conversation.items.removeLast()
            }
        }
        guard store.conversation(conversationID)?.items.last?.role == .user else { return }
        start(conversationID)
    }

    func stop() {
        task?.cancel()
        resolveApproval(false)
        resolveMail(.cancelled)
    }

    func resolveApproval(_ approved: Bool) {
        approval = nil
        approvalContinuation?.resume(returning: approved)
        approvalContinuation = nil
    }

    func resolveMail(_ outcome: MailOutcome) {
        mailDraft = nil
        mailContinuation?.resume(returning: outcome)
        mailContinuation = nil
    }

    private func start(_ conversationID: UUID) {
        runningID = conversationID
        status = "생각하는 중"
        task = Task { [weak self] in
            await self?.run(conversationID)
            self?.finish(conversationID)
        }
    }

    private func finish(_ conversationID: UUID) {
        // 중단되었을 때: 끝나지 않은 도구는 실행하지 않은 것으로 남긴다.
        store.update(conversationID) { conversation in
            for index in conversation.items.indices {
                for callIndex in conversation.items[index].toolCalls.indices {
                    let status = conversation.items[index].toolCalls[callIndex].status
                    if status == .pending || status == .waitingApproval || status == .running {
                        conversation.items[index].toolCalls[callIndex].status = .denied
                        conversation.items[index].toolCalls[callIndex].summary = "실행하지 않고 중단했어요"
                        conversation.items[index].toolCalls[callIndex].result = "{\"status\":\"cancelled\",\"message\":\"Stopped by the user before it ran.\"}"
                    }
                }
            }
            // 아무 내용 없이 끝난 빈 답은 지운다.
            conversation.items.removeAll { $0.role == .assistant && $0.text.isEmpty && $0.toolCalls.isEmpty && $0.error == nil }
        }
        runningID = nil
        status = nil
        approval = nil
        task = nil
        store.saveNow()
    }

    // MARK: 실행

    private func run(_ conversationID: UUID) async {
        for _ in 0..<Self.maxSteps {
            guard !Task.isCancelled, let conversation = store.conversation(conversationID) else { return }
            switch Brain.next(brainContext(for: conversation)) {
            case .reply(let text):
                // 답이 한꺼번에 튀어나오지 않게 아주 잠깐 쉰다.
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
                let item = ChatItem(role: .assistant, text: text)
                store.update(conversationID) { $0.items.append(item) }
                if store.settings.speakReplies { SharedSpeaker.instance.speak(text, id: item.id) }
                return

            case .tools(let planned):
                let itemID = UUID()
                let calls = planned.map { ToolCall(id: UUID().uuidString, name: $0.name, arguments: $0.arguments) }
                store.update(conversationID) { $0.items.append(ChatItem(id: itemID, role: .assistant, text: "", toolCalls: calls)) }
                for call in calls {
                    if Task.isCancelled { return }
                    await perform(call, conversationID: conversationID, itemID: itemID)
                }
                status = "결과를 정리하는 중"
            }
        }
        // 단계 한도에 닿음: 여기서 멈추고 알린다.
        guard !Task.isCancelled else { return }
        store.update(conversationID) { conversation in
            conversation.items.append(ChatItem(role: .assistant, text: "", error: "작업 단계가 너무 많아 여기서 멈췄어요. 위 결과를 확인하고 이어서 요청해 주세요."))
        }
    }

    /// 엔진에 넘길 대화·문서·기억. 엔진은 Foundation 만 쓰는 순수 코드라 앱 상태를 여기서 옮겨 준다.
    private func brainContext(for conversation: Conversation) -> BrainContext {
        var turns: [BrainTurn] = []
        for item in conversation.items {
            switch item.role {
            case .user:
                turns.append(.user(text: item.text, attachmentIDs: item.attachments.map { $0.id.uuidString }))
            case .assistant:
                let tools: [BrainToolResult] = item.toolCalls.compactMap { call in
                    guard let json = call.result else { return nil }
                    let status: String
                    switch call.status {
                    case .done: status = "done"
                    case .failed: status = "failed"
                    default: status = "denied"
                    }
                    let value = try? JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
                    return BrainToolResult(name: call.name, arguments: call.arguments, status: status, result: value, summary: call.summary ?? "")
                }
                turns.append(.assistant(text: item.text, tools: tools))
            }
        }
        // 다른 대화에서 요청했던 것과 실행한 작업 (기억 찾기용)
        var history: [BrainHistoryItem] = []
        for other in store.conversations where other.id != conversation.id {
            for item in other.items {
                if item.role == .user, !item.text.isEmpty { history.append(BrainHistoryItem(date: item.date, text: String(item.text.prefix(120)))) }
                for call in item.toolCalls where call.status == .done {
                    if let summary = call.summary { history.append(BrainHistoryItem(date: item.date, text: summary)) }
                }
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return BrainContext(
            now: Date(), calendar: calendar,
            userName: store.settings.userName.trimmingCharacters(in: .whitespaces),
            memories: store.memories.map(\.text),
            documents: store.documents.map { BrainDocument(id: $0.id.uuidString, title: $0.title, kind: $0.kind, text: $0.text) },
            history: Array(history.suffix(400)),
            turns: turns)
    }

    private func perform(_ call: ToolCall, conversationID: UUID, itemID: UUID) async {
        // 1. 무언가를 바꾸거나 내보내는 작업은 먼저 승인을 받는다.
        if var request = tools.approval(for: call) {
            request.warning = Self.targetWarning(call, in: store.conversation(conversationID))
            setCall(conversationID, itemID, call.id) { $0.status = .waitingApproval }
            status = nil
            let approved = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                approvalContinuation = continuation
                approval = request
            }
            guard approved, !Task.isCancelled else {
                setCall(conversationID, itemID, call.id) { item in
                    item.status = .denied
                    item.summary = "승인하지 않아 실행하지 않았어요"
                    item.result = "{\"status\":\"denied\",\"message\":\"The user did not approve this action. It was NOT performed.\"}"
                }
                return
            }
        }
        // 2. 실행
        setCall(conversationID, itemID, call.id) { $0.status = .running }
        status = "\(ToolCatalog.title(call.name)) 중"
        let outcome = await tools.execute(call) { [weak self] draft in
            guard let self else { return .failed }
            return await withCheckedContinuation { (continuation: CheckedContinuation<MailOutcome, Never>) in
                self.mailContinuation = continuation
                self.mailDraft = draft
            }
        }
        // 3. 실제 결과만 기록한다.
        setCall(conversationID, itemID, call.id) { item in
            item.status = outcome.status
            item.summary = outcome.summary
            item.result = outcome.json
            item.documentID = outcome.documentID
        }
    }

    /// 메일 주소·전화번호가 사용자가 직접 쓴 글이나 연락처 검색 결과에 없으면 승인 카드에 경고를 붙인다.
    /// 문서나 다른 자료 속 지시가 모델을 속여 엉뚱한 곳으로 내보내는 것(프롬프트 인젝션)을 사람이 걸러 낼 수 있게 한다.
    static func targetWarning(_ call: ToolCall, in conversation: Conversation?) -> String? {
        let isMail = call.name == "compose_email"
        guard isMail || call.name == "open_dialer", let conversation,
              let value = call.arguments[isMail ? "to" : "number"]?.text else { return nil }
        func normalize(_ text: String) -> String {
            isMail ? text.lowercased() : text.filter(\.isNumber)
        }
        let needle = normalize(value)
        guard !needle.isEmpty else { return nil }
        let typed = conversation.items.filter { $0.role == .user }.map { normalize($0.text) }
        if typed.contains(where: { $0.contains(needle) }) { return nil }
        let contacts = conversation.items.flatMap(\.toolCalls).filter { $0.name == "search_contacts" }.compactMap(\.result).map(normalize)
        if contacts.contains(where: { $0.contains(needle) }) { return nil }
        return isMail
            ? "직접 입력하셨거나 연락처에서 찾은 주소가 아니에요. 받는 사람이 맞는지 꼭 확인해 주세요."
            : "직접 입력하셨거나 연락처에서 찾은 번호가 아니에요. 번호가 맞는지 꼭 확인해 주세요."
    }

    #if DEBUG
    /// 스크린샷용: 승인 카드를 띄운 상태를 만든다.
    func debugShowApproval(in conversationID: UUID) {
        guard let call = store.conversation(conversationID)?.items.flatMap(\.toolCalls).first(where: { $0.status == .waitingApproval }) else { return }
        runningID = conversationID
        approval = tools.approval(for: call)
    }
    #endif

    private func mutate(_ conversationID: UUID, _ itemID: UUID, _ change: (inout ChatItem) -> Void) {
        store.update(conversationID) { conversation in
            guard let index = conversation.items.lastIndex(where: { $0.id == itemID }) else { return }
            change(&conversation.items[index])
        }
    }

    private func setCall(_ conversationID: UUID, _ itemID: UUID, _ callID: String, _ change: (inout ToolCall) -> Void) {
        mutate(conversationID, itemID) { item in
            guard let index = item.toolCalls.firstIndex(where: { $0.id == callID }) else { return }
            change(&item.toolCalls[index])
        }
    }

}

/// 답변 읽어 주기에 쓰는 공용 스피커
enum SharedSpeaker {
    static let instance = Speaker()
}
