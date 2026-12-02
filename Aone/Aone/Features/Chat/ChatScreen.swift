import PhotosUI
import SwiftUI

/// 메인 화면. AI 채팅을 중심으로 요청하고, 진행 상황과 결과를 본다.
struct ChatScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var engine: AgentEngine

    @State private var input = ""
    @State private var pending: [Attachment] = []
    @State private var showHistory = false
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var importing = false
    @State private var notice: String?
    @State private var serverOnline: Bool?
    @State private var openDocument: StoredDocument?
    @FocusState private var inputFocused: Bool

    private var conversation: Conversation? { store.conversation(store.currentConversationID) }
    private var isRunningHere: Bool { engine.runningID != nil && engine.runningID == store.currentConversationID }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let conversation, !conversation.items.isEmpty {
                    MessageList(conversation: conversation, isRunning: isRunningHere, openDocument: { openDocument = $0 })
                } else {
                    HomeIntro(serverOnline: serverOnline) { prompt in
                        submit(prompt)
                    }
                }
                if let approval = engine.approval, isRunningHere {
                    ApprovalCard(request: approval)
                        .padding(.horizontal, Theme.gutter)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                InputBar(
                    text: $input, attachments: $pending, focused: $inputFocused,
                    isRunning: isRunningHere, isBusy: engine.isRunning || importing, importing: importing,
                    onSend: { submit(input) }, onStop: { engine.stop() },
                    onPickFile: { showFileImporter = true }, onPickPhoto: { showPhotoPicker = true },
                    onNotice: { notice = $0 })
            }
            .animation(.easeOut(duration: 0.2), value: engine.approval)
            .aoneScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: { Image(systemName: "text.alignleft") }
                        .accessibilityLabel("대화 기록")
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        LogoMark(size: 15)
                        Text("AONE").font(.system(size: 16, weight: .semibold)).tracking(1.5).foregroundStyle(Theme.ink)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("AONE")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { startNew() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("새 대화")
                        .disabled(conversation?.items.isEmpty ?? true)
                }
            }
            .sheet(isPresented: $showHistory) { HistorySheet() }
            .sheet(item: $openDocument) { document in
                NavigationStack { DocumentDetail(documentID: document.id, inSheet: true) }
            }
            .sheet(item: $engine.mailDraft, onDismiss: { engine.resolveMail(.cancelled) }) { draft in
                MailComposer(draft: draft) { outcome in engine.resolveMail(outcome) }
                    .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: DocumentExtractor.importTypes) { result in
                if case .success(let url) = result { importFile(url) }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                if let item { importPhoto(item) }
            }
            .alert("알림", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(notice ?? "")
            }
            .task {
                if DebugShot.isActive { serverOnline = true } else { serverOnline = await AgentAPI.isReachable() }
            }
            .onChange(of: store.chatRequest) { _, request in handle(request) }
            .onAppear {
                handle(store.chatRequest)
                #if DEBUG
                if DebugShot.screen == "chat-approval", let id = store.currentConversationID { engine.debugShowApproval(in: id) }
                #endif
            }
        }
    }

    // MARK: 동작

    private func startNew() {
        guard !engine.isRunning else {
            notice = "작업이 끝난 뒤에 새 대화를 시작할 수 있어요."
            return
        }
        store.currentConversationID = nil
        input = ""
        pending = []
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !pending.isEmpty else { return }
        guard !engine.isRunning else {
            notice = "다른 작업을 실행하는 중이에요. 끝난 뒤에 보내 주세요."
            return
        }
        let id = store.conversation(store.currentConversationID)?.id ?? store.newConversation()
        engine.send(trimmed, attachments: pending, in: id)
        input = ""
        pending = []
        inputFocused = false
    }

    /// 문서 화면·자동화에서 넘어온 요청
    private func handle(_ request: ChatRequest?) {
        guard let request else { return }
        store.chatRequest = nil
        guard !engine.isRunning else {
            notice = "다른 작업을 실행하는 중이라 시작하지 못했어요."
            return
        }
        // 질문이 비어 있으면 문서만 첨부해 두고 사용자가 직접 묻게 한다.
        if request.text.isEmpty {
            store.currentConversationID = nil
            pending = request.attachments
            inputFocused = true
            return
        }
        let id = store.newConversation(title: request.title)
        if let automationID = request.automationID {
            store.updateAutomation(automationID) { automation in
                automation.runs.insert(AutomationRun(conversationID: id), at: 0)
                automation.runs = Array(automation.runs.prefix(20))
            }
        }
        engine.send(request.text, attachments: request.attachments, in: id)
    }

    private func importFile(_ url: URL) {
        importing = true
        Task {
            defer { importing = false }
            do {
                let result = try await DocumentExtractor.extract(url: url)
                attach(title: url.deletingPathExtension().lastPathComponent, result: result)
            } catch {
                notice = (error as? DocumentExtractor.ExtractError)?.message ?? "파일을 읽지 못했어요."
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) {
        importing = true
        Task {
            defer {
                importing = false
                photoItem = nil
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw DocumentExtractor.ExtractError.unreadable }
                let result = try await DocumentExtractor.extract(data: data, fileExtension: "jpg")
                attach(title: "사진 \(Date().formatted(date: .abbreviated, time: .shortened))", result: result)
            } catch {
                notice = (error as? DocumentExtractor.ExtractError)?.message ?? "사진을 읽지 못했어요."
            }
        }
    }

    private func attach(title: String, result: DocumentExtractor.Result) {
        let document = store.addDocument(StoredDocument(title: title, kind: result.kind, text: result.text, source: .imported, note: result.note))
        pending.append(Attachment(id: document.id, title: document.title, kind: document.kind))
        if let note = result.note { notice = note }
    }
}

// MARK: 첫 화면

private struct HomeIntro: View {
    @EnvironmentObject private var store: AppStore
    let serverOnline: Bool?
    let onPick: (String) -> Void

    private struct Suggestion: Identifiable {
        let symbol: String
        let text: String
        var id: String { text }
    }

    private let suggestions = [
        Suggestion(symbol: "calendar", text: "오늘 내 일정 정리해 줘"),
        Suggestion(symbol: "checklist", text: "이번 주에 해야 할 일들을 정리해 줘"),
        Suggestion(symbol: "doc.text", text: "내일 회의 준비 자료를 문서로 만들어 줘"),
        Suggestion(symbol: "clock.arrow.2.circlepath", text: "매일 아침 8시에 일정 요약을 알려 줘"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    LogoMark(size: 34)
                    Text(greeting)
                        .font(.aoneTitle)
                        .foregroundStyle(Theme.ink)
                    Text("말씀하시면 일정, 할 일, 문서, 메일 초안까지 직접 처리합니다.")
                        .font(.aoneCallout)
                        .foregroundStyle(Theme.secondary)
                    statusBadge
                }
                .padding(.top, 36)

                VStack(spacing: 0) {
                    SectionTitle(text: "이렇게 요청해 보세요").padding(.bottom, 4)
                    ForEach(suggestions) { suggestion in
                        Button { onPick(suggestion.text) } label: {
                            ListRow(symbol: suggestion.symbol, title: suggestion.text) {
                                Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Theme.divider)
                    }
                }

                if !store.recentTasks.isEmpty {
                    VStack(spacing: 0) {
                        SectionTitle(text: "최근 작업").padding(.bottom, 4)
                        ForEach(store.recentTasks) { task in
                            Button { store.currentConversationID = task.conversationID } label: {
                                ListRow(symbol: ToolCatalog.symbol(task.name), title: task.summary, subtitle: task.date.relativeText) {
                                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Theme.divider)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var greeting: String {
        let name = store.settings.userName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "무엇을 도와드릴까요?" : "\(name) 님,\n무엇을 도와드릴까요?"
    }

    @ViewBuilder private var statusBadge: some View {
        switch serverOnline {
        case .some(true): StatusBadge(text: "AI 연결됨", tone: .positive)
        case .some(false): StatusBadge(text: "AI 서버에 연결할 수 없음", tone: .negative)
        case .none: StatusBadge(text: "AI 연결 확인 중")
        }
    }
}

// MARK: 대화

private struct MessageList: View {
    @EnvironmentObject private var engine: AgentEngine
    let conversation: Conversation
    let isRunning: Bool
    let openDocument: (StoredDocument) -> Void

    private var lastAssistantID: UUID? {
        guard !isRunning, let last = conversation.items.last, last.role == .assistant else { return nil }
        return last.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(conversation.items) { item in
                        MessageRow(item: item, conversationID: conversation.id, isLast: item.id == lastAssistantID, openDocument: openDocument)
                            .id(item.id)
                    }
                    if isRunning, let status = engine.status {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(status).font(.aoneCallout).foregroundStyle(Theme.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.items.last?.text.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: conversation.items.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: engine.approval) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}

private struct MessageRow: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var engine: AgentEngine
    @ObservedObject private var speaker = SharedSpeaker.instance
    let item: ChatItem
    let conversationID: UUID
    let isLast: Bool
    let openDocument: (StoredDocument) -> Void

    var body: some View {
        switch item.role {
        case .user: userRow
        case .assistant: assistantRow
        }
    }

    private var userRow: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(item.attachments) { attachment in
                Button {
                    if let document = store.document(attachment.id) { openDocument(document) }
                } label: {
                    AttachmentChip(title: attachment.title, kind: attachment.kind)
                }
                .buttonStyle(.plain)
            }
            if !item.text.isEmpty {
                Text(item.text)
                    .font(.aoneBody)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }

    private var assistantRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !item.toolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(item.toolCalls) { call in
                        ToolStepRow(call: call) {
                            if let document = store.document(call.documentID) { openDocument(document) }
                        }
                        if call.id != item.toolCalls.last?.id { Divider().overlay(Theme.divider) }
                    }
                }
                .padding(.horizontal, 14)
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.divider, lineWidth: 1))
            }
            if !item.text.isEmpty {
                Text(Self.rendered(item.text))
                    .font(.aoneBody)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error = item.error {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.negative)
                    Text(error).font(.aoneCallout).foregroundStyle(Theme.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
            }
            if isLast {
                HStack(spacing: 18) {
                    if !item.text.isEmpty {
                        Button { UIPasteboard.general.string = item.text } label: { Image(systemName: "doc.on.doc") }
                            .accessibilityLabel("복사")
                        ShareLink(item: item.text) { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel("공유")
                        Button { speaker.toggle(item.text, id: item.id) } label: {
                            Image(systemName: speaker.speakingID == item.id ? "stop.circle" : "speaker.wave.2")
                        }
                        .accessibilityLabel(speaker.speakingID == item.id ? "읽기 멈춤" : "소리 내어 읽기")
                    }
                    Button { engine.regenerate(in: conversationID) } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("다시 생성")
                }
                .font(.system(size: 15))
                .foregroundStyle(Theme.secondary)
                .padding(.top, 2)
            }
        }
    }

    /// 굵게·기울임 같은 간단한 마크다운만 적용하고 줄바꿈은 그대로 둔다.
    static func rendered(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

struct AttachmentChip: View {
    let title: String
    let kind: String
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: kind == "image" ? "photo" : "doc.text").font(.system(size: 14))
            Text(title).font(.aoneCallout).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .accessibilityLabel("첨부 빼기")
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.divider, lineWidth: 1))
    }
}

/// 도구 실행 한 건의 진행 상태. 서버가 아니라 기기에서 실제로 실행한 결과를 그대로 보여 준다.
private struct ToolStepRow: View {
    let call: ToolCall
    let openDocument: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ToolCatalog.symbol(call.name))
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(ToolCatalog.title(call.name)).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                Text(detail).font(.aoneCaption).foregroundStyle(Theme.secondary)
                if call.documentID != nil, call.status == .done {
                    Button("문서 열기", action: openDocument)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 8)
            statusIcon
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        switch call.status {
        case .pending: return "대기 중"
        case .waitingApproval: return "승인을 기다리는 중"
        case .running: return "실행 중"
        case .done, .denied, .failed: return call.summary ?? ""
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch call.status {
        case .pending, .waitingApproval:
            Image(systemName: "circle.dotted").foregroundStyle(Theme.secondary)
        case .running:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive)
        case .denied:
            Image(systemName: "minus.circle").foregroundStyle(Theme.secondary)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.negative)
        }
    }
}

/// 무언가를 바꾸거나 밖으로 내보내기 전에 받는 승인
private struct ApprovalCard: View {
    @EnvironmentObject private var engine: AgentEngine
    let request: ApprovalRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: ToolCatalog.symbol(request.name)).font(.system(size: 16))
                Text(request.title).font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(request.lines, id: \.label) { line in
                    HStack(alignment: .top, spacing: 12) {
                        Text(line.label).font(.aoneCaption).foregroundStyle(Theme.secondary).frame(width: 62, alignment: .leading)
                        Text(line.value).font(.aoneCallout).foregroundStyle(Theme.ink).lineLimit(6)
                    }
                }
            }
            if let warning = request.warning {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(warning)
                }
                .font(.aoneCaption)
                .foregroundStyle(Theme.negative)
            }
            HStack(spacing: 10) {
                Button("취소") { engine.resolveApproval(false) }.buttonStyle(SecondaryButtonStyle())
                Button(request.confirm) { engine.resolveApproval(true) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.ink.opacity(0.25), lineWidth: 1))
    }
}
