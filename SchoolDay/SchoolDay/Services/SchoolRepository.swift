import Foundation

/// 화면에 넘기는 조회 결과.
struct Fetched<Value> {
    let value: Value
    let fetchedAt: Date
    /// 네트워크 실패로 예전에 저장한 정보를 대신 보여주는 경우
    let isStale: Bool
    /// 인증키 없는 샘플 호출이라 일부만 내려온 경우
    let isTruncated: Bool
}

/// NEIS 조회 + 디스크 캐시. 화면(ViewModel)은 이 타입만 사용한다.
actor SchoolRepository {
    private let client: NEISClient
    private let cache: DiskCache

    init(client: NEISClient = NEISClient(), cache: DiskCache = DiskCache()) {
        self.client = client
        self.cache = cache
    }

    // MARK: 학교 검색

    func searchSchools(name: String, officeCode: String?, level: SchoolLevel?) async throws -> Fetched<[School]> {
        var query = ["SCHUL_NM": name]
        if let officeCode { query["ATPT_OFCDC_SC_CODE"] = officeCode }
        if let level { query["SCHUL_KND_SC_NM"] = level.neisName }

        let page: NEISClient.Page<SchoolRow> = try await client.fetch("schoolInfo", query: query)
        let schools = page.rows.map { row in
            School(
                officeCode: row.ATPT_OFCDC_SC_CODE,
                officeName: row.ATPT_OFCDC_SC_NM ?? "",
                code: row.SD_SCHUL_CODE,
                name: row.SCHUL_NM,
                kind: row.SCHUL_KND_SC_NM ?? "",
                region: row.LCTN_SC_NM ?? "",
                address: row.ORG_RDNMA ?? "",
                phone: row.ORG_TELNO ?? "",
                homepage: row.HMPG_ADRES ?? "",
                coeducation: row.COEDU_SC_NM ?? "",
                foundation: row.FOND_SC_NM ?? ""
            )
        }
        // 초·중·고만 지원한다. (시간표 API가 학교급별로 나뉘어 있음)
        .filter { $0.level != nil }
        return Fetched(value: schools, fetchedAt: Date(), isStale: false, isTruncated: page.isTruncated)
    }

    /// 해당 학년의 반 목록. 조회에 실패하거나 일부만 내려오면 빈 배열을 돌려준다.
    func classes(school: School, grade: Int, on date: Date = Date()) async -> [String] {
        let query = [
            "ATPT_OFCDC_SC_CODE": school.officeCode,
            "SD_SCHUL_CODE": school.code,
            "AY": String(SDCalendar.academicYear(date)),
            "GRADE": String(grade),
        ]
        guard let page: NEISClient.Page<ClassRow> = try? await client.fetch("classInfo", query: query),
              !page.isTruncated else { return [] }
        let names = Set(page.rows.compactMap(\.CLASS_NM)).filter { !$0.isEmpty }
        return names.sorted { a, b in
            switch (Int(a), Int(b)) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a < b
            }
        }
    }

    // MARK: 급식 (월 단위)

    func meals(school: School, month: Date, force: Bool = false) async throws -> Fetched<[Meal]> {
        let key = "meal-\(school.id)-\(SDCalendar.monthKey(month))"
        return try await load(key: key, maxAge: 6 * 3600, force: force) { [client] in
            let page: NEISClient.Page<MealRow> = try await client.fetch("mealServiceDietInfo", query: [
                "ATPT_OFCDC_SC_CODE": school.officeCode,
                "SD_SCHUL_CODE": school.code,
                "MLSV_FROM_YMD": SDCalendar.ymd(SDCalendar.startOfMonth(month)),
                "MLSV_TO_YMD": SDCalendar.ymd(SDCalendar.endOfMonth(month)),
            ])
            let meals = page.rows.map(NEISParser.meal).sorted {
                ($0.date, $0.typeCode) < ($1.date, $1.typeCode)
            }
            return (meals, page.isTruncated)
        }
    }

    // MARK: 시간표 (주 단위, 월~금)

    func timetable(profile: StudentProfile, weekStart: Date, force: Bool = false) async throws -> Fetched<[TimetableEntry]> {
        guard let level = profile.school.level else { throw NEISError.invalidRequest }
        let key = "timetable-\(profile.cacheKey)-\(SDCalendar.ymd(weekStart))"
        return try await load(key: key, maxAge: 3 * 3600, force: force) { [client] in
            let page: NEISClient.Page<TimetableRow> = try await client.fetch(level.timetableService, query: [
                "ATPT_OFCDC_SC_CODE": profile.school.officeCode,
                "SD_SCHUL_CODE": profile.school.code,
                "GRADE": String(profile.grade),
                "CLASS_NM": profile.classNumber,
                "TI_FROM_YMD": SDCalendar.ymd(weekStart),
                "TI_TO_YMD": SDCalendar.ymd(SDCalendar.addDays(4, to: weekStart)),
            ])
            return (NEISParser.timetable(page.rows), page.isTruncated)
        }
    }

    // MARK: 학사일정 (월 단위)

    func events(school: School, month: Date, force: Bool = false) async throws -> Fetched<[SchoolEvent]> {
        let key = "schedule-\(school.id)-\(SDCalendar.monthKey(month))"
        return try await load(key: key, maxAge: 24 * 3600, force: force) { [client] in
            let page: NEISClient.Page<ScheduleRow> = try await client.fetch("SchoolSchedule", query: [
                "ATPT_OFCDC_SC_CODE": school.officeCode,
                "SD_SCHUL_CODE": school.code,
                "AA_FROM_YMD": SDCalendar.ymd(SDCalendar.startOfMonth(month)),
                "AA_TO_YMD": SDCalendar.ymd(SDCalendar.endOfMonth(month)),
            ])
            return (NEISParser.events(page.rows), page.isTruncated)
        }
    }

    func clearCache() {
        cache.removeAll()
    }

    // MARK: 캐시 정책
    // 1) 신선한 캐시가 있으면 그대로 사용
    // 2) 없으면 네트워크 조회 후 저장
    // 3) 네트워크가 실패하면 오래된 캐시라도 보여주고 isStale로 알린다

    private func load<Value: Codable>(
        key: String, maxAge: TimeInterval, force: Bool,
        remote: () async throws -> (Value, Bool)
    ) async throws -> Fetched<Value> {
        let entry: CacheEntry<Value>? = cache.read(key)
        if !force, let entry, Date().timeIntervalSince(entry.savedAt) < maxAge {
            return Fetched(value: entry.value, fetchedAt: entry.savedAt, isStale: false, isTruncated: entry.truncated)
        }
        do {
            let (value, truncated) = try await remote()
            let fresh = CacheEntry(savedAt: Date(), truncated: truncated, value: value)
            cache.write(fresh, key: key)
            return Fetched(value: value, fetchedAt: fresh.savedAt, isStale: false, isTruncated: truncated)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let entry {
                return Fetched(value: entry.value, fetchedAt: entry.savedAt, isStale: true, isTruncated: entry.truncated)
            }
            throw error
        }
    }
}

// MARK: - NEIS 원문 → 앱 모델

enum NEISParser {
    static func lines(_ raw: String?) -> [String] {
        (raw ?? "")
            .components(separatedBy: "<br/>")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// "한방돼지갈비찜 (5.6.10.13.18)" → 이름 + 알레르기 번호
    static func dish(_ line: String) -> Dish {
        guard line.hasSuffix(")"), let open = line.lastIndex(of: "(") else {
            return Dish(name: line, allergens: [])
        }
        let inside = line[line.index(after: open)..<line.index(before: line.endIndex)]
        let parts = inside.split(separator: ".").map { $0.trimmingCharacters(in: .whitespaces) }
        let codes = parts.compactMap { Int($0) }
        // 괄호 안이 숫자 목록일 때만 알레르기 정보로 본다. 예) "밥(친환경)"은 메뉴 이름의 일부
        guard !codes.isEmpty, codes.count == parts.count else {
            return Dish(name: line, allergens: [])
        }
        let name = line[..<open].trimmingCharacters(in: .whitespaces)
        return Dish(name: name.isEmpty ? line : name, allergens: codes)
    }

    static func meal(_ row: MealRow) -> Meal {
        let origins = lines(row.ORPLC_INFO).filter { line in
            // "비고 : " 처럼 값이 빈 줄은 제외
            guard let colon = line.firstIndex(of: ":") else { return true }
            return !line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).isEmpty
        }
        let calories = row.CAL_INFO?.trimmingCharacters(in: .whitespaces)
        return Meal(
            date: row.MLSV_YMD,
            typeCode: Int(row.MMEAL_SC_CODE) ?? 0,
            typeName: row.MMEAL_SC_NM ?? "",
            dishes: lines(row.DDISH_NM).map(dish),
            calories: (calories?.isEmpty ?? true) ? nil : calories,
            origins: origins,
            nutrients: lines(row.NTR_INFO)
        )
    }

    /// 같은 교시에 여러 행이 오면(선택과목 등) 과목명을 " / "로 합친다.
    static func timetable(_ rows: [TimetableRow]) -> [TimetableEntry] {
        var subjects: [String: [String]] = [:]
        var order: [(date: String, period: Int)] = []
        for row in rows {
            guard let period = Int(row.PERIO) else { continue }
            let subject = (row.ITRT_CNTNT ?? "").trimmingCharacters(in: .whitespaces)
            guard !subject.isEmpty else { continue }
            let key = "\(row.ALL_TI_YMD)-\(period)"
            if subjects[key] == nil {
                subjects[key] = []
                order.append((row.ALL_TI_YMD, period))
            }
            if subjects[key]?.contains(subject) == false { subjects[key]?.append(subject) }
        }
        return order
            .sorted { ($0.date, $0.period) < ($1.date, $1.period) }
            .map { item in
                TimetableEntry(
                    date: item.date, period: item.period,
                    subject: (subjects["\(item.date)-\(item.period)"] ?? []).joined(separator: " / ")
                )
            }
    }

    static func events(_ rows: [ScheduleRow]) -> [SchoolEvent] {
        var seen = Set<String>()
        var events: [SchoolEvent] = []
        for row in rows {
            let name = row.EVENT_NM.trimmingCharacters(in: .whitespaces)
            // 매주 반복되는 토요휴업일은 일정으로서 의미가 없어 제외한다.
            guard !name.isEmpty, name != "토요휴업일" else { continue }
            let flags = [
                row.ONE_GRADE_EVENT_YN, row.TW_GRADE_EVENT_YN, row.THREE_GRADE_EVENT_YN,
                row.FR_GRADE_EVENT_YN, row.FIV_GRADE_EVENT_YN, row.SIX_GRADE_EVENT_YN,
            ]
            let excluded = flags.enumerated().compactMap { index, flag in flag == "N" ? index + 1 : nil }
            let event = SchoolEvent(
                date: row.AA_YMD, name: name,
                detail: (row.EVENT_CNTNT ?? "").trimmingCharacters(in: .whitespaces),
                dayType: row.SBTR_DD_SC_NM ?? "",
                excludedGrades: excluded
            )
            if seen.insert(event.id).inserted { events.append(event) }
        }
        return events.sorted { ($0.date, $0.name) < ($1.date, $1.name) }
    }
}
