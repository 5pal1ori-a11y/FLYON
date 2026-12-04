import Foundation
import SwiftUI

/// 첨부하려고 고른 파일. 글자를 꺼내는 동안의 상태를 가진다.
struct PendingFile: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var file: AttachedFile?
    var error: String?

    var isLoading: Bool { file == nil && error == nil }
}

/// 앱 상태와 에이전트 실행. 화면은 이 객체만 본다.
@MainActor
final class AppModel: ObservableObject {
    static let maxFilesPerConversation = 5
    static let maxMemories = 40

    @Published var conversations: [Conversation] = []
    @Published var currentID: UUID?
    @Published var memories: [MemoryItem] = []
    @Published var pendingFiles: [PendingFile] = []
    @Published var isRunning = false
    @Published var approval: ApprovalRequest?
    @Published var limits: Limits?
    @Published var notice: String?

    @Published var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }
    @Published var calendarEnabled: Bool { didSet { defaults.set(calendarEnabled, forKey: "calendarEnabled") } }
    @Published var remindersEnabled: Bool { didSet { defaults.set(remindersEnabled, forKey: "remindersEnabled") } }
    @Published var memoryEnabled: Bool { didSet { defaults.set(memoryEnabled, forKey: "memoryEnabled") } }
    @Published var speakAnswers: Bool { didSet { defaults.set(speakAnswers, forKey: "speakAnswers") } }

    let speaker = Speaker()

    private let defaults = UserDefaults.standard
    private let persistent: Bool
    private var runTask: Task<Void, Never>?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var askedApprovalBefore = false

    /// 서버가 사용 횟수를 세는 데 쓰는 임의 식별자. 광고 식별자나 기기 고유 번호가 아니다.
    let deviceID: String

    init() {
        let stored = UserDefaults.standard
        persistent = !DebugShot.isActive
        if let saved = stored.string(forKey: "deviceID") {
            deviceID = saved
        } else {
            let created = UUID().uuidString.lowercased()
            stored.set(created, forKey: "deviceID")
            deviceID = created
        }
        onboarded = stored.bool(forKey: "onboarded")
        calendarEnabled = stored.bool(forKey: "calendarEnabled")
        remindersEnabled = stored.bool(forKey: "remindersEnabled")
        memoryEnabled = stored.object(forKey: "memoryEnabled") as? Bool ?? true
        speakAnswers = stored.bool(forKey: "speakAnswers")

        if DebugShot.isActive {
            DebugShot.apply(to: self)
        } else {
            conversations = Store.load([Conversation].self, from: "conversations.json") ?? []
            memories = Store.load([MemoryItem].self, from: "memories.json") ?? []
            repairInterruptedTasks()
            // 시스템 설정에서 권한을 끈 경우 연결도 끈다.
            if calendarEnabled && !DeviceTools.calendarAuthorized { calendarEnabled = false }
            if remindersEnabled && !DeviceTools.remindersAuthorized { remindersEnabled = false }
        }
    }

    // MARK: 저장

    func save() {
        guard persistent else { return }
        if !Store.save(conversations, to: "conversations.json") {
            notice = "대화를 기기에 저장하지 못했습니다. 저장 공간을 확인해 주세요."
        }
    }

    private func saveMemories() {
        guard persistent else { return }
        Store.save(memories, to: "memories.json")
    }

    /// 앱이 작업 도중 종료되었으면, 끝나지 않은 작업을 '중단됨'으로 정리한다.
    private func repairInterruptedTasks() {
        for c in conversations.indices {
            for m in conversations[c].messages.indices {
                guard var task = conversations[c].messages[m].task, task.status == .running || task.status == .awaitingApproval else { continue }
                task.status = .cancelled
                task.errorMessage = "앱이 종료되어 작업이 중단되었습니다."
                task.finishedAt = task.finishedAt ?? Date()
                for s in task.steps.indices where task.steps[s].status == .running || task.steps[s].status == .waiting {
                    task.steps[s].status = .failed
                    task.steps[s].detail = "중단됨"
                }
                conversations[c].messages[m].task = task
            }
        }
    }

    // MARK: 대화

    var current: Conversation? {
        guard let currentID else { return nil }
        return conversations.first { $0.id == currentID }
    }

    var sortedConversations: [Conversation] {
        conversations.filter { !$0.messages.isEmpty }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func newConversation() {
        guard !isRunning else { return }
        speaker.stop()
        currentID = nil
        pendingFiles = []
    }

    func open(_ id: UUID) {
        guard !isRunning else { return }
        speaker.stop()
        currentID = id
        pendingFiles = []
    }

    func delete(_ id: UUID) {
        guard !(isRunning && id == currentID) else { return }
        conversations.removeAll { $0.id == id }
        if currentID == id { currentID = nil }
        save()
    }

    func deleteAllConversations() {
        stop()
        conversations = []
        currentID = nil
        pendingFiles = []
        if persistent { Store.remove("conversations.json") }
    }

    private func update(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
    }

    private func updateTask(_ conversationID: UUID, _ messageID: UUID, _ change: (inout TaskRun) -> Void) {
        update(conversationID) { conversation in
            guard let index = conversation.messages.firstIndex(where: { $0.id == messageID }) else { return }
            var task = conversation.messages[index].task ?? TaskRun()
            change(&task)
            conversation.messages[index].task = task
        }
    }

    // MARK: 기억

    func addMemory(_ content: String, origin: String = "user") -> Bool {
        let text = content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, memories.count < AppModel.maxMemories else { return false }
        memories.insert(MemoryItem(content: String(text.prefix(300)), origin: origin), at: 0)
        saveMemories()
        return true
    }

    func updateMemory(_ id: UUID, content: String) {
        let text = content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let index = memories.firstIndex(where: { $0.id == id }) else { return }
        memories[index].content = String(text.prefix(300))
        saveMemories()
    }

    func deleteMemory(_ id: UUID) {
        memories.removeAll { $0.id == id }
        saveMemories()
    }

    func deleteAllMemories() {
        memories = []
        if persistent { Store.remove("memories.json") }
    }

    // MARK: 첨부 파일

    var attachmentSlotsLeft: Int {
        AppModel.maxFilesPerConversation - (current?.files.count ?? 0) - pendingFiles.filter { $0.error == nil }.count
    }

    private func beginAttachment(named name: String) -> UUID? {
        guard attachmentSlotsLeft > 0 else {
            notice = "한 대화에는 파일을 \(AppModel.maxFilesPerConversation)개까지 첨부할 수 있습니다."
            return nil
        }
        let pending = PendingFile(name: name)
        pendingFiles.append(pending)
        return pending.id
    }

    private func finishAttachment(_ id: UUID, result: Result<AttachedFile, Error>) {
        guard let index = pendingFiles.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let file):
            pendingFiles[index].file = file
        case .failure(let error):
            pendingFiles[index].error = (error as? ExtractError)?.message ?? AgentAPI.describe(error)
        }
    }

    func attach(urls: [URL]) {
        for url in urls {
            guard let id = beginAttachment(named: url.lastPathComponent) else { return }
            Task {
                do {
                    let file = try await FileExtractor.extract(url: url)
                    finishAttachment(id, result: .success(file))
                } catch {
                    finishAttachment(id, result: .failure(error))
                }
            }
        }
    }

    func attach(imageData: Data, name: String) {
        guard let id = beginAttachment(named: name) else { return }
        Task {
            do {
                let file = try await FileExtractor.extractImage(data: imageData, name: name)
                finishAttachment(id, result: .success(file))
            } catch {
                finishAttachment(id, result: .failure(error))
            }
        }
    }

    func removePending(_ id: UUID) {
        pendingFiles.removeAll { $0.id == id }
    }

    // MARK: 권한 연결

    func setCalendar(_ on: Bool) async {
        if !on { calendarEnabled = false; return }
        if await DeviceTools.requestCalendarAccess() {
            calendarEnabled = true
        } else {
            calendarEnabled = false
            notice = "캘린더 접근이 허용되지 않았습니다. iPhone 설정 > Next AI 에서 캘린더를 '전체 접근'으로 바꿔 주세요."
        }
    }

    func setReminders(_ on: Bool) async {
        if !on { remindersEnabled = false; return }
        if await DeviceTools.requestRemindersAccess() {
            remindersEnabled = true
        } else {
            remindersEnabled = false
            notice = "미리알림 접근이 허용되지 않았습니다. iPhone 설정 > Next AI 에서 미리알림을 허용해 주세요."
        }
    }

    func refreshLimits() async {
        guard persistent else { return }
        if let fresh = try? await AgentAPI.limits(deviceID: deviceID) {
            limits = fresh
        }
    }

    // MARK: 실행

    /// 메시지를 보내고 에이전트를 실행한다.
    func send(_ raw: String) {
        guard !isRunning else { return }
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if pendingFiles.contains(where: { $0.isLoading }) {
            notice = "파일을 읽는 중입니다. 잠시 뒤 다시 보내 주세요."
            return
        }
        let files = pendingFiles.compactMap { $0.file }
        guard !typed.isEmpty || !files.isEmpty else { return }
        let prompt = typed.isEmpty ? "첨부한 파일의 핵심 내용을 정리해 줘." : String(typed.prefix(8000))

        let conversationID: UUID
        if let currentID, conversations.contains(where: { $0.id == currentID }) {
            conversationID = currentID
        } else {
            let created = Conversation()
            conversations.append(created)
            conversationID = created.id
            currentID = created.id
        }

        let reply = ChatMessage(role: .assistant, text: "", task: TaskRun())
        update(conversationID) { conversation in
            conversation.files.append(contentsOf: files)
            conversation.messages.append(ChatMessage(role: .user, text: prompt, attachmentNames: files.map { $0.name }))
            conversation.messages.append(reply)
            conversation.updatedAt = Date()
        }
        pendingFiles = []
        start(conversationID, reply.id)
    }

    /// 실패했거나 중단된 답변을 같은 요청으로 다시 실행한다.
    func retry(_ messageID: UUID) {
        guard !isRunning, let conversationID = currentID, let conversation = current,
              let index = conversation.messages.firstIndex(where: { $0.id == messageID }),
              index == conversation.messages.count - 1, conversation.messages[index].role == .assistant else { return }
        let reply = ChatMessage(role: .assistant, text: "", task: TaskRun())
        update(conversationID) { conversation in
            conversation.messages[index] = reply
            conversation.updatedAt = Date()
        }
        start(conversationID, reply.id)
    }

    func stop() {
        runTask?.cancel()
        resolveApproval(false)
    }

    func resolveApproval(_ approved: Bool) {
        let continuation = approvalContinuation
        approvalContinuation = nil
        approval = nil
        continuation?.resume(returning: approved)
    }

    private func start(_ conversationID: UUID, _ replyID: UUID) {
        speaker.stop()
        isRunning = true
        save()
        runTask = Task { [weak self] in
            guard let self else { return }
            await self.run(conversationID, replyID)
            self.isRunning = false
            self.runTask = nil
            self.save()
        }
    }

    private func requestBody(_ conversationID: UUID, _ replyID: UUID) -> [String: Any] {
        guard let conversation = conversations.first(where: { $0.id == conversationID }) else { return [:] }
        let messages: [[String: Any]] = conversation.messages
            .filter { $0.id != replyID && !$0.text.isEmpty }
            .suffix(20)
            .map { ["role": $0.role.rawValue, "content": $0.text] }
        let files: [[String: Any]] = conversation.files.suffix(AppModel.maxFilesPerConversation).map {
            ["id": $0.id, "name": $0.name, "kind": $0.kind, "text": $0.text, "truncated": $0.truncated]
        }
        var capabilities: [String] = []
        if calendarEnabled && DeviceTools.calendarAuthorized { capabilities.append("calendar") }
        if remindersEnabled && DeviceTools.remindersAuthorized { capabilities.append("reminders") }
        if memoryEnabled { capabilities.append("memory") }
        return [
            "device_id": deviceID,
            "timezone": TimeZone.current.identifier,
            "messages": messages,
            "files": files,
            "memories": memoryEnabled ? memories.map { ["content": $0.content] } : [],
            "capabilities": capabilities,
        ]
    }

    private func finish(_ conversationID: UUID, _ replyID: UUID, status: TaskStatus, message: String? = nil) {
        updateTask(conversationID, replyID) { task in
            task.status = status
            task.errorMessage = message
            task.finishedAt = Date()
            for index in task.steps.indices where task.steps[index].status == .running || task.steps[index].status == .waiting {
                task.steps[index].status = .failed
                task.steps[index].detail = status == .cancelled ? "중단됨" : "완료하지 못함"
            }
        }
        update(conversationID) { $0.updatedAt = Date() }
    }

    private func run(_ conversationID: UUID, _ replyID: UUID) async {
        var resume: [String: Any]?
        while true {
            var body = requestBody(conversationID, replyID)
            if let resume { body["resume"] = resume }
            resume = nil

            var pending: (calls: [DeviceCall], state: [String: Any])?
            var settled = false
            do {
                for try await event in AgentAPI.stream(body: body) {
                    switch event {
                    case .plan(let title, let isTask, let steps):
                        updateTask(conversationID, replyID) { task in
                            task.title = title
                            task.isTask = isTask
                            task.plan = steps
                        }
                        update(conversationID) { conversation in
                            if conversation.messages.filter({ $0.role == .user }).count == 1, !title.isEmpty { conversation.title = title }
                        }
                    case .step(let step):
                        upsertStep(conversationID, replyID, step)
                    case .usage(let remaining, let limit):
                        limits = Limits(dailyLimit: limit, remainingToday: remaining)
                    case .deviceTools(let calls, let state):
                        pending = (calls, state)
                    case .answer(let text, let sources, let verification):
                        update(conversationID) { conversation in
                            guard let index = conversation.messages.firstIndex(where: { $0.id == replyID }) else { return }
                            conversation.messages[index].text = text
                        }
                        updateTask(conversationID, replyID) { task in
                            task.sources = sources
                            task.verification = verification
                        }
                        finish(conversationID, replyID, status: .completed)
                        settled = true
                        if speakAnswers { speaker.speak(text, id: replyID) }
                    case .failure(let message):
                        finish(conversationID, replyID, status: .failed, message: message)
                        settled = true
                    case .done:
                        break
                    }
                }
            } catch {
                if Task.isCancelled {
                    finish(conversationID, replyID, status: .cancelled, message: "작업을 중단했습니다.")
                } else if !settled {
                    finish(conversationID, replyID, status: .failed, message: AgentAPI.describe(error))
                }
                return
            }

            if Task.isCancelled {
                if !settled { finish(conversationID, replyID, status: .cancelled, message: "작업을 중단했습니다.") }
                return
            }
            if let pending {
                let results = await runDeviceTools(pending.calls, conversationID, replyID)
                if Task.isCancelled {
                    finish(conversationID, replyID, status: .cancelled, message: "작업을 중단했습니다.")
                    return
                }
                resume = ["state": pending.state, "tool_results": results]
                continue
            }
            if !settled {
                finish(conversationID, replyID, status: .failed, message: "서버와의 연결이 끊어져 결과를 받지 못했습니다. 다시 시도해 주세요.")
            }
            return
        }
    }

    private func upsertStep(_ conversationID: UUID, _ replyID: UUID, _ step: TaskStep) {
        updateTask(conversationID, replyID) { task in
            if let index = task.steps.firstIndex(where: { $0.id == step.id }) {
                task.steps[index] = step
            } else {
                task.steps.append(step)
            }
        }
    }

    /// 기기 도구를 차례로 실행한다. 데이터를 바꾸는 도구는 사용자 승인을 받은 뒤에만 실행한다.
    private func runDeviceTools(_ calls: [DeviceCall], _ conversationID: UUID, _ replyID: UUID) async -> [[String: Any]] {
        var results: [[String: Any]] = []
        for call in calls {
            if Task.isCancelled { break }
            let needsApproval = DeviceTools.needsApproval(call.name)
            var step = TaskStep(id: call.id, tool: call.name, title: call.title, status: needsApproval ? .waiting : .running, detail: needsApproval ? "승인을 기다리는 중" : "")
            upsertStep(conversationID, replyID, step)

            var outcome: DeviceOutcome
            if needsApproval {
                if let request = DeviceTools.approvalRequest(for: call) {
                    updateTask(conversationID, replyID) { $0.status = .awaitingApproval }
                    let approved = await askApproval(request)
                    updateTask(conversationID, replyID) { $0.status = .running }
                    if Task.isCancelled { break }
                    if approved {
                        step.status = .running
                        step.detail = ""
                        upsertStep(conversationID, replyID, step)
                        outcome = await execute(call)
                    } else {
                        outcome = .rejected
                    }
                } else {
                    outcome = .error("요청 내용을 해석하지 못해 실행하지 않았습니다")
                }
            } else {
                outcome = await execute(call)
            }

            switch outcome.status {
            case "ok": step.status = .done
            case "rejected": step.status = .rejected
            default: step.status = .failed
            }
            step.detail = outcome.detail
            upsertStep(conversationID, replyID, step)
            results.append(["id": call.id, "status": outcome.status, "content": outcome.content])
        }
        return results
    }

    private func execute(_ call: DeviceCall) async -> DeviceOutcome {
        if call.name == "memory_save" {
            let content = (call.arguments["content"] as? String) ?? ""
            guard memoryEnabled else { return .unavailable("기억 기능이 꺼져 있습니다") }
            guard addMemory(content, origin: "suggested") else {
                return .error(memories.count >= AppModel.maxMemories ? "기억이 가득 찼습니다 (\(AppModel.maxMemories)개)" : "저장할 내용이 비어 있습니다")
            }
            return DeviceOutcome(status: "ok", content: "{\"saved\":true}", detail: "저장됨")
        }
        return await DeviceTools.execute(call, calendarEnabled: calendarEnabled, remindersEnabled: remindersEnabled)
    }

    private func askApproval(_ request: ApprovalRequest) async -> Bool {
        if askedApprovalBefore {
            // 앞의 승인 화면이 닫히는 동안 새 화면을 띄우면 표시되지 않는 경우가 있다.
            try? await Task.sleep(nanoseconds: 450_000_000)
        }
        askedApprovalBefore = true
        if Task.isCancelled { return false }
        return await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            approval = request
        }
    }
}
