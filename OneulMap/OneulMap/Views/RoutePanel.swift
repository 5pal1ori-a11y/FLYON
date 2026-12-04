import SwiftUI

/// 경로 결과. 수단을 고르면 다시 불러오고, 후보를 누르면 지도에 선을 그린다.
struct RoutePanel: View {
    @EnvironmentObject private var model: AppModel
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header
            Picker("이동 수단", selection: $model.mode) {
                ForEach(TravelMode.allCases) { mode in
                    Label(mode.label, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: model.mode) { _, _ in
                Task { await model.loadRoutes() }
            }

            content
        }
        .padding(.horizontal, Theme.Space.l)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Button {
                model.backToPlace()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44, alignment: .leading)
            }
            .accessibilityLabel("장소로 돌아가기")
            VStack(alignment: .leading, spacing: 2) {
                Text("현재 위치에서")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Text(place.name)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            if model.options.count > 1 {
                Menu {
                    Picker("정렬", selection: $model.sort) {
                        ForEach(RouteSort.allCases) { sort in
                            Text(sort.label).tag(sort)
                        }
                    }
                } label: {
                    Label(model.sort.label, systemImage: "arrow.up.arrow.down")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
            }
            Button {
                model.close()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("닫기")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.routeState {
        case .idle, .loading:
            HStack(spacing: Theme.Space.m) {
                ProgressView()
                Text("경로를 불러오는 중이에요")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 88)
        case .failed(let message):
            VStack(spacing: Theme.Space.s) {
                MessageState(icon: "exclamationmark.triangle", title: message, actionTitle: "다시 시도") {
                    Task { await model.loadRoutes() }
                }
                Button("Apple 지도에서 열기") { model.openInMaps(place) }
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
        case .loaded:
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.sortedOptions) { option in
                        RouteRow(option: option, isSelected: option.id == model.selectedRouteID) {
                            model.choose(option)
                        }
                        Divider().overlay(Theme.divider)
                    }
                }
            }
            .frame(maxHeight: 260)

            Button {
                model.openInMaps(place)
            } label: {
                Label(model.mode == .transit ? "Apple 지도에서 상세 경로 보기" : "Apple 지도에서 길 안내 시작", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}

struct RouteRow: View {
    let option: RouteOption
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var showSteps = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button(action: onSelect) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                    Text(Format.duration(option.travelTime))
                        .font(.title.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(Format.clock(option.arrival)) 도착 예상")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if isSelected && !option.estimateOnly {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.brand)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if option.estimateOnly {
                StatusBadge(text: "예상 시간만 제공 · 노선과 환승은 Apple 지도에서 확인", kind: .neutral)
            }
            ForEach(option.notices, id: \.self) { notice in
                StatusBadge(text: notice, kind: .caution)
            }
            if !option.steps.isEmpty {
                DisclosureGroup("단계 \(option.steps.count)개", isExpanded: $showSteps) {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        ForEach(Array(option.steps.enumerated()), id: \.offset) { index, step in
                            Text("\(index + 1). \(step)")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, Theme.Space.s)
                }
                .font(.subheadline)
                .tint(Theme.textSecondary)
            }
            SourceStamp(source: option.source, date: option.fetchedAt)
        }
        .padding(.vertical, Theme.Space.m)
    }

    private var summary: String {
        var parts: [String] = []
        if !option.name.isEmpty { parts.append(option.name) }
        if let distance = option.distance { parts.append(Format.distance(distance)) }
        return parts.isEmpty ? option.mode.label : parts.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        var text = "\(option.mode.label) \(Format.duration(option.travelTime)), \(Format.clock(option.arrival)) 도착 예상"
        if let distance = option.distance { text += ", \(Format.distance(distance))" }
        if option.estimateOnly { text += ", 예상 시간만 제공" }
        return text
    }
}
