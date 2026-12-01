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
    /// 전체 게시판 · 최신순일 때 위에 보여 주는 이번 주 인기 글
    private(set) var hot: [CommunityPost] = []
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
            if channel == nil && sort == .latest {
                var hotQuery = query()
                hotQuery["sort"] = "popular"
                let popular: PostsResponse? = try? await CommunityAPI.request("GET", "/posts", query: hotQuery, token: token)
                hot = Array((popular?.posts ?? []).filter { $0.like_count > 0 }.prefix(5))
            } else {
                hot = []
            }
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

    /// 스크린샷 모드(디버그 전용): 예시 글로 목록을 채운다.
    func showSample() {
        posts = DebugScreenshot.samplePosts.filter { channel == nil || $0.channel == channel }
        hot = channel == nil && sort == .latest
            ? Array(DebugScreenshot.samplePosts.sorted { $0.like_count > $1.like_count }.prefix(3)) : []
        canLoadMore = false
        phase = .ready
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

    /// 스크린샷 모드(디버그 전용)에서 예시 글로 목록 화면을 보여 준다.
    private var isSample: Bool { DebugScreenshot.screen == "community-feed" }

    var body: some View {
        NavigationStack {
            Group {
                if isSample {
                    feed
                } else if !CommunityAPI.isConfigured {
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
            SDIconTile(systemImage: systemImage, size: 36)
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

                boards

                if !model.hot.isEmpty {
                    hotStrip
                }

                HStack(spacing: SDSpace.s) {
                    Text(model.channel.map { CommunityChannel.title(for: $0) } ?? "전체 글")
                        .font(.sdSection)
                        .foregroundStyle(Color.sdText)
                    Spacer()
                    ForEach(CommunityFeedModel.Sort.allCases) { sort in
                        SDChip(title: sort.title, isSelected: model.sort == sort) { model.sort = sort }
                    }
                }
                .padding(.horizontal, SDSpace.xs)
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
                        ForEach(Array(model.posts.enumerated()), id: \.element.id) { index, post in
                            NavigationLink(value: post) {
                                PostRow(post: post)
                            }
                            .buttonStyle(.plain)
                            .allowsHitTesting(!isSample)
                            .task {
                                if index == model.posts.count - 1 { await model.loadMore(store: store) }
                            }
                        }
                        if model.isLoadingMore {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, 96)
        }
        .refreshable {
            if !isSample { await model.reload(store: store, showsLoading: false) }
        }
        .task(id: model.filterKey) {
            if isSample { model.showSample() } else { await model.reload(store: store, showsLoading: true) }
        }
        .task {
            if !isSample { await store.refresh() }
        }
        .overlay(alignment: .bottomTrailing) {
            // 글쓰기: 엄지가 닿는 오른쪽 아래에 항상 떠 있다.
            Button {
                isComposing = true
            } label: {
                Label("글쓰기", systemImage: "pencil")
                    .font(.sdSubStrong)
                    .foregroundStyle(.white)
                    .padding(.horizontal, SDSpace.xl)
                    .frame(height: 52)
                    .background(Color.sdHero, in: Capsule())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!isSample)
            .padding(.trailing, SDSpace.xl)
            .padding(.bottom, SDSpace.l)
        }
    }

    /// 이번 주 인기 글: 가로로 넘겨 보는 카드
    private var hotStrip: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(Color(light: 0xF2683C, dark: 0xF58A63))
                Text("이번 주 인기").font(.sdCardTitle).foregroundStyle(Color.sdText)
            }
            .padding(.horizontal, SDSpace.xs)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SDSpace.s) {
                    ForEach(Array(model.hot.enumerated()), id: \.element.id) { index, post in
                        NavigationLink(value: post) {
                            VStack(alignment: .leading, spacing: SDSpace.s) {
                                HStack {
                                    Text("\(index + 1)")
                                        .font(.sdNumber)
                                        .foregroundStyle(Color.sdPrimary)
                                    Spacer()
                                    SDTag(text: CommunityChannel.title(for: post.channel))
                                }
                                Text(post.title)
                                    .font(.sdSubStrong)
                                    .foregroundStyle(Color.sdText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                HStack(spacing: SDSpace.m) {
                                    Label("\(post.like_count)", systemImage: "heart.fill")
                                    Label("\(post.comment_count)", systemImage: "bubble.right")
                                }
                                .font(.sdCaptionStrong)
                                .monospacedDigit()
                                .foregroundStyle(Color.sdSubText)
                            }
                            .padding(SDSpace.m)
                            .frame(width: 200, height: 128, alignment: .topLeading)
                            .sdCard()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(!isSample)
                    }
                }
                .padding(.horizontal, SDSpace.xl)
            }
            .padding(.horizontal, -SDSpace.xl)
        }
    }

    /// 게시판 고르기: 아이콘 타일을 가로로 넘겨 가며 고른다.
    private var boards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: SDSpace.xs) {
                boardButton(id: nil, title: "전체", systemImage: "square.grid.2x2")
                ForEach(CommunityChannel.all) { channel in
                    boardButton(id: channel.id, title: channel.title, systemImage: channel.systemImage)
                }
            }
            .padding(.horizontal, SDSpace.l)
        }
        .padding(.horizontal, -SDSpace.xl)
    }

    private func boardButton(id: String?, title: String, systemImage: String) -> some View {
        let isSelected = model.channel == id
        return Button {
            model.channel = id
        } label: {
            VStack(spacing: 6) {
                SDIconTile(systemImage: systemImage, size: 52)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 52 * 0.3, style: .continuous)
                                .strokeBorder(Color.sdHero, lineWidth: 2)
                        }
                    }
                Text(title)
                    .font(isSelected ? .sdCaptionStrong : .sdCaption)
                    .foregroundStyle(isSelected ? Color.sdPrimary : Color.sdSecondaryText)
                    .lineLimit(1)
            }
            .frame(width: 68)
            .frame(minHeight: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

/// 글쓴이 표식: 학교급 첫 글자를 넣은 파스텔 원 (사진·실명을 쓰지 않는다)
struct AuthorBadge: View {
    let level: String
    var size: CGFloat = 36

    private var tone: SDTone {
        switch level {
        case "초등": return SubjectColor.palette[1]
        case "중등": return SubjectColor.palette[2]
        case "고등": return SubjectColor.palette[0]
        default: return SubjectColor.neutral
        }
    }

    var body: some View {
        Text(level.isEmpty ? "?" : String(level.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(tone.ink)
            .frame(width: size, height: size)
            .background(tone.fill, in: Circle())
            .accessibilityHidden(true)
    }
}

/// 글쓴이 줄: 닉네임 · 학교급 · 시간
struct PostMeta: View {
    let nickname: String
    let level: String
    let createdAt: String
    var isAuthor = false
    var badgeSize: CGFloat = 36

    var body: some View {
        HStack(spacing: SDSpace.s) {
            AuthorBadge(level: level, size: badgeSize)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(nickname)
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdText)
                        .lineLimit(1)
                    if isAuthor { SDTag(text: "글쓴이", foreground: .sdPrimary, background: .sdPrimarySoft) }
                }
                Text([level.isEmpty ? "" : "\(level)학생", CommunityTime.relative(createdAt)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 글 목록의 한 장
private struct PostRow: View {
    let post: CommunityPost

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            HStack(alignment: .top) {
                PostMeta(nickname: post.nickname, level: post.level, createdAt: post.created_at)
                SDTag(
                    text: CommunityChannel.title(for: post.channel),
                    foreground: .sdSecondaryText, background: .sdFill
                )
            }
            VStack(alignment: .leading, spacing: SDSpace.xs) {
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
            }
            HStack(spacing: SDSpace.l) {
                Label("\(post.like_count)", systemImage: post.liked ? "heart.fill" : "heart")
                    .foregroundStyle(post.liked ? Color.sdPrimary : Color.sdSubText)
                    .accessibilityLabel("추천 \(post.like_count)")
                Label("\(post.comment_count)", systemImage: "bubble.right")
                    .foregroundStyle(Color.sdSubText)
                    .accessibilityLabel("댓글 \(post.comment_count)")
                if post.mine {
                    Spacer()
                    Text("내 글").font(.sdMicro).foregroundStyle(Color.sdSubText)
                }
            }
            .font(.sdCaptionStrong)
            .monospacedDigit()
        }
        .padding(SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sdCard()
        .contentShape(Rectangle())
    }
}
