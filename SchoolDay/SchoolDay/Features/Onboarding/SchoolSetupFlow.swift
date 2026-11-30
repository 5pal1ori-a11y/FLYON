import SwiftUI

/// 학교 등록 흐름. 최초 실행(온보딩)과 MY의 "학교 변경"에서 함께 쓴다.
///
/// 온보딩: 환영 → 학교 검색 → 학생 정보 → 완료
/// 학교 변경: 학교 검색 → 학생 정보
struct SchoolSetupFlow: View {
    enum Mode { case onboarding, change }

    private enum Step: Hashable {
        case search
        case info(School)
        case done(StudentProfile)
    }

    let mode: Mode
    let onFinish: (StudentProfile) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .search:
                        SchoolSearchView { path.append(.info($0)) }
                    case .info(let school):
                        StudentInfoView(school: school, initial: nil, buttonTitle: "다음") { profile in
                            if mode == .onboarding {
                                path.append(.done(profile))
                            } else {
                                onFinish(profile)
                            }
                        }
                    case .done(let profile):
                        SetupDoneView(profile: profile) { onFinish(profile) }
                    }
                }
        }
        .onAppear {
            // 스크린샷 모드(디버그 전용)
            switch DebugScreenshot.screen {
            case "search": path = [.search]
            case "info": path = [.search, .info(DebugScreenshot.school)]
            default: break
            }
        }
    }

    @ViewBuilder
    private var root: some View {
        switch mode {
        case .onboarding:
            WelcomeView { path.append(.search) }
        case .change:
            SchoolSearchView { path.append(.info($0)) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
        }
    }
}

// MARK: - STEP 1 환영

private struct WelcomeView: View {
    let onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.sdPrimary)
                .padding(.bottom, SDSpace.xxl)
                .accessibilityHidden(true)

            Text("학교생활,\n이제 스쿨데이 하나로!")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)

            Text("오늘의 급식부터 시간표, 학교 일정까지\n한눈에 확인해요.")
                .font(.sdBody)
                .foregroundStyle(Color.sdSubText)
                .padding(.top, SDSpace.m)

            Spacer()
            Spacer()

            Button("시작하기", action: onStart)
                .buttonStyle(SDPrimaryButtonStyle())
        }
        .padding(.horizontal, SDSpace.xl)
        .padding(.bottom, SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdBackground)
    }
}

// MARK: - STEP 4 완료

private struct SetupDoneView: View {
    let profile: StudentProfile
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.sdPrimary)
                .padding(.bottom, SDSpace.xxl)
                .accessibilityHidden(true)

            Text("등록을 마쳤어요")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Color.sdText)

            Text("\(profile.school.name) \(profile.classLabel)")
                .font(.sdBody)
                .foregroundStyle(Color.sdSubText)
                .padding(.top, SDSpace.m)

            Spacer()
            Spacer()

            Button("스쿨데이 시작하기", action: onFinish)
                .buttonStyle(SDPrimaryButtonStyle())
        }
        .padding(.horizontal, SDSpace.xl)
        .padding(.bottom, SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdBackground)
        .navigationBarBackButtonHidden()
        .sensoryFeedback(.success, trigger: profile)
    }
}
