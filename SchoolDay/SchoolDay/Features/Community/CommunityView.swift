import SwiftUI

@MainActor
@Observable
final class CommunityFeedModel {
    enum Scope: String, CaseIterable, Identifiable {
        case all, school
        var id: String { rawValue }
        var title: String { self == .all ? "전체" : "우리 학교" }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case latest, popular
        var id: String { rawValue }
        var title: String { self == .latest ? "최신" : "인기" }
    }

    enum Phase { case loading, ready, failed(String) }

    var scope: Scope = .all
    var sort: Sort = .latest
    /// nil이면 모든 게시판
    var channel: String?
    private(set) var posts: [CommunityPost] = []
    private(set) var phase: Phase = .loading
    private(set) var canLoadMore = false
    private(set) var isLoadingMore = false

    var filterKey: String { "\(scope.rawValue)|\(sort.rawValue)|\(channel ?? "")" }

    private func query(before: String? = nil) -> [String: String] {
        var query = ["scope": scope.rawValue, "sort": sort.rawValue]
        if let channel { query["channel"] = channel }
        if let before { query["before"] = before }
        return query
    }

    func reload(store: CommunityStore, showsLoading: Bool) async {
        guard let token = store.session else { return }
        if showsLoading { phase = .loading }
        do {
            let response: PostsResponse = try await CommunityAPI.request("GET", "/posts", query: query(), token: token)
            posts = response.posts
            canLoadMore = sort == .latest && response.posts.count >= 20
            phase = .ready
        } catch is CancellationError {
            return
        } catch {
            store.handle(error)
            if posts.isEmpty || showsLoading { phase = .failed(error.localizedDescription) }
        }
    }

    func loadMore(store: CommunityStore) async {
        guard canLoadMore, !isLoadingMore, let token = store.session, let last = posts.last else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let response: PostsResponse = try await CommunityAPI.request(
                "GET", "/posts", query: query(before: last.created_at), token: token
            )
            let known = Set(posts.map(\.id))
            posts += response.posts.filter { !known.contains($0.id) }
            canLoadMore = response.posts.count >= 20
        } catch {
            store.handle(error)
            canLoadMore = false
        }
    }

    func insert(_ post: CommunityPost) {
        posts.insert(post, at: 0)
        phase = .ready
    }

    func update(_ post: CommunityPost) {
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index] = post }
    }

    func remove(id: String) {
        posts.removeAll { $0.id == id }
    }
}

/// 커뮤니티 탭. 가입 전에는 소개와 규칙을, 가입 후에는 글 목록을 보여 준다.
struct CommunityView: View {
    let profile: StudentProfile

    @Environment(CommunityStore.self) private var store
    @State private var model = CommunityFeedModel()
    @State private var isJoining = false
    @State private var isComposing = false
    @State private var schoolError: String?

    var body: some View {
        NavigationStack {
            Group {
                if !CommunityAPI.isConfigured {
                    unavailable
                } else if store.isJoined {
                    feed
                } else {
                    intro
                }
            }
            .background(Color.sdBackground)
            .navigationTitle("커뮤니티")
            .navigationDestination(for: CommunityPost.self) { post in
                PostDetailView(
                    post: post,
                    onUpdate: { model.update($0) },
                    onRemove: { model.remove(id: $0) },
                    onBlock: { Task { await model.reload(store: store, showsLoading: false) } }
                )
            }
            .toolbar {
                if CommunityAPI.isConfigured, store.isJoined {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isComposing = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("글쓰기")
                    }
                }
            }
            .sheet(isPresented: $isJoining) {
                CommunityJoinSheet(school: profile.school)
            }
            .sheet(isPresented: $isComposing) {
                ComposeSheet(initialChannel: model.channel) { model.insert($0) }
            }
        }
    }

    // MARK: 준비 안 됨 (서버 정보가 없는 빌드)

    private var unavailable: some View {
        ScrollView {
            SDStateMessage(
                systemImage: "bubble.left.and.bubble.right",
                title: "커뮤니티를 준비하고 있어요",
                message: "이 빌드에는 커뮤니티 서버 정보가 들어 있지 않아요."
            )
            .padding(.top, 80)
            .padding(.horizontal, SDSpace.xl)
        }
    }

    // MARK: 가입 전 소개

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xxl) {
                VStack(alignment: .leading, spacing: SDSpace.s) {
                    Text("전국 친구들과\n이야기해 보세요")
                        .font(.sdScreenTitle)
                        .foregroundStyle(Color.sdText)
                    Text("학교생활 이야기, 공부 질문, 동아리 소식을 나눠요.")
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSecondaryText)
                }

                VStack(alignment: .leading, spacing: SDSpace.m) {
                    SDSectionHeader(title: "함께 지켜요")
                    SDMenuGroup {
                        rule("person.crop.circle.badge.checkmark", "만 14세 이상만 이용할 수 있어요")
                        SDMenuDivider()
                        rule("eye.slash", "닉네임과 학교급만 보여요. 학교 이름과 실명은 보이지 않아요")
                        SDMenuDivider()
                        rule("hand.raised", "욕설, 따돌림, 개인정보(이름·연락처·사진)는 올리지 않아요")
                        SDMenuDivider()
                        rule("exclamationmark.bubble", "불편한 글은 신고하거나 그 사용자를 차단할 수 있어요")
                    }
                }

                VStack(spacing: SDSpace.m) {
                    Button("커뮤니티 시작하기") { isJoining = true }
                        .buttonStyle(SDPrimaryButtonStyle())
                    NavigationLink {
                        LegalDocumentView(document: .community)
                    } label: {
                        Text("커뮤니티 규칙 전체 보기")
                            .font(.sdCaptionStrong)
                            .foregroundStyle(Color.sdSubText)
                            .frame(minHeight: 44)
                    }
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
    }

    private func rule(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .center, spacing: SDSpace.m) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.sdPrimary)
                .frame(width: 32, height: 32)
                .background(Color.sdPrimarySoft, in: RoundedRectangle(cornerRadius: SDRadius.chip, style: .continuous))
            Text(text)
                .font(.sdSub)
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, SDSpace.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: 글 목록

    private var feed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                if let schoolID = store.schoolID, schoolID != profile.school.id {
                    schoolMismatch
                }

                Picker("범위", selection: $model.scope) {
                    ForEach(CommunityFeedModel.Scope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: SDSpace.s) {
                        ForEach(CommunityFeedModel.Sort.allCases) { sort in
                            SDChip(title: sort.title, isSelected: model.sort == sort) { model.sort = sort }
                        }
                        Rectangle().fill(Color.sdSeparator).frame(width: 1, height: 20)
                        SDChip(title: "모든 게시판", isSelected: model.channel == nil) { model.channel = nil }
                        ForEach(CommunityChannel.all) { channel in
                            SDChip(title: channel.title, isSelected: model.channel == channel.id) { model.channel = channel.id }
                        }
                    }
                    .padding(.horizontal, SDSpace.xl)
                }
                .padding(.horizontal, -SDSpace.xl)
                .padding(.vertical, -SDSpace.xs)

                switch model.phase {
                case .loading:
                    SDCard { SDLoading() }
                case .failed(let message):
                    SDCard {
                        SDStateMessage(
                            systemImage: "exclamationmark.triangle", title: "글을 불러오지 못했어요", message: message,
                            retry: { Task { await model.reload(store: store, showsLoading: true) } }
                        )
                    }
                case .ready:
                    if model.posts.isEmpty {
                        SDCard {
                            SDStateMessage(
                                systemImage: "square.and.pencil",
                                title: "아직 글이 없어요",
                                message: "첫 번째 글을 남겨 보세요.",
                                retryTitle: "글쓰기",
                                retry: { isComposing = true }
                            )
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(model.posts.enumerated()), id: \.element.id) { index, post in
                                NavigationLink(value: post) {
                                    PostRow(post: post)
                                }
                                .buttonStyle(.plain)
                                .task {
                                    if index == model.posts.count - 1 { await model.loadMore(store: store) }
                                }
                                if index < model.posts.count - 1 {
                                    SDMenuDivider(inset: 0)
                                }
                            }
                        }
                        .padding(.horizontal, SDSpace.l)
                        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))

                        if model.isLoadingMore {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
        .refreshable { await model.reload(store: store, showsLoading: false) }
        .task(id: model.filterKey) {
            await model.reload(store: store, showsLoading: true)
        }
        .task { await store.refresh() }
    }

    /// 앱에 등록한 학교를 바꿨을 때: 커뮤니티의 "우리 학교"도 바꿀지 묻는다.
    private var schoolMismatch: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            Text("등록한 학교가 바뀌었어요")
                .font(.sdSubStrong)
                .foregroundStyle(Color.sdText)
            Text(schoolError ?? "커뮤니티의 '우리 학교'도 \(profile.school.name)(으)로 바꿀까요? 30일에 한 번만 바꿀 수 있어요.")
                .font(.sdCaption)
                .foregroundStyle(schoolError == nil ? Color.sdSubText : Color.sdDanger)
            Button("우리 학교 바꾸기") {
                Task {
                    do {
                        try await store.changeSchool(to: profile.school)
                        schoolError = nil
                        await model.reload(store: store, showsLoading: false)
                    } catch {
                        schoolError = error.localizedDescription
                    }
                }
            }
            .font(.sdCaptionStrong)
            .foregroundStyle(Color.sdPrimary)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.top, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
    }
}

/// 글쓴이 줄: 게시판 · 닉네임 · 학교급 · 시간
struct PostMeta: View {
    let channel: String?
    let nickname: String
    let level: String
    let createdAt: String
    var isAuthor = false

    var body: some View {
        HStack(spacing: 6) {
            if let channel {
                SDTag(text: CommunityChannel.title(for: channel), foreground: .sdPrimary, background: .sdPrimarySoft)
            }
            Text(nickname)
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSecondaryText)
                .lineLimit(1)
            if isAuthor {
                SDTag(text: "글쓴이")
            }
            Text([level, CommunityTime.relative(createdAt)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

private struct PostRow: View {
    let post: CommunityPost

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            PostMeta(channel: post.channel, nickname: post.nickname, level: post.level, createdAt: post.created_at)
            Text(post.title)
                .font(.sdBodyStrong)
                .foregroundStyle(Color.sdText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(post.body)
                .font(.sdSub)
                .foregroundStyle(Color.sdSecondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: SDSpace.l) {
                Label("\(post.like_count)", systemImage: post.liked ? "heart.fill" : "heart")
                    .foregroundStyle(post.liked ? Color.sdPrimary : Color.sdSubText)
                    .accessibilityLabel("추천 \(post.like_count)")
                Label("\(post.comment_count)", systemImage: "bubble.right")
                    .foregroundStyle(Color.sdSubText)
                    .accessibilityLabel("댓글 \(post.comment_count)")
            }
            .font(.sdCaption)
            .monospacedDigit()
            .padding(.top, 2)
        }
        .padding(.vertical, SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
