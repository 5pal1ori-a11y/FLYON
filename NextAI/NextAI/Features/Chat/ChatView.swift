import PhotosUI
import SwiftUI

/// 메인 화면. 대화, 작업 진행, 빠른 실행, 최근 작업, 입력창이 한 화면에 있다.
struct ChatView: View {
    enum SheetKind: String, Identifiable {
        case history, memory, settings, voice
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @State private var draft = ""
    @State private var sheet: SheetKind?
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItems: [PhotosPickerItem] = []
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                topBar
                if let conversation = model.current, !conversation.messages.isEmpty {
                    MessageList(conversation: conversation)
                } else {
                    HomeView(
                        onPrefill: { text in
                            draft = text
                            inputFocused = true
                        },
                        onPickFile: { showFileImporter = true },
                        onOpen: { sheet = $0 }
                    )
                }
                Composer(
                    draft: $draft,
                    focused: $inputFocused,
                    onPickFile: { showFileImporter = true },
                    onPickPhoto: { showPhotoPicker = true },
                    onVoice: {
                        inputFocused = false
                        sheet = .voice
                    },
                    onSend: sendDraft
                )
            }
            .background(Theme.background.ignoresSafeArea())

            if let request = model.approval {
                ApprovalOverlay(request: request)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.approval)
        .onChange(of: model.approval) { _, request in
            if request != nil {
                // 승인 화면이 다른 화면에 가려지지 않게 한다.
                sheet = nil
                inputFocused = false
            }
        }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .history: HistoryView()
            case .memory: MemoryView()
            case .settings: SettingsView()
            case .voice:
                VoiceInputView { text in
                    sheet = nil
                    if !text.isEmpty { model.send(text) }
                }
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: FileExtractor.supportedTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                model.attach(urls: urls)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 3, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            for (index, item) in items.enumerated() {
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        model.attach(imageData: data, name: items.count > 1 ? "사진 \(index + 1)" : "사진")
                    } else {
                        model.notice = "사진을 불러오지 못했습니다."
                    }
                }
            }
        }
        .alert("알림", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(model.notice ?? "")
        }
        .onAppear {
            if let kind = DebugShot.sheet { sheet = SheetKind(rawValue: kind) }
        }
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        model.send(text)
    }

    private var topBar: some View {
        ZStack {
            Image("Wordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 13)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("Next AI")
            HStack(spacing: 2) {
                IconButton(systemName: "clock.arrow.circlepath", label: "작업 기록") { sheet = .history }
                Spacer()
                IconButton(systemName: "square.and.pencil", label: "새 대화") {
                    draft = ""
                    model.newConversation()
                }
                .disabled(model.isRunning)
                .opacity(model.isRunning ? 0.3 : 1)
                Menu {
                    Button("기억", systemImage: "brain") { sheet = .memory }
                    Button("설정", systemImage: "gearshape") { sheet = .settings }
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("사용자 메뉴")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
    }
}

// MARK: - 홈 (대화가 비어 있을 때)

private struct QuickAction: Identifiable {
    let id: String
    let icon: String
    let title: String
    let caption: String
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    let onPrefill: (String) -> Void
    let onPickFile: () -> Void
    let onOpen: (ChatView.SheetKind) -> Void

    private let actions = [
        QuickAction(id: "write", icon: "square.and.pencil", title: "문서 작성", caption: "이메일, 보고서, 자기소개서"),
        QuickAction(id: "file", icon: "doc.text.magnifyingglass", title: "파일 분석", caption: "PDF, 워드, 엑셀, 사진"),
        QuickAction(id: "research", icon: "text.magnifyingglass", title: "조사", caption: "위키백과, 웹 페이지 읽기"),
        QuickAction(id: "calc", icon: "function", title: "계산", caption: "수식, 표 통계"),
        QuickAction(id: "plan", icon: "calendar", title: "일정·할 일", caption: "캘린더, 미리알림"),
        QuickAction(id: "memory", icon: "brain", title: "기억", caption: "선호와 작업 방식"),
    ]

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "좋은 아침입니다"
        case 12..<18: return "안녕하세요"
        default: return "좋은 저녁입니다"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(greeting)
                        .font(.system(size: 28, weight: .bold))
                    Text("무엇을 대신 해 드릴까요?")
                        .font(.title3)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.top, 28)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(actions) { action in
                        Button { run(action) } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: action.icon)
                                    .font(.system(size: 18, weight: .medium))
                                    .frame(height: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(action.title).font(.subheadline.weight(.semibold))
                                    Text(action.caption).font(.caption).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                                }
                            }
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                let recent = Array(model.sortedConversations.prefix(4))
                if !recent.isEmpty {
                    VStack(spacing: 4) {
                        HStack {
                            SectionLabel(text: "최근 작업")
                            Button("전체 보기") { onOpen(.history) }
                                .font(.footnote)
                                .foregroundStyle(Theme.muted)
                        }
                        .padding(.bottom, 4)
                        ForEach(recent) { conversation in
                            Button { model.open(conversation.id) } label: {
                                ConversationRow(conversation: conversation)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let limits = model.limits {
                    Text("오늘 남은 작업 \(limits.remainingToday) / \(limits.dailyLimit)")
                        .font(.caption)
                        .foregroundStyle(Theme.faint)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func run(_ action: QuickAction) {
        switch action.id {
        case "write": onPrefill("다음 내용으로 정중한 이메일 초안을 써 줘: ")
        case "file": onPickFile()
        case "research": onPrefill("다음 주제를 조사해서 출처와 함께 정리해 줘: ")
        case "calc": onPrefill("계산해 줘: ")
        case "plan":
            if model.calendarEnabled || model.remindersEnabled {
                onPrefill("이번 주 일정과 할 일을 정리해 줘")
            } else {
                model.notice = "설정에서 캘린더 또는 미리알림 연결을 먼저 켜 주세요."
                onOpen(.settings)
            }
        default: onOpen(.memory)
        }
    }
}

struct ConversationRow: View {
    let conversation: Conversation

    private var lastTask: TaskRun? {
        conversation.messages.last(where: { $0.role == .assistant })?.task
    }

    private var statusText: String {
        switch lastTask?.status {
        case .failed: return "완료하지 못함"
        case .cancelled: return "중단됨"
        case .running, .awaitingApproval: return "진행 중"
        default: return conversation.files.isEmpty ? "완료" : "완료 · 파일 \(conversation.files.count)개"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(lastTask?.status == .failed ? Theme.danger : Theme.muted)
            }
            Spacer(minLength: 8)
            Text(conversation.updatedAt.shortLabel)
                .font(.caption)
                .foregroundStyle(Theme.faint)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 0.5)
        }
    }
}

// MARK: - 메시지 목록

private struct MessageList: View {
    @EnvironmentObject private var model: AppModel
    let conversation: Conversation

    /// 새 내용이 생길 때마다 맨 아래로 내리기 위한 값
    private var scrollToken: Int {
        var hasher = Hasher()
        hasher.combine(conversation.messages.count)
        if let last = conversation.messages.last {
            hasher.combine(last.text.count)
            hasher.combine(last.task?.steps.count ?? 0)
            hasher.combine(last.task?.status.rawValue ?? "")
            hasher.combine(last.task?.plan.count ?? 0)
        }
        return hasher.finalize()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(conversation.messages) { message in
                        if message.role == .user {
                            UserMessageView(message: message)
                        } else {
                            AssistantMessageView(message: message, isLast: message.id == conversation.messages.last?.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.top, 12)
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: scrollToken) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear {
                if !DebugShot.isActive { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }
}

// MARK: - 입력창

private struct Composer: View {
    @EnvironmentObject private var model: AppModel
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding
    let onPickFile: () -> Void
    let onPickPhoto: () -> Void
    let onVoice: () -> Void
    let onSend: () -> Void

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.pendingFiles.contains { $0.file != nil }
    }

    var body: some View {
        VStack(spacing: 8) {
            if !model.pendingFiles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.pendingFiles) { file in
                            PendingFileChip(file: file) { model.removePending(file.id) }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                Menu {
                    Button("파일 선택", systemImage: "doc") { onPickFile() }
                    Button("사진 선택", systemImage: "photo") { onPickPhoto() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 36)
                }
                .disabled(model.isRunning)
                .accessibilityLabel("파일 첨부")

                TextField("요청을 입력하세요", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused(focused)
                    .padding(.vertical, 8)
                    .submitLabel(.return)

                if model.isRunning {
                    IconButton(systemName: "stop.fill", label: "작업 중단", filled: true) { model.stop() }
                } else if canSend {
                    IconButton(systemName: "arrow.up", label: "보내기", filled: true) { onSend() }
                } else {
                    IconButton(systemName: "mic", label: "음성 입력") { onVoice() }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .padding(.horizontal, 12)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

private struct PendingFileChip: View {
    let file: PendingFile
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if file.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: file.error == nil ? "doc.text" : "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(file.error == nil ? Theme.ink : Theme.danger)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).font(.caption.weight(.medium)).lineLimit(1)
                Text(file.error ?? file.file?.note ?? "읽는 중").font(.caption2).foregroundStyle(file.error == nil ? Theme.muted : Theme.danger).lineLimit(1)
            }
            .frame(maxWidth: 170, alignment: .leading)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("첨부 취소")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
    }
}
