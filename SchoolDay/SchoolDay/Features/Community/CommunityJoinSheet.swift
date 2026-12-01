import AuthenticationServices
import SwiftUI

/// 커뮤니티 가입: 나이 확인 → 닉네임 → 동의 → Apple로 로그인.
///
/// 생년월일은 만 14세 이상인지 이 기기에서 계산하는 데만 쓰고 저장하거나 서버로 보내지 않는다.
/// 만 14세 미만으로 확인되면, 14세가 되는 날짜만 기기에 남겨 그때까지 가입을 막는다.
struct CommunityJoinSheet: View {
    let school: School

    @Environment(CommunityStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var birthday = CommunityAgeGate.defaultBirthday
    @State private var didPickBirthday = false
    @State private var nickname = ""
    @State private var agreedTerms = false
    @State private var agreedRules = false
    @State private var blockedUntil = CommunityAgeGate.blockedUntil
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var trimmedNickname: String { nickname.trimmingCharacters(in: .whitespaces) }

    private var isNicknameValid: Bool {
        trimmedNickname.range(of: "^[가-힣A-Za-z0-9_]{2,10}$", options: .regularExpression) != nil
    }

    private var canContinue: Bool {
        blockedUntil == nil && didPickBirthday && isNicknameValid && agreedTerms && agreedRules && !isWorking
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    if let blockedUntil {
                        underAge(until: blockedUntil)
                    } else {
                        form
                    }
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.vertical, SDSpace.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.sdBackground)
            .navigationTitle("커뮤니티 시작하기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .presentationBackground(Color.sdBackground)
    }

    @ViewBuilder
    private var form: some View {
        SDFieldGroup(label: "생년월일") {
            DatePicker(
                "생년월일", selection: $birthday,
                in: CommunityAgeGate.earliest...Date(), displayedComponents: .date
            )
            .environment(\.locale, SDCalendar.locale)
            .frame(minHeight: 52)
            .onChange(of: birthday) { _, _ in didPickBirthday = true }
        }
        Text("만 14세 이상인지 확인하는 데만 쓰고, 저장하거나 서버로 보내지 않아요.")
            .font(.sdCaption)
            .foregroundStyle(Color.sdSubText)
            .padding(.horizontal, SDSpace.xs)
            .padding(.top, -SDSpace.s)

        SDFieldGroup(label: "닉네임") {
            TextField("한글 · 영문 · 숫자 2~10자", text: $nickname)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 52)
        }
        Text("글에는 닉네임과 학교급(\(CommunityStore.level(for: school)))만 보여요. 실명이나 학교 이름을 닉네임에 넣지 마세요.")
            .font(.sdCaption)
            .foregroundStyle(Color.sdSubText)
            .padding(.horizontal, SDSpace.xs)
            .padding(.top, -SDSpace.s)

        SDFieldGroup(label: "동의") {
            Toggle(isOn: $agreedTerms) {
                Text("이용약관과 개인정보 처리방침에 동의해요").font(.sdSub)
            }
            .frame(minHeight: 52)
            SDMenuDivider(inset: 0)
            Toggle(isOn: $agreedRules) {
                Text("커뮤니티 규칙을 지킬게요").font(.sdSub)
            }
            .frame(minHeight: 52)
        }
        .tint(Color.sdHero)

        HStack(spacing: SDSpace.l) {
            NavigationLink("이용약관") { LegalDocumentView(document: .terms) }
            NavigationLink("개인정보 처리방침") { LegalDocumentView(document: .privacy) }
            NavigationLink("커뮤니티 규칙") { LegalDocumentView(document: .community) }
        }
        .font(.sdCaptionStrong)
        .foregroundStyle(Color.sdPrimary)
        .padding(.horizontal, SDSpace.xs)

        if let errorMessage {
            Text(errorMessage)
                .font(.sdCaption)
                .foregroundStyle(Color.sdDanger)
                .padding(.horizontal, SDSpace.xs)
        }

        SignInWithAppleButton(.continue) { request in
            // 이름·이메일은 받지 않는다.
            request.requestedScopes = []
        } onCompletion: { result in
            handle(result)
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 54)
        .clipShape(RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .disabled(!canContinue)
        .opacity(canContinue ? 1 : 0.35)
        .overlay { if isWorking { ProgressView().tint(.white) } }
        .padding(.top, SDSpace.s)

        Text(canContinue ? "Apple 계정의 이름과 이메일은 받지 않아요." : "생년월일, 닉네임, 동의를 모두 채우면 계속할 수 있어요.")
            .font(.sdCaption)
            .foregroundStyle(Color.sdSubText)
            .frame(maxWidth: .infinity)
    }

    private func underAge(until date: Date) -> some View {
        VStack(spacing: SDSpace.m) {
            Image(systemName: "hourglass")
                .font(.title2)
                .foregroundStyle(Color.sdPrimary)
                .frame(width: 64, height: 64)
                .background(Color.sdPrimarySoft, in: Circle())
            Text("커뮤니티는 만 14세부터 쓸 수 있어요")
                .font(.sdCardTitle)
                .foregroundStyle(Color.sdText)
            Text("\(SDCalendar.string(date, "yyyy년 M월 d일"))부터 가입할 수 있어요.\n급식 · 시간표 · 학사 일정은 지금처럼 그대로 쓸 수 있어요.")
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SDSpace.xxl)
        .padding(.horizontal, SDSpace.l)
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
    }

    private func handle(_ result: Result<ASAuthorization, Error>) {
        // 로그인 창이 뜨기 전에 나이를 한 번 더 확인한다.
        if let until = CommunityAgeGate.check(birthday: birthday) {
            blockedUntil = until
            return
        }
        switch result {
        case .failure(let error):
            // 사용자가 창을 닫은 경우는 오류로 보여 주지 않는다.
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = "Apple 로그인에 실패했어요. 다시 시도해 주세요."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
                errorMessage = "Apple 로그인 정보를 받지 못했어요."
                return
            }
            isWorking = true
            errorMessage = nil
            Task {
                do {
                    try await store.join(identityToken: token, nickname: trimmedNickname, school: school)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
                isWorking = false
            }
        }
    }
}

/// 만 14세 확인. 생년월일 자체는 어디에도 남기지 않는다.
enum CommunityAgeGate {
    private static let key = "community.eligibleFrom.v1"
    private static let minimumAge = 14

    static var earliest: Date {
        SDCalendar.calendar.date(byAdding: .year, value: -30, to: Date()) ?? Date()
    }

    /// 고르기 편하도록 중학생 나이 근처에서 시작한다.
    static var defaultBirthday: Date {
        SDCalendar.calendar.date(byAdding: .year, value: -15, to: SDCalendar.startOfDay(Date())) ?? Date()
    }

    /// 이전에 만 14세 미만으로 확인된 경우, 가입할 수 있게 되는 날짜. 그 날짜가 지났으면 nil.
    static var blockedUntil: Date? {
        let stored = UserDefaults.standard.double(forKey: key)
        guard stored > 0 else { return nil }
        let date = Date(timeIntervalSince1970: stored)
        return date > Date() ? date : nil
    }

    /// 만 14세 미만이면 14세가 되는 날짜를 기록하고 돌려준다. 14세 이상이면 nil.
    static func check(birthday: Date) -> Date? {
        let eligible = SDCalendar.calendar.date(byAdding: .year, value: minimumAge, to: SDCalendar.startOfDay(birthday)) ?? birthday
        guard eligible > Date() else { return nil }
        UserDefaults.standard.set(eligible.timeIntervalSince1970, forKey: key)
        return eligible
    }
}
