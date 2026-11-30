import SwiftUI

/// 수정할 칸 (요일 + 교시)
struct PeriodEditTarget: Identifiable, Hashable {
    /// 1 = 월요일 … 5 = 금요일
    let weekday: Int
    let period: Int
    /// 학교가 등록한 과목. 없으면 사용자가 새로 추가하는 교시.
    let schoolSubject: String?

    var id: String { "\(weekday)-\(period)" }
}

// MARK: - 과목 · 메모 · 색 수정 (iOS 기본 시트)

struct PeriodEditSheet: View {
    let target: PeriodEditTarget

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var period = 1
    @State private var subject = ""
    @State private var memo = ""
    @State private var colorIndex: Int?
    @State private var isLoaded = false

    private static let weekdayNames = ["월", "화", "수", "목", "금"]

    private var weekdayName: String {
        Self.weekdayNames.indices.contains(target.weekday - 1) ? Self.weekdayNames[target.weekday - 1] : ""
    }

    private var trimmedSubject: String { subject.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isNewPeriod: Bool { target.schoolSubject == nil }
    private var hasSavedEdit: Bool { app.timetableEdit(weekday: target.weekday, period: period) != nil }
    private var tone: SDTone { SubjectColor.tone(index: colorIndex, subject: trimmedSubject) }

    var body: some View {
        NavigationStack {
            Form {
                // 저장하면 시간표에 어떻게 보일지 미리 보여준다.
                Section {
                    preview
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    if isNewPeriod {
                        Stepper("\(period)교시", value: $period, in: 1...10)
                    }
                    TextField("과목 이름", text: $subject)
                    TextField("메모 (준비물, 교실 등)", text: $memo, axis: .vertical)
                        .lineLimit(1...3)
                } footer: {
                    if let schoolSubject = target.schoolSubject {
                        Text("학교 등록 과목은 \(schoolSubject)이에요. 수정한 내용은 매주 \(weekdayName)요일에 적용되고 이 기기에만 저장돼요.")
                    } else {
                        Text("직접 추가한 교시는 매주 \(weekdayName)요일에 표시되고 이 기기에만 저장돼요.")
                    }
                }

                Section("색") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: SDSpace.s) {
                            colorButton(index: nil)
                            ForEach(SubjectColor.palette.indices, id: \.self) { index in
                                colorButton(index: index)
                            }
                        }
                        .padding(.vertical, SDSpace.xs)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: SDSpace.m, bottom: 0, trailing: 0))
                }

                if hasSavedEdit {
                    Section {
                        Button(isNewPeriod ? "이 교시 삭제" : "학교 정보로 되돌리기", role: .destructive) {
                            app.setTimetableEdit(nil, weekday: target.weekday, period: period)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNewPeriod && !hasSavedEdit ? "교시 추가" : "\(weekdayName)요일 \(period)교시")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        app.setTimetableEdit(
                            TimetableEdit(
                                subject: trimmedSubject,
                                memo: memo.trimmingCharacters(in: .whitespacesAndNewlines),
                                colorIndex: colorIndex
                            ),
                            weekday: target.weekday, period: period
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(trimmedSubject.isEmpty)
                }
            }
            .onAppear {
                guard !isLoaded else { return }
                isLoaded = true
                period = target.period
                let saved = app.timetableEdit(weekday: target.weekday, period: target.period)
                subject = saved?.subject.isEmpty == false ? (saved?.subject ?? "") : (target.schoolSubject ?? "")
                memo = saved?.memo ?? ""
                colorIndex = saved?.colorIndex
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var preview: some View {
        HStack(spacing: SDSpace.m) {
            Text("\(period)")
                .font(.sdNumber)
                .foregroundStyle(tone.ink)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(trimmedSubject.isEmpty ? "과목 이름" : trimmedSubject)
                    .font(.sdBodyStrong)
                    .foregroundStyle(trimmedSubject.isEmpty ? Color.sdSubText : Color.sdText)
                    .lineLimit(1)
                Text(memo.isEmpty ? app.periodSettings.label(for: period) : memo)
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSecondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SDSpace.l)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(tone.fill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("미리 보기")
    }

    private func colorButton(index: Int?) -> some View {
        let isSelected = colorIndex == index
        let swatch = SubjectColor.tone(index: index, subject: trimmedSubject)
        return Button {
            colorIndex = index
        } label: {
            ZStack {
                Circle()
                    .fill(swatch.fill)
                    .overlay(Circle().strokeBorder(swatch.ink.opacity(isSelected ? 1 : 0.25), lineWidth: isSelected ? 2 : 1))
                    .frame(width: 36, height: 36)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(swatch.ink)
                } else if index == nil {
                    Text("자동")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(swatch.ink)
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(index.map { "색 \($0 + 1)" } ?? "자동 색")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 시간표 공유 (미리보기 중심)

struct TimetableShareSheet: View {
    let title: String
    let days: [Date]
    let columns: [[DisplayPeriod]]

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 실제로 공유되는 이미지를 화면 가운데에 그대로 보여준다.
                ScrollView {
                    Group {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
                                .accessibilityLabel("공유할 주간 시간표 이미지")
                        } else {
                            SDLoading()
                        }
                    }
                    .padding(SDSpace.xl)
                }

                VStack(spacing: SDSpace.s) {
                    if let image {
                        ShareLink(
                            item: Image(uiImage: image),
                            preview: SharePreview("\(title) 시간표", image: Image(uiImage: image))
                        ) {
                            Label("이미지로 공유하기", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(SDPrimaryButtonStyle())
                    }
                    Text("위에 보이는 그대로 이미지가 공유돼요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.vertical, SDSpace.m)
            }
            .background(Color.sdFill)
            .navigationTitle("시간표 공유")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .task {
                let renderer = ImageRenderer(content: TimetableShareCard(title: title, days: days, columns: columns))
                renderer.scale = 3
                image = renderer.uiImage
            }
        }
    }
}

/// 공유용 주간 시간표. 받는 사람 기기 설정과 무관하게 항상 밝은 배경으로 그린다.
private struct TimetableShareCard: View {
    let title: String
    let days: [Date]
    let columns: [[DisplayPeriod]]

    private let ink = Color(hex: 0x20242C)
    private let sub = Color(hex: 0x8B929E)
    private let cellHeight: CGFloat = 46

    private var maxPeriod: Int {
        max(columns.flatMap { $0.map(\.period) }.max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
                if let first = days.first {
                    Text(SDCalendar.weekTitle(startingAt: first)).font(.system(size: 12)).foregroundStyle(sub)
                }
            }
            HStack(alignment: .top, spacing: 5) {
                VStack(spacing: 5) {
                    Color.clear.frame(width: 16, height: 18)
                    ForEach(1...maxPeriod, id: \.self) { period in
                        Text("\(period)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(sub)
                            .frame(width: 16, height: cellHeight)
                    }
                }
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 5) {
                        Text(SDCalendar.string(day, "E"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(sub)
                            .frame(height: 18)
                        ForEach(1...maxPeriod, id: \.self) { period in
                            cell(columns.indices.contains(index) ? columns[index].first { $0.period == period } : nil)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("스쿨데이")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(hex: 0x3985F7))
        }
        .padding(20)
        .frame(width: 360)
        .background(Color.white)
    }

    @ViewBuilder
    private func cell(_ item: DisplayPeriod?) -> some View {
        if let item {
            let tone = SubjectColor.tone(index: item.colorIndex, subject: item.subject)
            Text(item.subject)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
                .background(tone.fixedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(hex: 0xF4F5F7))
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
        }
    }
}
