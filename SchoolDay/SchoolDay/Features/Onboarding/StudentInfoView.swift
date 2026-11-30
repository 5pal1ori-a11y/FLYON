import SwiftUI

/// STEP 3 학생 정보 입력. MY의 "학생 정보 수정"에서도 같은 화면을 쓴다.
struct StudentInfoView: View {
    let school: School
    let initial: StudentProfile?
    let buttonTitle: String
    let onComplete: (StudentProfile) -> Void

    @Environment(AppState.self) private var app
    @State private var grade: Int
    @State private var classNumber: String
    @State private var numberText: String
    /// NEIS 학급정보로 받은 반 목록. 받지 못하면 1~20반을 보여준다.
    @State private var classOptions: [String] = StudentInfoView.fallbackClasses
    @FocusState private var isNumberFocused: Bool

    private static let fallbackClasses = (1...20).map(String.init)

    init(school: School, initial: StudentProfile?, buttonTitle: String, onComplete: @escaping (StudentProfile) -> Void) {
        self.school = school
        self.initial = initial
        self.buttonTitle = buttonTitle
        self.onComplete = onComplete
        _grade = State(initialValue: initial?.grade ?? 1)
        _classNumber = State(initialValue: initial?.classNumber ?? "1")
        _numberText = State(initialValue: initial?.number.map(String.init) ?? "")
    }

    private var grades: [Int] { school.level?.grades ?? [1, 2, 3] }

    private var number: Int? {
        guard let value = Int(numberText), (1...99).contains(value) else { return nil }
        return value
    }

    private var isNumberValid: Bool { numberText.isEmpty || number != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.l) {
                VStack(alignment: .leading, spacing: SDSpace.xs) {
                    Text("몇 학년 몇 반인가요?")
                        .font(.sdScreenTitle)
                        .foregroundStyle(Color.sdText)
                    Text(school.name)
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSubText)
                }

                SDCard {
                    VStack(alignment: .leading, spacing: SDSpace.m) {
                        Text("학년").font(.sdCaptionStrong).foregroundStyle(Color.sdSubText)
                        Picker("학년", selection: $grade) {
                            ForEach(grades, id: \.self) { Text("\($0)학년").tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                SDCard {
                    HStack {
                        Text("반").font(.sdBody).foregroundStyle(Color.sdText)
                        Spacer()
                        Picker("반", selection: $classNumber) {
                            ForEach(classOptions, id: \.self) { Text("\($0)반").tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                    .frame(minHeight: 44)
                }

                SDCard {
                    VStack(alignment: .leading, spacing: SDSpace.s) {
                        HStack {
                            Text("번호").font(.sdBody).foregroundStyle(Color.sdText)
                            Text("선택").font(.sdCaption).foregroundStyle(Color.sdSubText)
                            Spacer()
                            TextField("입력 안 함", text: $numberText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .focused($isNumberFocused)
                                .frame(maxWidth: 120)
                        }
                        .frame(minHeight: 44)
                        if !isNumberValid {
                            Text("번호는 1부터 99 사이 숫자로 입력해 주세요.")
                                .font(.sdCaption)
                                .foregroundStyle(Color.sdDanger)
                        }
                    }
                }

                Text("입력한 정보는 이 기기에만 저장돼요.")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.sdBackground)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(buttonTitle) {
                isNumberFocused = false
                onComplete(StudentProfile(school: school, grade: grade, classNumber: classNumber, number: number))
            }
            .buttonStyle(SDPrimaryButtonStyle())
            .disabled(!isNumberValid)
            .padding(.horizontal, SDSpace.xl)
            .padding(.vertical, SDSpace.m)
            .background(Color.sdBackground)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("완료") { isNumberFocused = false }
            }
        }
        .task(id: grade) {
            let fetched = await app.repository.classes(school: school, grade: grade)
            if Task.isCancelled { return }
            classOptions = fetched.isEmpty ? Self.fallbackClasses : fetched
            if !classOptions.contains(classNumber) {
                classNumber = classOptions.first ?? "1"
            }
        }
    }
}
