import Foundation

@MainActor
@Observable
final class HomeViewModel {
    /// 이번 주 시간표 (오늘 것만 골라 쓰되, 쉬는 날 판단을 위해 주 단위로 둔다)
    private(set) var timetable: LoadState<[TimetableEntry]> = .loading
    /// 오늘·내일 급식 (날짜별)
    private(set) var meals: LoadState<[String: [Meal]]> = .loading
    /// 오늘 이후 다가오는 일정
    private(set) var events: LoadState<[SchoolEvent]> = .loading
    private(set) var isStale = false
    private(set) var isTruncated = false

    func load(profile: StudentProfile, repository: SchoolRepository, today: Date, force: Bool) async {
        isStale = false
        isTruncated = false
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadTimetable(profile: profile, repository: repository, today: today, force: force) }
            group.addTask { await self.loadMeals(profile: profile, repository: repository, today: today, force: force) }
            group.addTask { await self.loadEvents(profile: profile, repository: repository, today: today, force: force) }
        }
    }

    private func note<Value>(_ fetched: Fetched<Value>) {
        if fetched.isStale { isStale = true }
        if fetched.isTruncated { isTruncated = true }
    }

    private func loadTimetable(profile: StudentProfile, repository: SchoolRepository, today: Date, force: Bool) async {
        guard !SDCalendar.isWeekend(today) else {
            timetable = .loaded([])
            return
        }
        do {
            let fetched = try await repository.timetable(
                profile: profile, weekStart: SDCalendar.startOfWeek(today), force: force
            )
            note(fetched)
            timetable = .loaded(fetched.value)
        } catch is CancellationError {
            return
        } catch {
            if timetable.value == nil { timetable = .failed(error.localizedDescription) }
        }
    }

    private func loadMeals(profile: StudentProfile, repository: SchoolRepository, today: Date, force: Bool) async {
        let tomorrow = SDCalendar.addDays(1, to: today)
        do {
            var all: [Meal] = []
            let first = try await repository.meals(school: profile.school, month: today, force: force)
            note(first)
            all += first.value
            // 말일이면 내일 급식이 다음 달에 있다.
            let crossesMonth = SDCalendar.monthKey(tomorrow) != SDCalendar.monthKey(today)
            if crossesMonth {
                let next = try? await repository.meals(school: profile.school, month: tomorrow, force: force)
                if let next {
                    note(next)
                    all += next.value
                }
            }
            let wanted = [SDCalendar.ymd(today), SDCalendar.ymd(tomorrow)]
            meals = .loaded(Dictionary(grouping: all.filter { wanted.contains($0.date) }, by: \.date))
        } catch is CancellationError {
            return
        } catch {
            if meals.value == nil { meals = .failed(error.localizedDescription) }
        }
    }

    private func loadEvents(profile: StudentProfile, repository: SchoolRepository, today: Date, force: Bool) async {
        do {
            var all: [SchoolEvent] = []
            let first = try await repository.events(school: profile.school, month: today, force: force)
            note(first)
            all += first.value
            let nextMonth = SDCalendar.addMonths(1, to: today)
            let next = try? await repository.events(school: profile.school, month: nextMonth, force: force)
            if let next {
                note(next)
                all += next.value
            }
            let ymd = SDCalendar.ymd(today)
            events = .loaded(all.filter { $0.date >= ymd && $0.applies(toGrade: profile.grade) })
        } catch is CancellationError {
            return
        } catch {
            if events.value == nil { events = .failed(error.localizedDescription) }
        }
    }
}
