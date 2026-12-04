import SwiftUI

struct MyView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.openURL) private var openURL

    @State private var showLogoutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                profile
                group {
                    row("쇼핑 취향", "slider.horizontal.3", route: .preferences, needsLogin: true)
                    row("검색 기록", "clock", route: .history, needsLogin: true)
                    row("AI 대화 기록", "bubble.left.and.bubble.right", route: .conversations)
                    row("알림", "bell", route: .notifications, needsLogin: true)
                    row("내 쿠폰", "ticket", route: .coupons, needsLogin: true)
                    row("요금제", "creditcard", route: .plans, last: true)
                }
                group {
                    row("제휴 링크 안내", "link", route: .affiliate)
                    row("개인정보·기록 관리", "lock", route: .privacy)
                    linkRow("개인정보 처리방침", app.config?.legal.privacyUrl)
                    linkRow("이용약관", app.config?.legal.termsUrl)
                    supportRow
                }
                if auth.isSignedIn {
                    group {
                        actionRow("로그아웃") { showLogoutConfirm = true }
                        actionRow("회원 탈퇴", color: Theme.Palette.danger, last: true) { showDeleteConfirm = true }
                    }
                }
                Text("\(Brand.name) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .textStyle(.caption, color: Theme.Palette.inkTertiary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.vertical, Theme.Space.md)
        }
        .screenBackground()
        .navigationTitle("마이")
        .confirmationDialog("로그아웃할까요?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("로그아웃", role: .destructive) { Task { await auth.signOut() } }
            Button("취소", role: .cancel) {}
        }
        .alert("정말 탈퇴할까요?", isPresented: $showDeleteConfirm) {
            Button("탈퇴하기", role: .destructive) { Task { await deleteAccount() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("계정과 관심 상품, 가격 알림, 검색·대화 기록이 모두 삭제되고 되돌릴 수 없어요.")
        }
        .disabled(isDeleting)
    }

    @ViewBuilder
    private var profile: some View {
        if let user = auth.user {
            HStack(spacing: Theme.Space.sm) {
                Image(systemName: "person.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.Palette.inkSecondary)
                    .frame(width: 56, height: 56)
                    .background(Theme.Palette.surface, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.displayName ?? "이름 없음").textStyle(.headline)
                    Text(user.email ?? (user.hasApple ? "Apple로 로그인" : "")).textStyle(.callout, color: Theme.Palette.inkSecondary)
                }
                Spacer()
                Tag(text: user.tier.uppercased())
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                Text("로그인하고 더 편하게 쓰세요").textStyle(.title)
                Text("관심 상품 저장, 가격 알림, 취향에 맞춘 추천을 쓸 수 있어요.")
                    .textStyle(.callout, color: Theme.Palette.inkSecondary)
                Button("로그인 / 회원가입") { app.showLogin = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, Theme.Space.xxs)
            }
        }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Theme.Space.md)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }

    private func rowLabel(_ title: String, _ icon: String?, trailing: String? = nil, color: Color = Theme.Palette.ink, chevron: String? = "chevron.right") -> some View {
        HStack(spacing: Theme.Space.sm) {
            if let icon {
                Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Theme.Palette.inkSecondary).frame(width: 24)
            }
            Text(title).textStyle(.body, color: color)
            Spacer()
            if let trailing { Text(trailing).textStyle(.callout, color: Theme.Palette.inkTertiary) }
            if let chevron {
                Image(systemName: chevron).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.Palette.inkTertiary)
            }
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func row(_ title: String, _ icon: String, route: MyRoute, needsLogin: Bool = false, last: Bool = false) -> some View {
        if needsLogin && !auth.isSignedIn {
            Button { app.showLogin = true } label: { rowLabel(title, icon, trailing: "로그인 필요") }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: Route.my(route)) { rowLabel(title, icon) }
                .buttonStyle(.plain)
        }
        if !last { Divider().overlay(Theme.Palette.line) }
    }

    @ViewBuilder
    private func linkRow(_ title: String, _ raw: String?) -> some View {
        if let raw, !raw.isEmpty, let url = URL(string: raw) {
            Button { openURL(url) } label: { rowLabel(title, "doc.text", chevron: "arrow.up.right") }
                .buttonStyle(.plain)
        } else {
            rowLabel(title, "doc.text", trailing: "준비 중", chevron: nil)
        }
        Divider().overlay(Theme.Palette.line)
    }

    @ViewBuilder
    private var supportRow: some View {
        let email = app.config?.legal.supportEmail ?? Brand.supportEmailFallback
        if !email.isEmpty, let url = URL(string: "mailto:\(email)") {
            Button { openURL(url) } label: { rowLabel("고객센터", "envelope", trailing: email, chevron: nil) }
                .buttonStyle(.plain)
        } else {
            rowLabel("고객센터", "envelope", trailing: "준비 중", chevron: nil)
        }
    }

    @ViewBuilder
    private func actionRow(_ title: String, color: Color = Theme.Palette.ink, last: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, nil, color: color, chevron: nil) }
            .buttonStyle(.plain)
        if !last { Divider().overlay(Theme.Palette.line) }
    }

    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await auth.deleteAccount()
            app.clearLocalHistory()
            app.compareTray = []
            app.show("탈퇴가 완료됐어요")
        } catch let error as APIError {
            app.show(error.message)
        } catch {}
    }
}
