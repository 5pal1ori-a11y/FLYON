import SwiftUI

struct ChatEntry: Identifiable {
    enum Kind {
        case user(String)
        case photo(UIImage)
        case assistant(AgentResult)
        case text(String)
        case failure(String)
    }
    let id = UUID()
    let kind: Kind
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var entries: [ChatEntry] = []
    @Published var isSending = false
    @Published var isLoadingHistory = false
    @Published var historyError: APIError?
    @Published var usage: AIUsage?

    private(set) var conversationId: Int?
    private var lastFailedText: String?

    struct StartBody: Encodable { let message: String; let source: String }
    struct MessageBody: Encodable { let content: String; let source: String }

    func load(conversationId: Int) async {
        self.conversationId = conversationId
        isLoadingHistory = true
        historyError = nil
        defer { isLoadingHistory = false }
        do {
            let conversation: Conversation = try await APIClient.shared.get("/ai/conversations/\(conversationId)")
            entries = (conversation.messages ?? []).map(Self.entry(for:))
        } catch let error as APIError {
            historyError = error
        } catch {}
    }

    private static func entry(for message: ChatMessage) -> ChatEntry {
        if message.role == "user" { return ChatEntry(kind: .user(message.content)) }
        if let payload = message.payload { return ChatEntry(kind: .assistant(payload)) }
        return ChatEntry(kind: .text(message.content))
    }

    func send(_ raw: String, source: String = "text") async {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !text.isEmpty, !isSending else { return }
        entries.append(ChatEntry(kind: .user(text)))
        await request(text, source: source)
    }

    func retry() async {
        guard let text = lastFailedText, !isSending else { return }
        if case .failure = entries.last?.kind { entries.removeLast() }
        await request(text, source: "text")
    }

    var canRetry: Bool { lastFailedText != nil }

    private func request(_ text: String, source: String) async {
        isSending = true
        defer { isSending = false }
        do {
            let messages: [ChatMessage]
            if let conversationId {
                let response: MessagesResponse = try await APIClient.shared.post(
                    "/ai/conversations/\(conversationId)/messages", body: MessageBody(content: text, source: source))
                messages = response.messages
            } else {
                let conversation: Conversation = try await APIClient.shared.post(
                    "/ai/conversations", body: StartBody(message: text, source: source))
                conversationId = conversation.id
                messages = conversation.messages ?? []
            }
            lastFailedText = nil
            if let reply = messages.last(where: { $0.role == "assistant" }) {
                entries.append(Self.entry(for: reply))
                if let usage = reply.payload?.usage { self.usage = usage }
                Haptics.tap()
            } else {
                entries.append(ChatEntry(kind: .failure("답변을 받지 못했어요. 다시 시도해 주세요.")))
                lastFailedText = text
            }
        } catch let error as APIError {
            entries.append(ChatEntry(kind: .failure(error.message)))
            lastFailedText = error.code == "quota_exceeded" ? nil : text
        } catch {}
    }

    func sendPhoto(_ image: UIImage) async {
        guard !isSending else { return }
        entries.append(ChatEntry(kind: .photo(image)))
        isSending = true
        defer { isSending = false }
        do {
            let result = try await ImageSearch.search(image: image)
            entries.append(ChatEntry(kind: .assistant(result)))
            if let usage = result.usage { self.usage = usage }
        } catch let error as APIError {
            entries.append(ChatEntry(kind: .failure(error.message)))
        } catch {}
    }
}

struct ChatView: View {
    let initialMessage: String?
    let conversationId: Int?

    @StateObject private var model = ChatModel()
    @StateObject private var speech = SpeechRecognizer()
    @EnvironmentObject private var app: AppState

    @State private var draft = ""
    @State private var usedVoice = false
    @State private var showPhotoSource = false
    @State private var started = false
    @FocusState private var focused: Bool

    private let bottomID = "bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.lg) {
                    if model.isLoadingHistory {
                        LoadingView()
                    } else if let error = model.historyError {
                        StateView(systemImage: "wifi.exclamationmark", title: "대화를 불러오지 못했어요", message: error.message)
                    } else if model.entries.isEmpty && !model.isSending {
                        intro
                    }
                    ForEach(model.entries) { entry in
                        entryView(entry).id(entry.id)
                    }
                    if model.isSending { thinking }
                    Color.clear.frame(height: 1).id(bottomID)
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.vertical, Theme.Space.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.entries.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    // 답변이 오면 답변의 첫 줄(이해한 조건)부터 읽을 수 있게 맨 위에 맞춘다
                    if let last = model.entries.last, case .assistant = last.kind {
                        proxy.scrollTo(last.id, anchor: .top)
                    } else {
                        proxy.scrollTo(bottomID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: model.isSending) { _, sending in
                if sending { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(bottomID, anchor: .bottom) } }
            }
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) { inputBar }
        .navigationTitle("AI 쇼핑 도우미")
        .navigationBarTitleDisplayMode(.inline)
        .photoSource(isPresented: $showPhotoSource) { image in
            Task { await model.sendPhoto(image) }
        }
        .onChange(of: speech.transcript) { _, value in
            if speech.isRecording, !value.isEmpty {
                draft = value
                usedVoice = true
            }
        }
        .onDisappear { speech.stop() }
        .task {
            guard !started else { return }
            started = true
            if let conversationId {
                await model.load(conversationId: conversationId)
            } else if let initialMessage {
                app.rememberSearch(initialMessage)
                await model.send(initialMessage)
            } else if let image = PendingPhoto.shared.image {
                PendingPhoto.shared.image = nil
                await model.sendPhoto(image)
            } else if PendingPhoto.shared.startVoice {
                PendingPhoto.shared.startVoice = false
                await speech.start()
            } else {
                focused = true
            }
        }
    }

    // MARK: 구성 요소
    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text("찾는 상품을 편하게 말해 주세요")
                .textStyle(.title)
            Text("예산, 쓰는 사람, 용도를 함께 알려 주면 더 잘 맞는 상품을 골라 드려요. 추천은 판매처가 제공한 실제 상품 정보만으로 만들어요.")
                .textStyle(.callout, color: Theme.Palette.inkSecondary)
            DataStatusNotice()
        }
        .padding(.top, Theme.Space.md)
    }

    @ViewBuilder
    private func entryView(_ entry: ChatEntry) -> some View {
        switch entry.kind {
        case .user(let text):
            Text(text)
                .textStyle(.body, color: Theme.Palette.onInk)
                .padding(.horizontal, Theme.Space.md)
                .padding(.vertical, Theme.Space.sm)
                .background(Theme.Palette.ink, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, Theme.Space.xxl)
        case .photo(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 140, height: 140)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("검색에 사용한 사진")
        case .assistant(let result):
            AssistantReplyView(result: result) { suggestion in
                Task { await model.send(suggestion) }
            }
        case .text(let text):
            Text(text).textStyle(.body)
        case .failure(let message):
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                NoticeBanner(text: message, kind: .warning)
                if model.canRetry, entry.id == model.entries.last?.id {
                    Button("다시 시도") { Task { await model.retry() } }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: 140)
                }
            }
        }
    }

    private var thinking: some View {
        HStack(spacing: Theme.Space.xs) {
            ProgressView().controlSize(.small)
            Text("조건을 이해하고 상품을 찾는 중이에요")
                .textStyle(.callout, color: Theme.Palette.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            if let error = speech.error {
                Text(error)
                    .textStyle(.caption, color: Theme.Palette.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if speech.isRecording {
                Text("듣고 있어요. 다 말했으면 마이크를 다시 눌러 주세요.")
                    .textStyle(.caption, color: Theme.Palette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .bottom, spacing: Theme.Space.xs) {
                Button {
                    showPhotoSource = true
                } label: {
                    Image(systemName: "camera")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: Theme.minTouch, height: Theme.minTouch)
                }
                .accessibilityLabel("사진으로 찾기")
                .disabled(model.isSending)

                HStack(alignment: .bottom, spacing: 4) {
                    TextField("무엇을 찾고 있나요?", text: $draft, axis: .vertical)
                        .font(TextStyle.body.font)
                        .lineLimit(1...4)
                        .focused($focused)
                        .padding(.vertical, 12)
                    Button {
                        Task {
                            if speech.isRecording { speech.stop() } else { focused = false; await speech.start() }
                        }
                    } label: {
                        Image(systemName: speech.isRecording ? "stop.circle.fill" : "mic")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(speech.isRecording ? Theme.Palette.accent : Theme.Palette.ink)
                            .frame(width: 40, height: Theme.minTouch)
                    }
                    .accessibilityLabel(speech.isRecording ? "음성 입력 끝내기" : "말로 입력하기")
                }
                .padding(.leading, Theme.Space.md)
                .padding(.trailing, 4)
                .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.Palette.onInk)
                        .frame(width: Theme.minTouch, height: Theme.minTouch)
                        .background(Theme.Palette.ink.opacity(canSend ? 1 : 0.25), in: Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("보내기")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Palette.ink)
        }
        .padding(.horizontal, Theme.Space.md)
        .padding(.vertical, Theme.Space.xs)
        .background(Theme.Palette.background)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isSending
    }

    private func submit() {
        guard canSend else { return }
        speech.stop()
        let text = draft
        let source = usedVoice ? "voice" : "text"
        draft = ""
        usedVoice = false
        app.rememberSearch(text)
        Task { await model.send(text, source: source) }
    }
}

/// AI 답변: 이해한 조건 → 안내 → 추천 상품 → 되묻기 → 이어서 물어볼 말
struct AssistantReplyView: View {
    let result: AgentResult
    let onSuggestion: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            if let conditions = result.conditions, !conditions.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(conditions, id: \.self) { Tag(text: $0) }
                }
                .accessibilityLabel("이해한 조건: " + conditions.joined(separator: ", "))
            }
            Text(result.message)
                .textStyle(.body)
                .fixedSize(horizontal: false, vertical: true)

            if let notices = result.notices, !notices.isEmpty {
                // 안내가 여러 개여도 한 덩어리로 조용히 보여 준다. 공급처 장애만 주의 색으로 강조한다.
                NoticeBanner(text: notices.joined(separator: "\n"),
                             kind: (result.dataStatus ?? "ok") == "ok" ? .info : .warning)
            }

            if !result.products.isEmpty {
                VStack(spacing: Theme.Space.sm) {
                    ForEach(Array(result.products.enumerated()), id: \.element.id) { index, item in
                        RecommendationCard(item: item, rank: index + 1)
                    }
                }
                Text(sourceCaption)
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
            }

            if let question = result.clarifyingQuestion, !question.isEmpty {
                Text(question).textStyle(.bodyStrong)
            }

            if let suggestions = result.suggestions, !suggestions.isEmpty {
                FlowLayout(spacing: Theme.Space.xs) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button { onSuggestion(suggestion) } label: { Chip(text: suggestion) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sourceCaption: String {
        var text = result.mode == "llm"
            ? "판매처가 제공한 상품 정보를 바탕으로 AI가 정리했어요."
            : "판매처가 제공한 상품 정보를 예산·조건 기준으로 자동 정리했어요."
        text += " 순위는 예산·용도·조건 적합도로 정하고 제휴 수수료는 반영하지 않아요."
        return text
    }
}

struct RecommendationCard: View {
    let item: Recommendation
    let rank: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            ProductRow(product: item.product, recommendation: item, rank: rank)
            if !item.reason.isEmpty {
                Text(item.reason)
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if item.overBudget {
                Tag(text: "예산 초과", color: Theme.Palette.warning, background: Theme.Palette.warningSurface)
            }
        }
        .cardStyle()
    }
}
