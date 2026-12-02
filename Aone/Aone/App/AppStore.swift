import Foundation
import SwiftUI

/// 앱 전체 상태와 저장. 모든 기록은 기기 안 파일에만 둔다. (서버 계정 없음)
@MainActor
final class AppStore: ObservableObject {
    @Published var conversations: [Conversation] = [] { didSet { scheduleSave() } }
    @Published var memories: [MemoryItem] = [] { didSet { scheduleSave() } }
    @Published var documents: [StoredDocument] = [] { didSet { scheduleSave() } }
    @Published var automations: [Automation] = [] { didSet { scheduleSave() } }
    @Published var settings = AppSettings() { didSet { scheduleSave() } }

    // 화면 상태 (저장하지 않음)
    @Published var tab: AppTab = .chat
    @Published var currentConversationID: UUID?
    @Published var chatRequest: ChatRequest?

    private struct SaveFile: Codable {
        var conversations: [Conversation]
        var memories: [MemoryItem]
        var documents: [StoredDocument]
        var automations: [Automation]
        var settings: AppSettings
    }

    private var saveTask: Task<Void, Never>?
    private var loaded = false
    private let persist: Bool

    init() {
        persist = !DebugShot.isActive
        if DebugShot.isActive {
            DebugShot.fill(self)
        } else {
            load()
        }
        loaded = true
    }

    // MARK: 저장

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("aone-data.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(SaveFile.self, from: data) else { return }
        conversations = file.conversations
        memories = file.memories
        documents = file.documents
        automations = file.automations
        settings = file.settings
    }

    private func scheduleSave() {
        guard loaded, persist else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard loaded, persist else { return }
        let file = SaveFile(conversations: conversations, memories: memories, documents: documents, automations: automations, settings: settings)
        let url = Self.fileURL
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(file) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // 기기가 잠겨 있을 때는 읽을 수 없게 보호한다.
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }

    // MARK: 대화

    func conversation(_ id: UUID?) -> Conversation? {
        guard let id else { return nil }
        return conversations.first { $0.id == id }
    }

    @discardableResult
    func newConversation(title: String? = nil) -> UUID {
        var conversation = Conversation()
        if let title, !title.isEmpty {
            conversation.title = title
            conversation.titleGenerated = true
        }
        conversations.insert(conversation, at: 0)
        currentConversationID = conversation.id
        return conversation.id
    }

    func update(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        var conversation = conversations[index]
        change(&conversation)
        conversation.updatedAt = Date()
        conversations[index] = conversation
    }

    func deleteConversation(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if currentConversationID == id { currentConversationID = nil }
    }

    /// 글이 하나도 없는 빈 대화는 목록에 남기지 않는다.
    func removeEmptyConversations(except keep: UUID? = nil) {
        conversations.removeAll { $0.items.isEmpty && $0.id != keep }
    }

    func searchConversations(_ query: String) -> [Conversation] {
        let sorted = conversations.filter { !$0.items.isEmpty }.sorted { $0.updatedAt > $1.updatedAt }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return sorted }
        return sorted.filter { conversation in
            conversation.title.lowercased().contains(needle)
                || conversation.items.contains { $0.text.lowercased().contains(needle) }
        }
    }

    // MARK: 메모리

    func addMemory(_ text: String) -> Bool {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !trimmed.isEmpty else { return false }
        if memories.contains(where: { $0.text == trimmed }) { return true }
        memories.insert(MemoryItem(text: trimmed), at: 0)
        if memories.count > 40 { memories = Array(memories.prefix(40)) }
        return true
    }

    /// 서버로 함께 보내는 기억. 이름 설정도 포함한다.
    var memoryLines: [String] {
        var lines: [String] = []
        let name = settings.userName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { lines.append("사용자 이름: \(name)") }
        lines.append(contentsOf: memories.map(\.text))
        return lines
    }

    // MARK: 문서

    func document(_ id: UUID?) -> StoredDocument? {
        guard let id else { return nil }
        return documents.first { $0.id == id }
    }

    @discardableResult
    func addDocument(_ document: StoredDocument) -> StoredDocument {
        documents.insert(document, at: 0)
        return document
    }

    func updateDocument(_ id: UUID, _ change: (inout StoredDocument) -> Void) {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        var document = documents[index]
        change(&document)
        document.updatedAt = Date()
        documents[index] = document
    }

    func searchDocuments(_ query: String, kind: String? = nil) -> [StoredDocument] {
        var list = documents
        if let kind { list = list.filter { $0.kind == kind } }
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { document in
            let title = document.title.lowercased()
            let text = document.text.lowercased()
            return words.allSatisfy { title.contains($0) || text.contains($0) }
        }
    }

    // MARK: 자동화

    func automation(_ id: UUID?) -> Automation? {
        guard let id else { return nil }
        return automations.first { $0.id == id }
    }

    func updateAutomation(_ id: UUID, _ change: (inout Automation) -> Void) {
        guard let index = automations.firstIndex(where: { $0.id == id }) else { return }
        var automation = automations[index]
        change(&automation)
        automations[index] = automation
    }

    // MARK: 최근 작업

    struct RecentTask: Identifiable {
        let id: String
        let name: String
        let summary: String
        let date: Date
        let conversationID: UUID
    }

    var recentTasks: [RecentTask] {
        var tasks: [RecentTask] = []
        for conversation in conversations {
            for item in conversation.items {
                for call in item.toolCalls where call.status == .done {
                    tasks.append(RecentTask(id: "\(item.id)-\(call.id)", name: call.name, summary: call.summary ?? ToolCatalog.title(call.name), date: item.date, conversationID: conversation.id))
                }
            }
        }
        return Array(tasks.sorted { $0.date > $1.date }.prefix(3))
    }

    // MARK: 전체 삭제

    func eraseAll() {
        conversations = []
        memories = []
        documents = []
        automations = []
        let consented = settings.consented
        settings = AppSettings()
        settings.consented = consented
        currentConversationID = nil
        Notifier.cancelAll()
        saveNow()
    }
}
