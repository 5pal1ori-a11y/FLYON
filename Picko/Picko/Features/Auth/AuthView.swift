import AuthenticationServices
import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var isSignup = false
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var agreeAge = false
    @State private var agreeTerms = false
    @State private var agreePrivacy = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    /// 동의 전에 받은 Apple 인증 정보. 동의를 마치면 Apple 창을 다시 띄우지 않고 이어서 가입한다.
    @State private var pendingApple: (token: String, code: String?, name: String?)?

    private var consented: Bool { agreeAge && agreeTerms && agreePrivacy }
    private var emailValid: Bool { email.contains("@") && email.contains(".") && password.count >= 8 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Image(Brand.logoMark)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 40)
                            .foregroundStyle(Theme.Palette.ink)
                            .accessibilityHidden(true)
                        Text(isSignup ? "\(Brand.name) 시작하기" : "다시 만나서 반가워요")
                            .textStyle(.display)
                            .padding(.top, Theme.Space.sm)
                        Text("로그인하면 관심 상품과 가격 알림, 대화 기록을 기기 사이에서 이어 쓸 수 있어요.")
                            .textStyle(.callout, color: Theme.Palette.inkSecondary)
                    }

                    if isSignup { consentSection }

                    SignInWithAppleButton(isSignup ? .signUp : .signIn) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        handleApple(result)
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    .disabled(isWorking)
                    .onChange(of: consented) { _, agreed in
                        if agreed, let pending = pendingApple, !isWorking {
                            submitApple(token: pending.token, code: pending.code, name: pending.name)
                        }
                    }

                    if let pending = pendingApple {
                        Button("동의하고 Apple 계정으로 가입") {
                            submitApple(token: pending.token, code: pending.code, name: pending.name)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!consented || isWorking)
                    }

                    HStack(spacing: Theme.Space.sm) {
                        Rectangle().fill(Theme.Palette.line).frame(height: 1)
                        Text("또는 이메일").textStyle(.caption, color: Theme.Palette.inkTertiary).fixedSize()
                        Rectangle().fill(Theme.Palette.line).frame(height: 1)
                    }

                    VStack(spacing: Theme.Space.xs) {
                        if isSignup {
                            field("이름(선택)", text: $name).textContentType(.name)
                        }
                        field("이메일", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("비밀번호(8자 이상)", text: $password)
                            .textContentType(isSignup ? .newPassword : .password)
                            .font(TextStyle.body.font)
                            .modifier(SearchFieldBackground())
                    }

                    if let errorMessage {
                        NoticeBanner(text: errorMessage, kind: .warning)
                    }

                    Button {
                        Task { await submitEmail() }
                    } label: {
                        if isWorking { ProgressView().tint(Theme.Palette.onInk) } else { Text(isSignup ? "가입하기" : "로그인") }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!emailValid || isWorking || (isSignup && !consented))

                    Button {
                        isSignup.toggle()
                        errorMessage = nil
                    } label: {
                        Text(isSignup ? "이미 계정이 있어요. 로그인" : "처음이에요. 회원가입")
                            .textStyle(.callout, color: Theme.Palette.inkSecondary)
                            .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
                    }
                    .buttonStyle(.plain)
                }
                .padding(Theme.Space.screen)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
        }
    }

    private var consentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                let all = !consented
                agreeAge = all
                agreeTerms = all
                agreePrivacy = all
            } label: {
                consentLabel("모두 확인하고 동의해요", checked: consented, strong: true)
            }
            Divider().overlay(Theme.Palette.line)
            Button { agreeAge.toggle() } label: { consentLabel("(필수) 만 14세 이상이에요", checked: agreeAge) }
            HStack {
                Button { agreeTerms.toggle() } label: { consentLabel("(필수) 이용약관 동의", checked: agreeTerms) }
                legalLink(app.config?.legal.termsUrl)
            }
            HStack {
                Button { agreePrivacy.toggle() } label: { consentLabel("(필수) 개인정보 수집·이용 동의", checked: agreePrivacy) }
                legalLink(app.config?.legal.privacyUrl)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Space.md)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    private func consentLabel(_ text: String, checked: Bool, strong: Bool = false) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20))
                .foregroundStyle(checked ? Theme.Palette.ink : Theme.Palette.inkTertiary)
            Text(text).textStyle(strong ? .bodyStrong : .callout)
            Spacer(minLength: 0)
        }
        .frame(minHeight: Theme.minTouch)
        .contentShape(Rectangle())
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    @ViewBuilder
    private func legalLink(_ raw: String?) -> some View {
        if let raw, let url = URL(string: raw), !raw.isEmpty {
            Button("보기") { openURL(url) }
                .font(TextStyle.caption.font)
                .foregroundStyle(Theme.Palette.inkSecondary)
                .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
        }
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(TextStyle.body.font)
            .modifier(SearchFieldBackground())
    }

    private func submitEmail() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let address = email.trimmingCharacters(in: .whitespaces)
            if isSignup {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                try await auth.signUpWithEmail(email: address, password: password, name: trimmed.isEmpty ? nil : trimmed)
            } else {
                try await auth.signInWithEmail(email: address, password: password)
            }
            dismiss()
        } catch let error as APIError {
            errorMessage = error.message
        } catch {}
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = "Apple 로그인을 마치지 못했어요. 다시 시도해 주세요."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                errorMessage = "Apple 로그인 정보를 받지 못했어요."
                return
            }
            let code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
            let fullName = [credential.fullName?.familyName, credential.fullName?.givenName].compactMap { $0 }.joined()
            submitApple(token: token, code: code, name: fullName.isEmpty ? nil : fullName)
        }
    }

    private func submitApple(token: String, code: String?, name: String?) {
        // 버튼 콜백이 예전 화면 상태를 붙잡고 있을 수 있어, 동의 여부는 이 시점의 값으로 읽는다
        let agreed = agreeAge && agreeTerms && agreePrivacy
        Task {
            isWorking = true
            errorMessage = nil
            defer { isWorking = false }
            do {
                try await auth.signInWithApple(identityToken: token, authorizationCode: code, name: name, consented: agreed)
                pendingApple = nil
                dismiss()
            } catch let error as APIError {
                if error.code == "consent_required" {
                    // 처음 가입하는 Apple 계정: 동의 항목을 보여 주고, 모두 동의하면 바로 이어서 가입한다
                    isSignup = true
                    pendingApple = (token, code, name)
                    errorMessage = "처음 오셨네요. 아래 항목에 모두 동의하면 바로 가입돼요."
                } else {
                    pendingApple = nil
                    errorMessage = error.message
                }
            } catch {}
        }
    }
}
