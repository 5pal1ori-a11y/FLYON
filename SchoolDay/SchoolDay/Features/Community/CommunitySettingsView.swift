import SwiftUI

/// MY > 커뮤니티: 닉네임, 차단 목록, 규칙, 로그아웃, 탈퇴
struct CommunitySettingsView: View {
    @Environment(CommunityStore.self) private var store
    @State private var blocks: [BlocksResponse.Item] = []
    @State private var blocksLoaded = false
    @State private var isConfirmingDelete = false
    @State private var isConfirmingSignOut = false
    @State private var isDeleting = false
    @State private var message: String?

    var body: some View {
        List {
            if store.isJoined {
                Section {
                    LabeledContent("닉네임", value: store.nickname ?? "-")
                } footer: {
                    Text("글과 댓글에는 닉네임과 학교급만 표시돼요.")
                }

                Section("차단한 사용자") {
                    if !blocksLoaded {
                        ProgressView()
                    } else if blocks.isEmpty {
                        Text("차단한 사용자가 없어요").foregroundStyle(Color.sdSubText)
                    } else {
                        ForEach(blocks, id: \.self) { item in
                            HStack {
                                Text(item.nickname)
                                Spacer()
                                Button("차단 풀기") { Task { await unblock(item) } }
                                    .font(.sdCaptionStrong)
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            } else {
                Section {
                    Text("아직 커뮤니티를 시작하지 않았어요. 커뮤니티 탭에서 시작할 수 있어요.")
                        .foregroundStyle(Color.sdSubText)
                }
            }

            Section {
                NavigationLink("커뮤니티 규칙") { LegalDocumentView(document: .community) }
            }

            if store.isJoined {
                Section {
                    Button("로그아웃") { isConfirmingSignOut = true }
                    Button("커뮤니티 탈퇴", role: .destructive) { isConfirmingDelete = true }
                        .disabled(isDeleting)
                } footer: {
                    Text(message ?? "탈퇴하면 내가 쓴 글과 댓글, 추천, 차단 목록이 서버에서 모두 삭제돼요.")
                        .foregroundStyle(message == nil ? Color.sdSubText : Color.sdDanger)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.sdBackground)
        .navigationTitle("커뮤니티")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.isJoined) { await loadBlocks() }
        .confirmationDialog("로그아웃할까요?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("로그아웃") { store.signOut() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("내가 쓴 글은 그대로 남아요. 같은 Apple 계정으로 다시 시작하면 이어서 쓸 수 있어요.")
        }
        .confirmationDialog("커뮤니티를 탈퇴할까요?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("탈퇴하고 모두 삭제", role: .destructive) {
                Task {
                    isDeleting = true
                    do {
                        try await store.deleteAccount()
                        message = nil
                    } catch {
                        message = error.localizedDescription
                    }
                    isDeleting = false
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("내 글과 댓글이 모두 삭제되고 되돌릴 수 없어요.")
        }
    }

    private func loadBlocks() async {
        guard let token = store.session else { return }
        do {
            let response: BlocksResponse = try await CommunityAPI.request("GET", "/blocks", token: token)
            blocks = response.blocks
        } catch {
            store.handle(error)
        }
        blocksLoaded = true
    }

    private func unblock(_ item: BlocksResponse.Item) async {
        guard let token = store.session else { return }
        do {
            let _: OKResponse = try await CommunityAPI.request("DELETE", "/blocks", query: ["nickname": item.nickname], token: token)
            blocks.removeAll { $0 == item }
        } catch {
            message = error.localizedDescription
        }
    }
}
