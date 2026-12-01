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
            // 앱 아이콘과 같은 브랜드 로고. 바탕이 밝아 배경과 구분되도록 옅은 테두리를 둔다.
            Image("BrandIcon")
                .resizable()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.sdSeparator, lineWidth: 1))
                .padding(.bottom, SDSpace.xxl)
                .accessibilityHidden(true)

            Text("학교생활,\n이제 스쿨데이 하나로!")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: SDSpace.l) {
                feature("calendar.day.timeline.left", "지금 수업과 남은 시간")
                feature("fork.knife", "오늘 급식과 알레르기 정보")
                feature("calendar", "시험 · 방학 · 학교 행사")
            }
            .padding(.top, SDSpace.xxl)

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

    private func feature(_ systemImage: String, _ text: String) -> some View {
        HStack(spacing: SDSpace.m) {
            SDIconTile(systemImage: systemImage, size: 44)
            Text(text)
                .font(.sdBody)
                .foregroundStyle(Color.sdSecondaryText)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - STEP 4 완료

private struct SetupDoneView: View {
    let profile: StudentProfile
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            SDIconTile(systemImage: "checkmark.circle.fill", size: 64, shape: .circle)
                .padding(.bottom, SDSpace.xxl)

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
