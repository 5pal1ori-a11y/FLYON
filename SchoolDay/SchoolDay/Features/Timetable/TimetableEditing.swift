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

// MARK: - 과목 · 메모 · 색 수정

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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isNewPeriod {
                        Stepper("\(period)교시", value: $period, in: 1...10)
                    }
                    TextField("과목 이름", text: $subject)
                    TextField("메모 (준비물, 교실 등)", text: $memo, axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text(isNewPeriod ? "\(weekdayName)요일" : "\(weekdayName)요일 \(period)교시")
                } footer: {
                    if let schoolSubject = target.schoolSubject {
                        Text("학교 등록 과목: \(schoolSubject)\n수정한 내용은 매주 \(weekdayName)요일에 적용되고 이 기기에만 저장돼요.")
                    } else {
                        Text("직접 추가한 교시는 매주 \(weekdayName)요일에 표시되고 이 기기에만 저장돼요.")
                    }
                }

                Section("색") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: SDSpace.m) {
                            colorButton(index: nil)
                            ForEach(SubjectColor.palette.indices, id: \.self) { index in
                                colorButton(index: index)
                            }
                        }
                        .padding(.vertical, SDSpace.xs)
                    }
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
            .navigationTitle(isNewPeriod && !hasSavedEdit ? "교시 추가" : "시간표 수정")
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
        .presentationDetents([.medium, .large])
    }

    private func colorButton(index: Int?) -> some View {
        let isSelected = colorIndex == index
        let color = SubjectColor.color(index: index, subject: trimmedSubject)
        return Button {
            colorIndex = index
        } label: {
            ZStack {
                Circle().fill(color).frame(width: 32, height: 32)
                if index == nil {
                    Text("자동").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                }
                if isSelected {
                    Circle().strokeBorder(Color.sdText, lineWidth: 2).frame(width: 40, height: 40)
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(index.map { "색 \($0 + 1)" } ?? "자동 색")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 시간표 공유 이미지

struct TimetableShareSheet: View {
    let title: String
    let days: [Date]
    let columns: [[DisplayPeriod]]
    let settings: PeriodSettings

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?

    private var card: TimetableShareCard {
        TimetableShareCard(title: title, days: days, columns: columns)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SDSpace.l) {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
                            .accessibilityLabel("주간 시간표 이미지")
                        ShareLink(
                            item: Image(uiImage: image),
                            preview: SharePreview("\(title) 시간표", image: Image(uiImage: image))
                        ) {
                            Label("이미지 공유하기", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(SDPrimaryButtonStyle())
                    } else {
                        SDLoading()
                    }
                }
                .padding(SDSpace.xl)
            }
            .background(Color.sdBackground)
            .navigationTitle("시간표 공유")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .task {
                let renderer = ImageRenderer(content: card)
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

    private let ink = Color(red: 0.125, green: 0.141, blue: 0.173)
    private let sub = Color(red: 0.545, green: 0.573, blue: 0.620)
    private let cellHeight: CGFloat = 44

    private var maxPeriod: Int {
        max(columns.flatMap { $0.map(\.period) }.max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(ink)
                if let first = days.first {
                    Text(SDCalendar.weekTitle(startingAt: first)).font(.system(size: 12)).foregroundStyle(sub)
                }
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 4) {
                    Color.clear.frame(width: 18, height: 20)
                    ForEach(1...maxPeriod, id: \.self) { period in
                        Text("\(period)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(sub)
                            .frame(width: 18, height: cellHeight)
                    }
                }
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 4) {
                        Text(SDCalendar.string(day, "E"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(sub)
                            .frame(height: 20)
                        ForEach(1...maxPeriod, id: \.self) { period in
                            cell(columns.indices.contains(index) ? columns[index].first { $0.period == period } : nil)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("스쿨데이")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(red: 0.224, green: 0.522, blue: 0.969))
        }
        .padding(18)
        .frame(width: 360)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private func cell(_ item: DisplayPeriod?) -> some View {
        if let item {
            Text(item.subject)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
                .background(
                    SubjectColor.color(index: item.colorIndex, subject: item.subject).opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 0.945, green: 0.953, blue: 0.965))
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
        }
    }
}
