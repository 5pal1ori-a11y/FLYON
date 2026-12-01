import Foundation

/// NEIS 교육정보 개방 포털 Open API 클라이언트.
///
/// 인증키는 앱에 넣지 않는다. `NEISBaseURL`(Info.plist)이 가리키는 프록시 서버가
/// 키를 붙여 NEIS로 전달한다. (server/worker.js)
/// 키 없이 NEIS를 직접 부르면 요청당 5건까지만 내려오며, 이 경우 `isTruncated`가 true가 된다.
struct NEISClient {
    let baseURL: URL
    let session: URLSession

    init(baseURL: URL = NEISClient.configuredBaseURL, session: URLSession = NEISClient.defaultSession) {
        self.baseURL = baseURL
        self.session = session
    }

    static var configuredBaseURL: URL {
        #if DEBUG
        // UI 테스트에서 오류 화면을 확인하기 위한 서버 주소 지정 (-debugBaseURL)
        if let raw = UserDefaults.standard.string(forKey: "debugBaseURL"), let url = URL(string: raw) {
            return url
        }
        #endif
        if let raw = Bundle.main.object(forInfoDictionaryKey: "NEISBaseURL") as? String,
           let url = URL(string: raw.trimmingCharacters(in: .whitespaces)), url.scheme != nil {
            return url
        }
        return URL(string: "https://open.neis.go.kr/hub")!
    }

    static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        // 응답이 조금씩만 오며 끝나지 않는 경우에도 20초 뒤에는 오류로 끝내 "다시 시도"를 보여준다.
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    struct Page<Row> {
        let rows: [Row]
        let totalCount: Int
        var isTruncated: Bool { totalCount > rows.count }
    }

    func fetch<Row: Decodable>(_ service: String, query: [String: String]) async throws -> Page<Row> {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(service), resolvingAgainstBaseURL: false
        ) else { throw NEISError.invalidRequest }

        var items = [
            URLQueryItem(name: "Type", value: "json"),
            URLQueryItem(name: "pIndex", value: "1"),
            URLQueryItem(name: "pSize", value: "1000"),
        ]
        for key in query.keys.sorted() {
            if let value = query[key], !value.isEmpty {
                items.append(URLQueryItem(name: key, value: value))
            }
        }
        components.queryItems = items
        guard let url = components.url else { throw NEISError.invalidRequest }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw NEISError.network
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NEISError.http(http.statusCode)
        }

        let envelope: Envelope<Row>
        do {
            envelope = try JSONDecoder().decode(Envelope<Row>.self, from: data)
        } catch {
            throw NEISError.decoding
        }

        if let result = envelope.result {
            // INFO-000 정상, INFO-200 해당하는 데이터 없음
            if result.CODE == "INFO-200" { return Page(rows: [], totalCount: 0) }
            if result.CODE != "INFO-000" { throw NEISError.server(code: result.CODE, message: result.MESSAGE) }
        }
        return Page(rows: envelope.rows, totalCount: max(envelope.totalCount, envelope.rows.count))
    }
}

enum NEISError: LocalizedError {
    case invalidRequest
    case network
    case http(Int)
    case server(code: String, message: String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidRequest: return "요청을 만들지 못했어요."
        case .network: return "인터넷 연결을 확인해 주세요."
        case .http(let status): return "서버가 응답하지 않아요. (\(status))"
        case .server(_, let message): return message
        case .decoding: return "정보를 읽는 중 문제가 생겼어요."
        }
    }
}

// MARK: - 응답 구조
//
// 정상:   {"mealServiceDietInfo":[{"head":[{"list_total_count":20},{"RESULT":{...}}]},{"row":[...]}]}
// 없음/오류: {"RESULT":{"CODE":"INFO-200","MESSAGE":"해당하는 데이터가 없습니다."}}

private struct NEISResult: Decodable {
    let CODE: String
    let MESSAGE: String
}

private struct NEISHead: Decodable {
    let list_total_count: Int?
    let RESULT: NEISResult?
}

private struct NEISSection<Row: Decodable>: Decodable {
    let head: [NEISHead]?
    let row: [Row]?
}

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private struct Envelope<Row: Decodable>: Decodable {
    var rows: [Row] = []
    var totalCount = 0
    var result: NEISResult?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyKey.self)
        for key in container.allKeys {
            if key.stringValue == "RESULT" {
                result = try container.decode(NEISResult.self, forKey: key)
                continue
            }
            let sections = try container.decode([NEISSection<Row>].self, forKey: key)
            for section in sections {
                for head in section.head ?? [] {
                    if let count = head.list_total_count { totalCount = count }
                    if let headResult = head.RESULT { result = headResult }
                }
                if let row = section.row { rows = row }
            }
        }
    }
}

// MARK: - 행(Row) 정의 — 실제 NEIS 응답 필드명 그대로

struct SchoolRow: Decodable {
    let ATPT_OFCDC_SC_CODE: String
    let ATPT_OFCDC_SC_NM: String?
    let SD_SCHUL_CODE: String
    let SCHUL_NM: String
    let SCHUL_KND_SC_NM: String?
    let LCTN_SC_NM: String?
    let ORG_RDNMA: String?
    let ORG_TELNO: String?
    let HMPG_ADRES: String?
    let COEDU_SC_NM: String?
    let FOND_SC_NM: String?
}

struct MealRow: Decodable {
    let MMEAL_SC_CODE: String
    let MMEAL_SC_NM: String?
    let MLSV_YMD: String
    let DDISH_NM: String?
    let ORPLC_INFO: String?
    let CAL_INFO: String?
    let NTR_INFO: String?
}

struct TimetableRow: Decodable {
    let ALL_TI_YMD: String
    let PERIO: String
    let ITRT_CNTNT: String?
}

struct ScheduleRow: Decodable {
    let AA_YMD: String
    let EVENT_NM: String
    let EVENT_CNTNT: String?
    let SBTR_DD_SC_NM: String?
    let ONE_GRADE_EVENT_YN: String?
    let TW_GRADE_EVENT_YN: String?
    let THREE_GRADE_EVENT_YN: String?
    let FR_GRADE_EVENT_YN: String?
    let FIV_GRADE_EVENT_YN: String?
    let SIX_GRADE_EVENT_YN: String?
}

struct ClassRow: Decodable {
    let GRADE: String?
    let CLASS_NM: String?
}
