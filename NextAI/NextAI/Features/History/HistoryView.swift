import SwiftUI

/// 작업 기록. 이 기기에 저장된 대화와 작업을 찾아 다시 열거나 지운다.
struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var confirmDeleteAll = false

    private var results: [Conversation] {
        let all = model.sortedConversations
        let keyword = query.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return all }
        return all.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(keyword)
                || conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(keyword) }
                || conversation.files.contains { $0.name.localizedCaseInsensitiveContains(keyword) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.sortedConversations.isEmpty {
                    ContentUnavailableView("기록이 없습니다", systemImage: "clock", description: Text("요청을 보내면 여기에 작업 기록이 쌓입니다."))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        ForEach(results) { conversation in
                            Button {
                                model.open(conversation.id)
                                dismiss()
                            } label: {
                                HistoryRow(conversation: conversation, keyword: query)
                            }
                            .buttonStyle(.plain)
                            .disabled(model.isRunning)
                            .swipeActions(edge: .trailing) {
                                Button("삭제", role: .destructive) { model.delete(conversation.id) }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("작업 기록")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "제목, 내용, 파일 이름 검색")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("전체 삭제", role: .destructive) { confirmDeleteAll = true }
                        .disabled(model.sortedConversations.isEmpty || model.isRunning)
                }
            }
            .confirmationDialog("모든 대화와 작업 기록을 지울까요?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("전체 삭제", role: .destructive) { model.deleteAllConversations() }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 기기에서 영구히 삭제되며 되돌릴 수 없습니다.")
            }
        }
    }
}

private struct HistoryRow: View {
    let conversation: Conversation
    let keyword: String

    private var preview: String {
        let key = keyword.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty, let hit = conversation.messages.first(where: { $0.text.localizedCaseInsensitiveContains(key) }) {
            return hit.text
        }
        return conversation.messages.first(where: { $0.role == .user })?.text ?? ""
    }

    private var failed: Bool {
        conversation.messages.last(where: { $0.role == .assistant })?.task?.status == .failed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(conversation.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(conversation.updatedAt.shortLabel)
                    .font(.caption)
                    .foregroundStyle(Theme.faint)
            }
            Text(preview.replacingOccurrences(of: "\n", with: " "))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
            HStack(spacing: 10) {
                if !conversation.files.isEmpty {
                    Label("파일 \(conversation.files.count)개", systemImage: "paperclip")
                }
                if failed {
                    Label("완료하지 못함", systemImage: "xmark.circle").foregroundStyle(Theme.danger)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
