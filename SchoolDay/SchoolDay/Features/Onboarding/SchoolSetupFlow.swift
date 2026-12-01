import SwiftUI

/// 학교 등록 흐름. 최초 실행(온보딩)과 MY의 "학교 변경"에서 함께 쓴다.
/// 한 화면에 질문 하나만 묻는다.
///
/// 온보딩: 소개 → ① 학교 검색 → ② 학년 → ③ 반 → 완료
/// 학교 변경: ① 학교 검색 → ② 학년 → ③ 반
struct SchoolSetupFlow: View {
    enum Mode { case onboarding, change }

    private enum Step: Hashable {
        case search
        case grade(School)
        case classRoom(School, Int)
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
                        searchStep
                    case .grade(let school):
                        GradeStepView(school: school) { path.append(.classRoom(school, $0)) }
                            .safeAreaInset(edge: .top, spacing: 0) { SetupProgress(step: 2) }
                    case .classRoom(let school, let grade):
                        ClassStepView(school: school, grade: grade) { classNumber in
                            let profile = StudentProfile(school: school, grade: grade, classNumber: classNumber, number: nil)
                            if mode == .onboarding {
                                path.append(.done(profile))
                            } else {
                                onFinish(profile)
                            }
                        }
                        .safeAreaInset(edge: .top, spacing: 0) { SetupProgress(step: 3) }
                    case .done(let profile):
                        SetupDoneView(profile: profile) { onFinish(profile) }
                    }
                }
        }
        .onAppear {
            // 스크린샷 모드(디버그 전용)
            switch DebugScreenshot.screen {
            case "search": path = [.search]
            case "info": path = [.search, .grade(DebugScreenshot.school)]
            case "class": path = [.search, .grade(DebugScreenshot.school), .classRoom(DebugScreenshot.school, 1)]
            default: break
            }
        }
    }

    private var searchStep: some View {
        SchoolSearchView { path.append(.grade($0)) }
            .safeAreaInset(edge: .top, spacing: 0) { SetupProgress(step: 1) }
    }

    @ViewBuilder
    private var root: some View {
        switch mode {
        case .onboarding:
            WelcomeView { path.append(.search) }
        case .change:
            searchStep
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
        }
    }
}

/// 단계 표시: 학교 · 학년 · 반
private struct SetupProgress: View {
    let step: Int
    private let titles = ["학교", "학년", "반"]

    var body: some View {
        HStack(spacing: SDSpace.s) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                let reached = index < step
                VStack(alignment: .leading, spacing: 6) {
                    Capsule()
                        .fill(reached ? Color.sdHero : Color.sdFill)
                        .frame(height: 4)
                    Text("\(index + 1). \(title)")
                        .font(.sdMicro)
                        .foregroundStyle(index == step - 1 ? Color.sdPrimary : Color.sdSubText)
                }
            }
        }
        .padding(.horizontal, SDSpace.xl)
        .padding(.vertical, SDSpace.s)
        .background(Color.sdBackground)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("3단계 중 \(step)단계")
    }
}

// MARK: - STEP 학년

private struct GradeStepView: View {
    let school: School
    let onSelect: (Int) -> Void

    private var grades: [Int] { school.level?.grades ?? [1, 2, 3] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xl) {
                VStack(alignment: .leading, spacing: SDSpace.xs) {
                    Text("몇 학년인가요?")
                        .font(.sdScreenTitle)
                        .foregroundStyle(Color.sdText)
                    Text(school.name)
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSubText)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: SDSpace.m), GridItem(.flexible(), spacing: SDSpace.m), GridItem(.flexible())],
                          spacing: SDSpace.m) {
                    ForEach(grades, id: \.self) { grade in
                        Button {
                            onSelect(grade)
                        } label: {
                            VStack(spacing: 2) {
                                Text("\(grade)")
                                    .font(.system(.title, design: .rounded, weight: .bold))
                                    .foregroundStyle(Color.sdPrimary)
                                Text("학년")
                                    .font(.sdSubStrong)
                                    .foregroundStyle(Color.sdSecondaryText)
                            }
                            .frame(maxWidth: .infinity, minHeight: 88)
                            .sdCard()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(grade)학년")
                    }
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.m)
            .padding(.bottom, SDSpace.xxl)
        }
        .background(Color.sdBackground)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - STEP 반

private struct ClassStepView: View {
    let school: School
    let grade: Int
    let onSelect: (String) -> Void

    @Environment(AppState.self) private var app
    @State private var classes: [String]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xl) {
                VStack(alignment: .leading, spacing: SDSpace.xs) {
                    Text("몇 반인가요?")
                        .font(.sdScreenTitle)
                        .foregroundStyle(Color.sdText)
                    Text("\(school.name) \(grade)학년")
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSubText)
                }
                if let classes {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SDSpace.s), count: 4), spacing: SDSpace.s) {
                        ForEach(classes, id: \.self) { name in
                            Button {
                                onSelect(name)
                            } label: {
                                Text("\(name)반")
                                    .font(.sdBodyStrong)
                                    .foregroundStyle(Color.sdText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .sdCard(radius: SDRadius.control)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("번호는 MY > 학생 정보 수정에서 필요할 때 넣을 수 있어요. 입력한 정보는 이 기기에만 저장돼요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                } else {
                    SDLoading()
                }
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.top, SDSpace.m)
            .padding(.bottom, SDSpace.xxl)
        }
        .background(Color.sdBackground)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // 학급 정보를 받지 못하면 1~20반을 보여 준다.
            let fetched = await app.repository.classes(school: school, grade: grade)
            classes = fetched.isEmpty ? (1...20).map(String.init) : fetched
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
