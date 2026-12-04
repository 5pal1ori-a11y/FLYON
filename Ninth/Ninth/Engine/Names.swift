import Foundation

/// 이름·구단 데이터. 전부 가상이다(실제 구단명·로고·선수 이름을 넣지 않는다).
enum Names {
    static let surnames = ["김", "이", "박", "최", "정", "강", "조", "윤", "장", "임", "한", "오", "서", "신", "권", "황", "안", "송", "류", "홍",
                           "전", "고", "문", "양", "손", "배", "백", "허", "유", "남", "심", "노", "하", "곽", "성", "차", "주", "우", "구", "민"]
    static let givenA = ["도", "민", "서", "지", "현", "준", "태", "승", "재", "시", "하", "유", "성", "건", "동", "우", "정", "영", "선", "은",
                         "주", "진", "상", "기", "강", "한", "규", "찬", "예", "수"]
    static let givenB = ["윤", "준", "호", "우", "현", "민", "혁", "빈", "원", "환", "훈", "석", "진", "영", "수", "찬", "성", "율", "겸", "후",
                         "오", "람", "결", "솔", "별", "엽", "근", "욱", "표", "한"]

    static let firstEN = ["Aaron", "Blake", "Caleb", "Dante", "Elias", "Felix", "Gavin", "Hugo", "Isaac", "Jonah", "Kellan", "Leo", "Marco", "Nolan",
                          "Owen", "Pablo", "Quinn", "Rafael", "Silas", "Tobias", "Ulises", "Victor", "Wyatt", "Xavier", "Yusei", "Zane", "Emilio",
                          "Darius", "Mateo", "Kenji", "Luca", "Andre", "Ronan", "Tyson", "Javier", "Cody", "Milo", "Reid", "Santino", "Wes"]
    static let lastEN = ["Alder", "Brooks", "Castell", "Dawson", "Easton", "Farrow", "Granger", "Holt", "Ibarra", "Jensen", "Kessler", "Lindqvist",
                         "Marlowe", "Navarro", "Okafor", "Pruitt", "Quintero", "Rourke", "Santoro", "Thorne", "Underhill", "Valdez", "Whitlock",
                         "Yamada", "Zeller", "Abbot", "Brennan", "Calloway", "Delacroix", "Ellery", "Fontaine", "Guerra", "Hartwell", "Ishida",
                         "Kovac", "Lachance", "Mercer", "Novak", "Ostrander", "Paredes"]

    static let regions = ["서울", "경기", "인천", "강원", "충청", "전라", "경상", "부산", "대구", "광주", "대전", "제주"]
    static let schoolRoots = ["한빛", "새솔", "누리", "가온", "다온", "푸른", "한결", "솔뫼", "마루", "아라", "미르", "새벽", "늘봄", "바른", "큰별", "이든"]
    static let colleges = ["한강대", "동해대", "서라벌대", "금강대", "한밭대", "달구벌대", "빛고을대", "새미르대"]
    static let indyTeams = ["파주 프런티어스", "연천 호라이즌", "고양 스파크스", "가평 마운틴스", "성남 드리머스", "포천 스톤스"]
    static let managers = ["장태수", "문기현", "고영호", "배상철", "허준기", "남궁혁", "심재훈", "곽동원", "Hal Brennan", "Tony Mercer", "Luis Guerra", "Ray Holt"]

    struct TeamSeed {
        let city: String
        let nick: String
        let short: String
        let hue: Double
    }

    static let koreaTeams: [TeamSeed] = [
        TeamSeed(city: "서울", nick: "타이탄즈", short: "TTN", hue: 0.60),
        TeamSeed(city: "서울", nick: "나이츠", short: "KNT", hue: 0.02),
        TeamSeed(city: "인천", nick: "웨이브", short: "WAV", hue: 0.55),
        TeamSeed(city: "수원", nick: "파이어니어스", short: "PIO", hue: 0.75),
        TeamSeed(city: "성남", nick: "레이븐스", short: "RVN", hue: 0.70),
        TeamSeed(city: "대전", nick: "코메츠", short: "CMT", hue: 0.08),
        TeamSeed(city: "대구", nick: "팔콘스", short: "FAL", hue: 0.58),
        TeamSeed(city: "광주", nick: "스톰", short: "STM", hue: 0.98),
        TeamSeed(city: "부산", nick: "샤크스", short: "SHK", hue: 0.50),
        TeamSeed(city: "창원", nick: "아이언스", short: "IRN", hue: 0.40)
    ]

    static let majorTeams: [TeamSeed] = [
        TeamSeed(city: "뉴욕", nick: "엠파이어스", short: "NYE", hue: 0.62),
        TeamSeed(city: "보스턴", nick: "하버스", short: "BOH", hue: 0.99),
        TeamSeed(city: "시카고", nick: "윈드", short: "CHW", hue: 0.57),
        TeamSeed(city: "토론토", nick: "노던스", short: "TOR", hue: 0.63),
        TeamSeed(city: "애틀랜타", nick: "피닉스", short: "ATL", hue: 0.04),
        TeamSeed(city: "마이애미", nick: "타이드", short: "MIA", hue: 0.48),
        TeamSeed(city: "휴스턴", nick: "로켓티어스", short: "HOU", hue: 0.07),
        TeamSeed(city: "댈러스", nick: "론스타즈", short: "DAL", hue: 0.66),
        TeamSeed(city: "덴버", nick: "서밋츠", short: "DEN", hue: 0.78),
        TeamSeed(city: "시애틀", nick: "오르카스", short: "SEA", hue: 0.52),
        TeamSeed(city: "샌프란시스코", nick: "포그", short: "SFF", hue: 0.09),
        TeamSeed(city: "로스앤젤레스", nick: "선셋츠", short: "LAS", hue: 0.60)
    ]

    static func korean(_ rng: inout SeededRNG) -> String {
        rng.pick(surnames) + rng.pick(givenA) + rng.pick(givenB)
    }

    static func english(_ rng: inout SeededRNG) -> String {
        rng.pick(firstEN) + " " + rng.pick(lastEN)
    }

    static func school(_ rng: inout SeededRNG) -> String { rng.pick(schoolRoots) + "고" }
}
