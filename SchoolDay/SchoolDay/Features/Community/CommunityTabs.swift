import SwiftUI

// MARK: - 위쪽 메뉴: 피드 · 인기 · 채널 · 내 활동

struct CommunityTabBar: View {
    @Binding var selection: CommunityView.Tab

    var body: some View {
        HStack(spacing: SDSpace.xl) {
            ForEach(CommunityView.Tab.allCases) { tab in
                let isSelected = selection == tab
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.title)
                            .font(.system(.body, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Color.sdText : Color.sdSubText)
                        Capsule()
                            .fill(isSelected ? Color.sdHero : Color.clear)
                            .frame(height: 3)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, SDSpace.xl)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.sdSeparator).frame(height: 1)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - 이번 주 인기 (가로로 넘겨 보는 카드)

struct HotStrip: View {
    let posts: [CommunityPost]
    let isSample: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(Color(light: 0xF2683C, dark: 0xF58A63))
                Text("이번 주 인기").font(.sdCardTitle).foregroundStyle(Color.sdText)
            }
            .padding(.horizontal, SDSpace.xs)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SDSpace.s) {
                    ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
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
}

// MARK: - 글 목록 (로딩 · 오류 · 빈 상태 포함)

struct PostFeedList: View {
    let model: CommunityFeedModel
    let isSample: Bool
    var ranked = false
    let emptyTitle: String
    let emptyMessage: String

    @Environment(CommunityStore.self) private var store

    var body: some View {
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
                    SDStateMessage(systemImage: "square.and.pencil", title: emptyTitle, message: emptyMessage)
                }
            } else {
                LazyVStack(spacing: 0) {
                ForEach(Array(model.posts.enumerated()), id: \.element.id) { index, post in
                    NavigationLink(value: post) {
                        HStack(alignment: .top, spacing: SDSpace.m) {
                            if ranked {
                                Text("\(index + 1)")
                                    .font(.system(.title3, design: .rounded, weight: .bold))
                                    .foregroundStyle(index < 3 ? Color.sdPrimary : Color.sdSubText)
                                    .frame(width: 24)
                                    .padding(.top, SDSpace.l)
                            }
                            PostRow(post: post)
                        }
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isSample)
                    .task {
                        if index == model.posts.count - 1 { await model.loadMore(store: store) }
                    }
                }
                if model.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, SDSpace.m)
                }
                }
            }
        }
    }
}

// MARK: - 채널

struct ChannelsTab: View {
    let isSample: Bool
    @Environment(CommunityStore.self) private var store

    private let columns = Array(repeating: GridItem(.flexible(), spacing: SDSpace.s), count: 4)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // 학교별 채널: 내가 등록한 학교
                VStack(alignment: .leading, spacing: SDSpace.s) {
                    SDSectionHeader(title: "우리 학교")
                    NavigationLink(value: CommunityRoute.school) {
                        HStack(spacing: SDSpace.m) {
                            SDIconTile(systemImage: "building.columns", size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("우리 학교 채널")
                                    .font(.sdBodyStrong)
                                    .foregroundStyle(Color.sdText)
                                Text("같은 학교로 등록한 친구들의 글만 모아 봐요.")
                                    .font(.sdCaption)
                                    .foregroundStyle(Color.sdSubText)
                            }
                            Spacer(minLength: SDSpace.s)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.sdSubText.opacity(0.6))
                        }
                        .padding(SDSpace.l)
                        .sdCard()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isSample)
                }

                let subscribed = CommunityChannel.all.filter { store.isSubscribed($0.id) }
                if !subscribed.isEmpty {
                    VStack(alignment: .leading, spacing: SDSpace.s) {
                        SDSectionHeader(title: "구독한 채널", detail: "\(subscribed.count)개")
                        grid(subscribed)
                    }
                }

                VStack(alignment: .leading, spacing: SDSpace.s) {
                    SDSectionHeader(title: "주제별 채널")
                    grid(CommunityChannel.all)
                    Text("채널에 들어가 별표를 누르면 구독할 수 있어요. 구독 목록은 이 기기에만 저장돼요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.horizontal, SDSpace.xs)
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.l)
            .padding(.bottom, 96)
        }
    }

    private func grid(_ channels: [CommunityChannel]) -> some View {
        LazyVGrid(columns: columns, spacing: SDSpace.m) {
            ForEach(channels) { channel in
                NavigationLink(value: CommunityRoute.channel(channel.id)) {
                    VStack(spacing: SDSpace.s) {
                        SDIconTile(systemImage: channel.systemImage, size: 52)
                            .overlay(alignment: .topTrailing) {
                                if store.isSubscribed(channel.id) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 18, height: 18)
                                        .background(Color(light: 0xF5B400, dark: 0xE0A800), in: Circle())
                                        .offset(x: 5, y: -5)
                                }
                            }
                        Text(channel.title)
                            .font(.sdCaptionStrong)
                            .foregroundStyle(Color.sdSecondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 88)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(!isSample)
            }
        }
        .padding(.vertical, SDSpace.m)
        .padding(.horizontal, SDSpace.s)
        .sdCard()
    }
}

/// 한 게시판 (또는 우리 학교)의 글 목록
struct ChannelFeedView: View {
    let channel: String?
    let schoolOnly: Bool
    let isSample: Bool

    @Environment(CommunityStore.self) private var store
    @State private var model: CommunityFeedModel
    @State private var isComposing = false

    init(channel: String?, schoolOnly: Bool, isSample: Bool) {
        self.channel = channel
        self.schoolOnly = schoolOnly
        self.isSample = isSample
        _model = State(initialValue: CommunityFeedModel(scope: schoolOnly ? .school : .all, channel: channel))
    }

    private var info: CommunityChannel? { channel.flatMap { id in CommunityChannel.all.first { $0.id == id } } }
    private var title: String { schoolOnly ? "우리 학교" : (info?.title ?? "채널") }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                HStack(spacing: SDSpace.m) {
                    SDIconTile(systemImage: schoolOnly ? "building.columns" : (info?.systemImage ?? "bubble.left"), size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.sdSection).foregroundStyle(Color.sdText)
                        Text(schoolOnly ? "같은 학교 친구들의 글" : "전국 친구들의 \(title) 글")
                            .font(.sdCaption)
                            .foregroundStyle(Color.sdSubText)
                    }
                    Spacer()
                    if let channel {
                        let subscribed = store.isSubscribed(channel)
                        Button {
                            store.toggleSubscription(channel)
                        } label: {
                            Label(subscribed ? "구독 중" : "구독", systemImage: subscribed ? "star.fill" : "star")
                                .font(.sdCaptionStrong)
                                .foregroundStyle(subscribed ? Color.white : Color.sdPrimary)
                                .padding(.horizontal, SDSpace.m)
                                .frame(minHeight: 34)
                                .background(subscribed ? Color.sdHero : Color.sdPrimarySoft, in: Capsule())
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: subscribed)
                    }
                }

                HStack(spacing: SDSpace.s) {
                    ForEach(CommunityFeedModel.Sort.allCases) { sort in
                        SDChip(title: sort.title, isSelected: model.sort == sort) { model.sort = sort }
                    }
                    Spacer()
                }
                .padding(.vertical, -SDSpace.xs)

                PostFeedList(model: model, isSample: isSample, ranked: model.sort == .popular,
                             emptyTitle: "아직 글이 없어요", emptyMessage: "이 채널의 첫 글을 남겨 보세요.")
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, 96)
        }
        .background(Color.sdBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { if !isSample { await model.reload(store: store, showsLoading: false) } }
        .task(id: model.filterKey) {
            if isSample { model.showSample() } else { await model.reload(store: store, showsLoading: true) }
        }
        .overlay(alignment: .bottomTrailing) {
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
        .sheet(isPresented: $isComposing) {
            ComposeSheet(initialChannel: channel) { model.insert($0) }
        }
    }
}

// MARK: - 내 활동

struct ActivityTab: View {
    let isSample: Bool

    enum Section: String, CaseIterable, Identifiable {
        case posts, comments, likes, channels
        var id: String { rawValue }
        var title: String {
            switch self {
            case .posts: return "내 글"
            case .comments: return "내 댓글"
            case .likes: return "추천한 글"
            case .channels: return "구독"
            }
        }
    }

    @Environment(CommunityStore.self) private var store
    @State private var section: Section = .posts
    @State private var myPosts = CommunityFeedModel(endpoint: "/me/posts")
    @State private var liked = CommunityFeedModel(endpoint: "/me/likes")
    @State private var comments: LoadState<[MyComment]> = .loading

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                Picker("내 활동", selection: $section) {
                    ForEach(Section.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                switch section {
                case .posts:
                    PostFeedList(model: myPosts, isSample: isSample, emptyTitle: "아직 쓴 글이 없어요", emptyMessage: "오른쪽 아래 글쓰기로 시작해 보세요.")
                case .likes:
                    PostFeedList(model: liked, isSample: isSample, emptyTitle: "추천한 글이 없어요", emptyMessage: "마음에 드는 글에 하트를 눌러 보세요.")
                case .comments:
                    commentList
                case .channels:
                    channelList
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.l)
            .padding(.bottom, 96)
        }
        .refreshable { await load(force: true) }
        .task(id: section) { await load(force: false) }
    }

    private func load(force: Bool) async {
        switch section {
        case .posts:
            if isSample { myPosts.showSample() } else { await myPosts.reload(store: store, showsLoading: !force) }
        case .likes:
            if isSample { liked.showSample() } else { await liked.reload(store: store, showsLoading: !force) }
        case .comments:
            guard !isSample, let token = store.session else {
                comments = .loaded([])
                return
            }
            if !force { comments = .loading }
            do {
                let response: MyCommentsResponse = try await CommunityAPI.request("GET", "/me/comments", token: token)
                comments = .loaded(response.comments)
            } catch {
                store.handle(error)
                comments = .failed(error.localizedDescription)
            }
        case .channels:
            break
        }
    }

    @ViewBuilder
    private var commentList: some View {
        switch comments {
        case .loading:
            SDCard { SDLoading() }
        case .failed(let message):
            SDCard {
                SDStateMessage(systemImage: "exclamationmark.triangle", title: "댓글을 불러오지 못했어요", message: message,
                               retry: { Task { await load(force: false) } })
            }
        case .loaded(let list):
            if list.isEmpty {
                SDCard { SDStateMessage(systemImage: "bubble.right", title: "아직 쓴 댓글이 없어요") }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                        NavigationLink(value: item.post) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.body)
                                    .font(.sdBody)
                                    .foregroundStyle(Color.sdText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text("원글: \(item.post.title) · \(CommunityTime.relative(item.created_at))")
                                    .font(.sdCaption)
                                    .foregroundStyle(Color.sdSubText)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, SDSpace.m)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < list.count - 1 { SDMenuDivider(inset: 0) }
                    }
                }
                .padding(.horizontal, SDSpace.l)
                .sdCard()
            }
        }
    }

    @ViewBuilder
    private var channelList: some View {
        let subscribed = CommunityChannel.all.filter { store.isSubscribed($0.id) }
        if subscribed.isEmpty {
            SDCard {
                SDStateMessage(systemImage: "star", title: "구독한 채널이 없어요", message: "채널 탭에서 관심 있는 채널을 구독해 보세요.")
            }
        } else {
            SDMenuGroup {
                ForEach(Array(subscribed.enumerated()), id: \.element.id) { index, channel in
                    NavigationLink(value: CommunityRoute.channel(channel.id)) {
                        SDMenuRow(systemImage: channel.systemImage, title: channel.title)
                    }
                    .buttonStyle(.plain)
                    if index < subscribed.count - 1 { SDMenuDivider() }
                }
            }
        }
    }
}

// MARK: - 검색

struct CommunitySearchView: View {
    @Environment(CommunityStore.self) private var store
    @State private var text = ""
    @State private var model = CommunityFeedModel()
    @State private var searched = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SDSpace.l) {
                if !searched {
                    SDCard {
                        SDStateMessage(systemImage: "magnifyingglass", title: "제목이나 내용으로 찾아보세요",
                                       message: "두 글자 이상 입력하고 검색을 눌러요.")
                    }
                } else {
                    PostFeedList(model: model, isSample: false, emptyTitle: "검색 결과가 없어요",
                                 emptyMessage: "다른 단어로 다시 찾아보세요.")
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.l)
            .padding(.bottom, SDSpace.xxl)
        }
        .background(Color.sdBackground)
        .navigationTitle("글 검색")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "제목 · 내용 검색")
        .onSubmit(of: .search) {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 2 else { return }
            searched = true
            model.keyword = trimmed
        }
        .task(id: model.filterKey) {
            if searched { await model.reload(store: store, showsLoading: true) }
        }
    }
}
