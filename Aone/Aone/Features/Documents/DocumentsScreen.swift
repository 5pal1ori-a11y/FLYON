import PhotosUI
import SwiftUI

/// 문서 보관함: 가져온 파일과 AI 가 작성한 문서를 모아 본다.
struct DocumentsScreen: View {
    @EnvironmentObject private var store: AppStore

    @State private var query = ""
    @State private var filter: String?
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var importing = false
    @State private var notice: String?
    @State private var path: [UUID] = []

    private let filters: [(label: String, kind: String?)] = [
        ("전체", nil), ("PDF", "pdf"), ("Word", "docx"), ("Excel", "xlsx"), ("이미지", "image"), ("AI 작성", "note"),
    ]

    private var results: [StoredDocument] { store.searchDocuments(query, kind: filter) }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters.indices, id: \.self) { index in
                            let item = filters[index]
                            Button { filter = item.kind } label: {
                                Text(item.label)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(filter == item.kind ? Theme.onInk : Theme.ink)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(filter == item.kind ? Theme.ink : Theme.surface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(filter == item.kind ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, Theme.gutter)
                    .padding(.vertical, 10)
                }
                if importing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("파일을 읽는 중").font(.aoneCaption).foregroundStyle(Theme.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, Theme.gutter)
                    .padding(.bottom, 8)
                }
                if results.isEmpty {
                    EmptyState(
                        symbol: "doc.text",
                        title: store.documents.isEmpty ? "문서가 없어요" : "찾는 문서가 없어요",
                        message: store.documents.isEmpty
                            ? "오른쪽 위 + 버튼으로 PDF, Word, Excel, 사진을 가져오면 AONE이 읽고 요약하거나 질문에 답해요."
                            : "다른 단어나 필터로 찾아보세요.")
                } else {
                    List {
                        ForEach(results) { document in
                            NavigationLink(value: document.id) {
                                HStack(spacing: 14) {
                                    Image(systemName: document.symbol).font(.system(size: 18)).foregroundStyle(Theme.ink).frame(width: 26)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(document.title).font(.aoneBody).foregroundStyle(Theme.ink).lineLimit(1)
                                        Text("\(document.kindLabel) · \(document.source == .created ? "AI 작성 · " : "")\(document.updatedAt.relativeText)")
                                            .font(.aoneCaption)
                                            .foregroundStyle(Theme.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Theme.background)
                            .swipeActions {
                                Button("삭제", role: .destructive) { store.documents.removeAll { $0.id == document.id } }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .aoneScreen()
            .navigationTitle("문서")
            .searchable(text: $query, prompt: "제목과 내용 검색")
            .navigationDestination(for: UUID.self) { id in DocumentDetail(documentID: id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showFileImporter = true } label: { Label("파일 가져오기", systemImage: "doc") }
                        Button { showPhotoPicker = true } label: { Label("사진에서 글자 읽기", systemImage: "photo") }
                        Button { createBlank() } label: { Label("새 문서 작성", systemImage: "square.and.pencil") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(importing)
                    .accessibilityLabel("문서 추가")
                }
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
            .onAppear {
                if DebugShot.screen == "document", path.isEmpty, let first = store.documents.first { path = [first.id] }
            }
        }
    }

    private func createBlank() {
        let document = store.addDocument(StoredDocument(title: "새 문서", kind: "txt", text: "", source: .imported))
        path = [document.id]
    }

    private func importFile(_ url: URL) {
        importing = true
        Task {
            defer { importing = false }
            do {
                let result = try await DocumentExtractor.extract(url: url)
                finish(title: url.deletingPathExtension().lastPathComponent, result: result)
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
                finish(title: "사진 \(Date().formatted(date: .abbreviated, time: .shortened))", result: result)
            } catch {
                notice = (error as? DocumentExtractor.ExtractError)?.message ?? "사진을 읽지 못했어요."
            }
        }
    }

    private func finish(title: String, result: DocumentExtractor.Result) {
        let document = store.addDocument(StoredDocument(title: title, kind: result.kind, text: result.text, source: .imported, note: result.note))
        if let note = result.note { notice = note }
        path = [document.id]
    }
}

/// 문서 한 건: 내용 보기, 고치기, AI 에게 맡기기, 공유
struct DocumentDetail: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let documentID: UUID
    var inSheet = false

    @State private var editing = false
    @State private var draftTitle = ""
    @State private var draftText = ""
    @State private var confirmDelete = false

    private var document: StoredDocument? { store.document(documentID) }

    var body: some View {
        Group {
            if let document {
                if editing {
                    editor
                } else {
                    reader(document)
                }
            } else {
                EmptyState(symbol: "doc", title: "문서를 찾을 수 없어요", message: "삭제된 문서예요.")
            }
        }
        .aoneScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .topBarLeading) { Button("닫기") { dismiss() } }
            }
            if let document {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if editing {
                        Button("저장") { save() }.fontWeight(.semibold)
                    } else {
                        ShareLink(item: "\(document.title)\n\n\(document.text)") { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel("공유")
                        Menu {
                            Button { beginEditing(document) } label: { Label("내용 고치기", systemImage: "pencil") }
                            Button(role: .destructive) { confirmDelete = true } label: { Label("삭제", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .accessibilityLabel("더 보기")
                    }
                }
            }
        }
        .confirmationDialog("이 문서를 삭제할까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("삭제", role: .destructive) {
                store.documents.removeAll { $0.id == documentID }
                dismiss()
            }
            Button("취소", role: .cancel) {}
        }
        .onAppear {
            // 방금 만든 빈 문서는 바로 고칠 수 있게 연다.
            if let document, document.text.isEmpty, !editing { beginEditing(document) }
        }
    }

    private func reader(_ document: StoredDocument) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(document.title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 10) {
                        Text("\(document.kindLabel) · \(document.text.count.formatted())자 · \(document.updatedAt.relativeText)")
                            .font(.aoneCaption)
                            .foregroundStyle(Theme.secondary)
                        if document.source == .created { StatusBadge(text: "AI가 작성함") }
                        if document.edited { StatusBadge(text: "직접 고침") }
                    }
                    if let note = document.note {
                        Text(note).font(.aoneCaption).foregroundStyle(Theme.secondary)
                    }
                }
                if !inSheet {
                    HStack(spacing: 10) {
                        Button("요약하기") { ask("이 문서를 핵심만 간단히 요약해 줘.", document) }.buttonStyle(SecondaryButtonStyle())
                        Button("질문하기") { ask("", document) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                Divider().overlay(Theme.divider)
                Text(document.source == .created ? MarkdownText.render(document.text) : AttributedString(document.text))
                    .font(.aoneBody)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.gutter)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("제목", text: $draftTitle)
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 12)
            Divider().overlay(Theme.divider)
            TextEditor(text: $draftText)
                .font(.aoneBody)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, Theme.gutter - 4)
        }
    }

    private func beginEditing(_ document: StoredDocument) {
        draftTitle = document.title
        draftText = document.text
        editing = true
    }

    private func save() {
        let title = draftTitle.trimmingCharacters(in: .whitespaces)
        store.updateDocument(documentID) { document in
            if document.text != draftText, document.source == .imported, document.kind != "txt" { document.edited = true }
            if document.text != draftText, document.source == .created { document.edited = true }
            document.title = title.isEmpty ? "제목 없는 문서" : title
            document.text = draftText
        }
        editing = false
    }

    /// 이 문서를 첨부해 채팅으로 넘긴다. 질문이 비어 있으면 입력만 준비한다.
    private func ask(_ prompt: String, _ document: StoredDocument) {
        let attachment = Attachment(id: document.id, title: document.title, kind: document.kind)
        store.chatRequest = ChatRequest(text: prompt, attachments: [attachment], title: prompt.isEmpty ? nil : document.title)
        store.tab = .chat
    }
}

enum MarkdownText {
    /// 제목(#)은 굵게, 나머지는 인라인 마크다운만 적용한다.
    static func render(_ text: String) -> AttributedString {
        var output = AttributedString()
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if index > 0 { output.append(AttributedString("\n")) }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                var heading = AttributedString(trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces))
                heading.font = .system(size: 18, weight: .semibold)
                output.append(heading)
            } else {
                output.append((try? AttributedString(markdown: line, options: options)) ?? AttributedString(line))
            }
        }
        return output
    }
}
