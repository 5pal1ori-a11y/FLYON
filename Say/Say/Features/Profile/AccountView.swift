import AuthenticationServices
import SwiftUI

// 계정 만들기 · 로그인 (Apple 로 로그인) 과 주간 리그 순위.
// 가입 전에 무엇이 서버에 저장되는지 알리고 동의를 받는다. 만 14세 미만은 가입할 수 없다.

struct AccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var birthYear = 0
    @State private var agreed = false
    @State private var working = false
    @State private var message = ""

    private var thisYear: Int { Calendar.current.component(.year, from: Date()) }

    /// 생일이 지났는지 모르므로, 올해 확실히 만 14세 이상인 해만 통과시킨다. 태어난 해는 저장·전송하지 않는다.
    private var oldEnough: Bool { birthYear > 0 && thisYear - birthYear >= 15 }
    private var tooYoung: Bool { birthYear > 0 && !oldEnough }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("계정 만들기")
                        .font(SayFont.title)
                        .foregroundStyle(SayColor.text)
                    Text("기록을 안전하게 보관하고, 다른 기기에서 이어서 학습하고, 주간 리그 순위에 참여할 수 있어요.")
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, Space.xl)

                VStack(alignment: .leading, spacing: Space.m) {
                    Text("서버에 저장되는 정보")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                    row("person.fill", "닉네임 '\(store.data.nickname)'과 프로필 색. 리그에서 주간 XP와 함께 다른 사용자에게 보여요.")
                    row("chart.bar.fill", "학습 진행 상황, XP, 저장한 단어 같은 학습 기록 백업.")
                    row("lock.fill", "Apple 계정을 구분하는 값은 알아볼 수 없게 바꿔서(해시) 저장해요. 이메일과 이름은 받지 않아요.")
                    row("bubble.left.fill", "AI 회화에서 말한 문장은 백업에 넣지 않아요.")
                    row("trash.fill", "프로필의 '계정 삭제'로 서버 기록을 언제든 모두 지울 수 있어요.")
                }
                .padding(Space.l)
                .background(SayColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))

                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        Text("태어난 해")
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                        Spacer()
                        Picker("태어난 해", selection: $birthYear) {
                            Text("선택").tag(0)
                            ForEach((thisYear - 90...thisYear - 5).reversed(), id: \.self) { year in
                                Text(String(year) + "년").tag(year)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(SayColor.primary)
                    }
                    Text(tooYoung
                         ? "만 14세 미만은 보호자 동의 절차가 아직 없어서 계정을 만들 수 없어요. 계정 없이도 모든 학습은 그대로 쓸 수 있어요."
                         : "만 14세 이상만 계정을 만들 수 있어요. 태어난 해는 확인에만 쓰고 저장하지 않아요.")
                        .font(SayFont.caption)
                        .foregroundStyle(tooYoung ? SayColor.danger : SayColor.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Toggle(isOn: $agreed) {
                    Text("위 내용을 확인했고 동의해요")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                }
                .tint(SayColor.primary)
                .disabled(!oldEnough)

                if !message.isEmpty {
                    Text(message)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ZStack {
                    SignInWithAppleButton(.continue) { request in
                        request.requestedScopes = []   // 이메일·이름을 요청하지 않는다
                    } onCompletion: { result in
                        handle(result)
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    .disabled(!(oldEnough && agreed) || working)
                    .opacity(oldEnough && agreed ? 1 : 0.35)
                    if working { ProgressView().tint(.white) }
                }

                Button("나중에 하기") { dismiss() }
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.sub)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .pagePadding()
            .padding(.bottom, Space.xl)
        }
        .background(SayColor.background)
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SayColor.primary)
                .frame(width: 20)
            Text(text)
                .font(SayFont.caption)
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func handle(_ result: Result<ASAuthorization, Error>) {
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8) else {
            // 사용자가 취소한 경우에는 아무 안내도 띄우지 않는다.
            if case .failure(let error) = result, (error as? ASAuthorizationError)?.code != .canceled {
                message = "Apple 로그인에 실패했어요. 다시 시도해 주세요."
            }
            return
        }
        working = true
        message = ""
        Task {
            let failure = await store.signIn(identityToken: identityToken)
            await MainActor.run {
                working = false
                if let failure {
                    message = failure
                } else {
                    dismiss()
                }
            }
        }
    }
}

// MARK: - 주간 리그 순위

struct LeagueView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var board: LeagueBoard? = nil
    @State private var failed = ""
    @State private var showAccount = false
    @State private var reported: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("주간 리그")
                        .font(SayFont.title)
                        .foregroundStyle(SayColor.text)
                    Text(board.map { "\($0.players)명 참여 · 매주 월요일에 다시 시작" } ?? "이번 주에 모은 XP 순위")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }
                Spacer()
                CircleIconButton(icon: "xmark", size: 36) { dismiss() }
                    .accessibilityLabel("닫기")
            }
            .pagePadding()
            .padding(.top, Space.xl)
            .padding(.bottom, Space.l)

            if !store.isLoggedIn && !DebugShot.isActive {
                loggedOut
            } else if let board {
                list(board)
            } else if !failed.isEmpty {
                VStack(spacing: Space.l) {
                    Spacer()
                    Text(failed)
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                        .multilineTextAlignment(.center)
                    Button("다시 시도") { load() }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(width: 160)
                    Spacer()
                }
                .pagePadding()
            } else {
                Spacer()
                ProgressView()
                Spacer()
            }
        }
        .background(SayColor.background)
        .onAppear(perform: load)
        .sheet(isPresented: $showAccount, onDismiss: load) {
            AccountSheet().environmentObject(store)
        }
    }

    private var loggedOut: some View {
        VStack(spacing: Space.l) {
            Spacer()
            Image(systemName: "trophy.fill")
                .font(.system(size: 48))
                .foregroundStyle(SayColor.primary)
            Text("계정을 만들면 다른 학습자와\n주간 XP 순위를 겨룰 수 있어요")
                .font(SayFont.heading)
                .foregroundStyle(SayColor.text)
                .multilineTextAlignment(.center)
            Text("지금 등급: \(store.league.name) · 이번 주 \(store.weeklyXP) XP")
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
            Spacer()
            Button("계정 만들기 · 로그인") { showAccount = true }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.bottom, Space.l)
        }
        .pagePadding()
    }

    private func list(_ board: LeagueBoard) -> some View {
        ScrollView {
            VStack(spacing: Space.s) {
                HStack(spacing: Space.m) {
                    Image(systemName: store.league.icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 46, height: 46)
                        .background(Color.white.opacity(0.2))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(board.my_rank > 0 ? "내 순위 \(board.my_rank)위" : "이번 주에 XP를 모으면 순위에 올라요")
                            .font(SayFont.bodyBold)
                            .foregroundStyle(Color.white)
                        Text("\(store.league.name) · \(board.my_xp) XP")
                            .font(SayFont.caption)
                            .foregroundStyle(Color.white.opacity(0.85))
                    }
                    Spacer()
                }
                .padding(Space.l)
                .background(SayColor.primary)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .padding(.bottom, Space.s)

                if board.rows.isEmpty {
                    Text("아직 이번 주 기록이 없어요. 첫 번째로 순위에 올라 보세요.")
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                        .padding(.top, Space.xl)
                }
                ForEach(board.rows) { row in
                    HStack(spacing: Space.m) {
                        Text("\(row.rank)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(row.rank <= 3 ? SayColor.primary : SayColor.sub)
                            .frame(width: 28)
                            .monospacedDigit()
                        Text(String(row.nickname.prefix(1)).uppercased())
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                            .background(AppStore.avatarColors[min(max(0, row.avatar), AppStore.avatarColors.count - 1)])
                            .clipShape(Circle())
                        Text(row.nickname + (row.me ? " (나)" : ""))
                            .font(row.me ? SayFont.bodyBold : SayFont.body)
                            .foregroundStyle(SayColor.text)
                            .lineLimit(1)
                        Spacer(minLength: Space.s)
                        Text("\(row.xp) XP")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SayColor.primary)
                            .monospacedDigit()
                        if !row.me {
                            Menu {
                                Button(reported.contains(row.user_id) ? "신고했어요" : "부적절한 닉네임 신고", role: .destructive) {
                                    reported.insert(row.user_id)
                                    Task { await store.reportUser(row.user_id) }
                                }
                                .disabled(reported.contains(row.user_id))
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(SayColor.locked)
                                    .frame(width: 30, height: 36)
                            }
                            .accessibilityLabel("더 보기")
                        } else {
                            Color.clear.frame(width: 30, height: 36)
                        }
                    }
                    .padding(.horizontal, Space.m)
                    .frame(height: 56)
                    .background(row.me ? SayColor.light : SayColor.background)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                }
                Text("상위 30명까지 보여요. 순위는 학습 후 몇 초 뒤에 반영돼요.")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
                    .padding(.top, Space.m)
            }
            .pagePadding()
            .padding(.bottom, Space.xl)
        }
    }

    private func load() {
        if DebugShot.isActive {
            // 화면 확인용 예시 순위 (실제 서버 데이터가 아니다)
            board = LeagueBoard(week: "", rows: [
                LeagueRow(rank: 1, user_id: "s1", nickname: "예시_하늘", avatar: 1, xp: 620, me: false),
                LeagueRow(rank: 2, user_id: "s2", nickname: "예시_준호", avatar: 4, xp: 410, me: false),
                LeagueRow(rank: 3, user_id: "me", nickname: store.data.nickname, avatar: 0, xp: store.weeklyXP, me: true),
                LeagueRow(rank: 4, user_id: "s3", nickname: "예시_Sora", avatar: 2, xp: 90, me: false),
            ], my_xp: store.weeklyXP, my_rank: 3, players: 4)
            return
        }
        guard store.isLoggedIn else { return }
        failed = ""
        Task {
            await store.syncNow()
            do {
                let result = try await store.leagueBoard()
                await MainActor.run { board = result }
            } catch let error as AccountError {
                await MainActor.run { failed = error.message }
            } catch {
                await MainActor.run { failed = AccountError.server.message }
            }
        }
    }
}
