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

// MARK: - 과목 · 메모 · 색 수정 (바텀 시트)

struct PeriodEditSheet: View {
    let target: PeriodEditTarget

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var period = 1
    @State private var subject = ""
    @State private var memo = ""
    @State private var room = ""
    /// 이 교시만 수업 시간을 따로 정할지
    @State private var usesCustomTime = false
    @State private var startTime = Date()
    @State private var endTime = Date()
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
        SDSheet(
            title: isNewPeriod && !hasSavedEdit ? "교시 추가" : "\(weekdayName)요일 \(period)교시",
            primaryTitle: "저장",
            isPrimaryEnabled: !trimmedSubject.isEmpty,
            onPrimary: save
        ) {
            // 저장하면 시간표에 어떻게 보일지 미리 보여준다.
            preview

            SDFieldGroup {
                if isNewPeriod {
                    Stepper("\(period)교시", value: $period, in: 1...10)
                        .frame(minHeight: 52)
                    SDMenuDivider(inset: 0)
                }
                TextField("과목 이름", text: $subject)
                    .font(.sdBodyStrong)
                    .submitLabel(.done)
                    .frame(minHeight: 52)
                SDMenuDivider(inset: 0)
                HStack(spacing: SDSpace.m) {
                    Image(systemName: "door.left.hand.open")
                        .foregroundStyle(Color.sdSubText)
                        .frame(width: 20)
                    TextField("교실 (예: 2-3, 과학실)", text: $room)
                        .submitLabel(.done)
                }
                .frame(minHeight: 52)
                SDMenuDivider(inset: 0)
                HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
                    Image(systemName: "note.text")
                        .foregroundStyle(Color.sdSubText)
                        .frame(width: 20)
                    TextField("메모 (준비물 등)", text: $memo, axis: .vertical)
                        .lineLimit(1...3)
                }
                .frame(minHeight: 52)
            }

            SDFieldGroup(label: "수업 시간") {
                Toggle("이 교시만 시간 따로 정하기", isOn: $usesCustomTime)
                    .tint(Color.sdHero)
                    .frame(minHeight: 52)
                if usesCustomTime {
                    SDMenuDivider(inset: 0)
                    DatePicker("시작", selection: $startTime, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, SDCalendar.timeZone)
                        .frame(minHeight: 52)
                    SDMenuDivider(inset: 0)
                    DatePicker("끝", selection: $endTime, in: startTime..., displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, SDCalendar.timeZone)
                        .frame(minHeight: 52)
                } else {
                    SDMenuDivider(inset: 0)
                    LabeledContent("기본 시간", value: app.periodSettings.label(for: period))
                        .monospacedDigit()
                        .foregroundStyle(Color.sdSubText)
                        .frame(minHeight: 44)
                }
            }

            SDFieldGroup(label: "색") {
                HStack(spacing: 0) {
                    colorButton(index: nil)
                    ForEach(SubjectColor.palette.indices, id: \.self) { index in
                        colorButton(index: index)
                    }
                }
                .padding(.vertical, SDSpace.s)
                .padding(.horizontal, -SDSpace.s)
            }

            Text(
                target.schoolSubject.map { "학교 등록 과목은 \($0)이에요. 수정한 내용은 매주 \(weekdayName)요일에 적용되고 이 기기에만 저장돼요." }
                    ?? "직접 추가한 교시는 매주 \(weekdayName)요일에 표시되고 이 기기에만 저장돼요."
            )
            .font(.sdCaption)
            .foregroundStyle(Color.sdSubText)
            .padding(.horizontal, SDSpace.xs)

            if hasSavedEdit {
                Button(isNewPeriod ? "이 교시 삭제" : "학교 정보로 되돌리기", role: .destructive) {
                    app.setTimetableEdit(nil, weekday: target.weekday, period: period)
                    dismiss()
                }
                .font(.sdSubStrong)
                .foregroundStyle(Color.sdDanger)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !isLoaded else { return }
            isLoaded = true
            period = target.period
            let saved = app.timetableEdit(weekday: target.weekday, period: target.period)
            subject = saved?.subject.isEmpty == false ? (saved?.subject ?? "") : (target.schoolSubject ?? "")
            memo = saved?.memo ?? ""
            room = saved?.room ?? ""
            let base = app.periodSettings.range(for: target.period)
            if let start = saved?.startMinutes, let end = saved?.endMinutes, end > start {
                usesCustomTime = true
                startTime = Self.time(start)
                endTime = Self.time(end)
            } else {
                startTime = Self.time(base.start)
                endTime = Self.time(base.end)
            }
            colorIndex = saved?.colorIndex
        }
    }

    private var timeLabel: String {
        guard usesCustomTime else { return app.periodSettings.label(for: period) }
        return "\(PeriodSettings.clock(SDCalendar.minutesOfDay(startTime))) – \(PeriodSettings.clock(SDCalendar.minutesOfDay(endTime)))"
    }

    private static func time(_ minutes: Int) -> Date {
        SDCalendar.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private func save() {
        app.setTimetableEdit(
            TimetableEdit(
                subject: trimmedSubject,
                memo: memo.trimmingCharacters(in: .whitespacesAndNewlines),
                colorIndex: colorIndex,
                room: room.trimmingCharacters(in: .whitespacesAndNewlines),
                startMinutes: usesCustomTime ? SDCalendar.minutesOfDay(startTime) : nil,
                endMinutes: usesCustomTime ? SDCalendar.minutesOfDay(endTime) : nil
            ),
            weekday: target.weekday, period: period
        )
        dismiss()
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
                Text([timeLabel, room].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSecondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SDSpace.l)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(tone.fill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("미리 보기")
    }

    private func colorButton(index: Int?) -> some View {
        let isSelected = colorIndex == index
        let swatch = index.map { SubjectColor.palette[$0] } ?? SubjectColor.neutral
        return Button {
            colorIndex = index
        } label: {
            ZStack {
                Circle()
                    .fill(swatch.fill)
                    .frame(width: 34, height: 34)
                if isSelected {
                    Circle().strokeBorder(swatch.ink, lineWidth: 2).frame(width: 34, height: 34)
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(swatch.ink)
                } else if index == nil {
                    Text("자동")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(swatch.ink)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(index.map { "색 \($0 + 1)" } ?? "자동 색")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 시간표 공유

/// 공유할 시간표를 화면에 그대로 보여주고, 같은 내용을 PNG 파일로 만들어 공유한다.
/// 미리보기는 뷰를 직접 그리므로 이미지 생성과 무관하게 바로 보인다.
struct TimetableShareSheet: View {
    let title: String
    let days: [Date]
    let columns: [[DisplayPeriod]]
    let settings: PeriodSettings

    private enum Export {
        case preparing
        case ready(URL)
        case failed
    }

    @Environment(\.dismiss) private var dismiss
    @State private var export: Export = .preparing
    @State private var attempt = 0
    @State private var saveMessage: String?

    private var card: TimetableShareCard {
        TimetableShareCard(title: title, days: days, columns: columns, settings: settings)
    }

    private var hasContent: Bool { columns.contains { !$0.isEmpty } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    if hasContent {
                        card
                            .clipShape(RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, SDSpace.l)
                            .padding(.vertical, SDSpace.xl)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("공유할 주간 시간표")
                    } else {
                        SDStateMessage(
                            systemImage: "calendar.badge.exclamationmark",
                            title: "공유할 시간표가 없어요",
                            message: "이번 주에 등록된 수업이 없어요."
                        )
                        .padding(.top, 80)
                    }
                }

                if hasContent {
                    VStack(spacing: SDSpace.s) {
                        switch export {
                        case .ready(let url):
                            ShareLink(item: url, preview: SharePreview("\(title) 시간표", image: Image(systemName: "calendar"))) {
                                Label("이미지로 공유하기", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(SDPrimaryButtonStyle())
                            Button {
                                saveToPhotos(url)
                            } label: {
                                Label(saveMessage ?? "사진에 저장", systemImage: saveMessage == nil ? "arrow.down.to.line" : "checkmark")
                            }
                            .buttonStyle(SDSecondaryButtonStyle())
                            .disabled(saveMessage != nil)
                        case .preparing:
                            Button {} label: {
                                HStack(spacing: SDSpace.s) {
                                    ProgressView().tint(.white)
                                    Text("이미지 준비 중")
                                }
                            }
                            .buttonStyle(SDPrimaryButtonStyle())
                            .disabled(true)
                        case .failed:
                            Button("이미지를 만들지 못했어요. 다시 시도") { attempt += 1 }
                                .buttonStyle(SDPrimaryButtonStyle())
                        }
                        Text("위에 보이는 시간표가 이미지로 공유돼요.")
                            .font(.sdCaption)
                            .foregroundStyle(Color.sdSubText)
                    }
                    .padding(.horizontal, SDSpace.xl)
                    .padding(.vertical, SDSpace.m)
                }
            }
            .background(Color.sdFill)
            .navigationTitle("시간표 공유")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .task(id: attempt) {
                guard hasContent else { return }
                export = .preparing
                export = await makeFile()
            }
        }
        .presentationBackground(Color.sdFill)
    }

    /// 만든 이미지를 사진 앱에 저장한다. 처음 한 번 "사진에 추가" 권한을 묻는다.
    private func saveToPhotos(_ url: URL) {
        guard let image = UIImage(contentsOfFile: url.path) else {
            saveMessage = nil
            return
        }
        PhotoSaver.shared.save(image) { ok in
            saveMessage = ok ? "사진에 저장했어요" : nil
            if !ok { export = .ready(url) }
        }
    }

    /// 카드를 PNG 파일로 저장한다. 첫 렌더가 비어 나오는 경우가 있어 몇 번 다시 시도하고, 끝내 안 되면 실패로 알린다.
    @MainActor
    private func makeFile() async -> Export {
        for _ in 0..<5 {
            let renderer = ImageRenderer(content: card)
            renderer.scale = 3
            if let data = renderer.uiImage?.pngData() {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("스쿨데이 시간표.png")
                do {
                    try data.write(to: url, options: .atomic)
                    return .ready(url)
                } catch {
                    return .failed
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return .preparing }
        }
        return .failed
    }
}

/// 공유용 주간 시간표. 받는 사람 기기 설정과 무관하게 항상 밝은 배경으로 그린다.
private struct TimetableShareCard: View {
    let title: String
    let days: [Date]
    let columns: [[DisplayPeriod]]
    let settings: PeriodSettings

    private let ink = Color(hex: 0x20242C)
    private let sub = Color(hex: 0x8B929E)
    private let brand = Color(hex: 0x3985F7)
    private let cellHeight: CGFloat = 44
    private let gap: CGFloat = 4

    private var maxPeriod: Int {
        max(columns.flatMap { $0.map(\.period) }.max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 머리글: 학교·반과 주간 범위
            HStack(alignment: .center, spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(brand).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(ink).lineLimit(1)
                    if let first = days.first {
                        Text("\(SDCalendar.weekTitle(startingAt: first)) 시간표")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(sub)
                    }
                }
            }
            .padding(.bottom, 16)

            HStack(alignment: .top, spacing: gap) {
                // 교시와 시작 시각
                VStack(spacing: gap) {
                    Color.clear.frame(width: 30, height: 20)
                    ForEach(1...maxPeriod, id: \.self) { period in
                        VStack(spacing: 1) {
                            Text("\(period)")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            Text(PeriodSettings.clock(settings.range(for: period).start))
                                .font(.system(size: 8, weight: .medium))
                                .foregroundStyle(sub)
                        }
                        .frame(width: 30, height: cellHeight)
                    }
                }
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: gap) {
                        Text(SDCalendar.string(day, "E"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(ink)
                            .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
                        ForEach(1...maxPeriod, id: \.self) { period in
                            cell(columns.indices.contains(index) ? columns[index].first { $0.period == period } : nil)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            HStack {
                Text("스쿨데이").font(.system(size: 11, weight: .bold)).foregroundStyle(brand)
                Spacer()
                Text("수업 시간은 사용자가 설정한 값").font(.system(size: 9)).foregroundStyle(sub)
            }
            .padding(.top, 14)
        }
        .padding(18)
        .frame(width: 340)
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
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
                .background(tone.fixedFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(hex: 0xF6F7F9))
                .frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
        }
    }
}

/// UIImageWriteToSavedPhotosAlbum 결과를 받는 도우미 (Objective-C 선택자 콜백이 필요하다)
final class PhotoSaver: NSObject {
    static let shared = PhotoSaver()
    private var completion: ((Bool) -> Void)?

    func save(_ image: UIImage, completion: @escaping (Bool) -> Void) {
        self.completion = completion
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(finished(_:didFinishSavingWithError:contextInfo:)), nil)
    }

    @objc private func finished(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer) {
        let done = completion
        completion = nil
        DispatchQueue.main.async { done?(error == nil) }
    }
}
