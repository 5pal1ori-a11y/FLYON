import SwiftUI

/// 대화 기록: 검색, 열기, 삭제
struct HistorySheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var engine: AgentEngine
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [Conversation] { store.searchConversations(query) }

    var body: some View {
        NavigationStack {
            Group {
                if results.isEmpty {
                    EmptyState(
                        symbol: "bubble.left",
                        title: query.isEmpty ? "아직 대화가 없어요" : "찾는 대화가 없어요",
                        message: query.isEmpty ? "AONE에게 요청하면 여기에 기록이 남아요." : "다른 단어로 검색해 보세요.")
                } else {
                    List {
                        ForEach(results) { conversation in
                            Button {
                                store.currentConversationID = conversation.id
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(conversation.title).font(.aoneBody).foregroundStyle(Theme.ink).lineLimit(1)
                                        Spacer()
                                        Text(conversation.updatedAt.relativeText).font(.aoneCaption).foregroundStyle(Theme.secondary)
                                    }
                                    Text(preview(conversation)).font(.aoneCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Theme.background)
                            .swipeActions {
                                Button("삭제", role: .destructive) {
                                    if engine.runningID == conversation.id { engine.stop() }
                                    store.deleteConversation(conversation.id)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .aoneScreen()
            .navigationTitle("대화 기록")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "대화 검색")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
        }
    }

    private func preview(_ conversation: Conversation) -> String {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !needle.isEmpty, let hit = conversation.items.first(where: { $0.text.lowercased().contains(needle) }) {
            return hit.text.replacingOccurrences(of: "\n", with: " ")
        }
        let last = conversation.items.last(where: { !$0.text.isEmpty })?.text ?? ""
        return last.replacingOccurrences(of: "\n", with: " ")
    }
}
