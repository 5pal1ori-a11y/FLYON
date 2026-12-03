import SwiftUI

/// 게임에 나오는 이름·구단·코치는 모두 가상의 것이다. (실존 인물·구단과 무관)
enum GameData {

    // MARK: 팀 로고

    static let logoSymbols = ["⚾️", "🦅", "🐯", "🐉", "🦁", "🐻", "🦈", "🐺", "🔥", "⚡️", "🌟", "👑", "🚀", "🌊", "🦄", "🛡️"]

    static let logoColors: [Color] = [
        Color(red: 0.16, green: 0.45, blue: 0.95),
        Color(red: 0.93, green: 0.26, blue: 0.30),
        Color(red: 0.13, green: 0.65, blue: 0.45),
        Color(red: 0.98, green: 0.62, blue: 0.15),
        Color(red: 0.56, green: 0.36, blue: 0.95),
        Color(red: 0.10, green: 0.14, blue: 0.28),
        Color(red: 0.92, green: 0.36, blue: 0.68),
        Color(red: 0.10, green: 0.66, blue: 0.78),
    ]

    // MARK: 가상 구단

    static let highSchools = ["한빛고", "새솔고", "푸른숲고", "미르고", "가온고", "다솜고", "나래고", "해람고", "늘봄고", "초롱고"]
    static let koreanClubs = ["서울 썬더스", "부산 웨이브즈", "대구 호크스", "광주 피닉스", "대전 코멧츠", "인천 샤크스", "수원 나이츠", "창원 울브즈", "울산 타이탄즈", "청주 팰컨스"]
    static let usClubs = ["뉴욕 스카이라이너스", "LA 선셋츠", "시카고 블리자즈", "보스턴 하버스", "텍사스 머스탱스", "시애틀 오르카스", "마이애미 플라밍고스", "덴버 서밋츠"]

    // MARK: 선수 이름

    static let familyNames = ["김", "이", "박", "최", "정", "강", "조", "윤", "장", "임", "한", "오", "서", "신", "권", "황", "안", "송", "류", "홍"]
    static let givenNames = ["도윤", "하준", "시우", "건우", "태양", "한결", "산", "이든", "로운", "바다", "하람", "새벽", "찬", "율", "단우", "강산", "마루", "우람", "한별", "보람", "다온", "라온", "솔", "가람", "누리", "슬찬", "힘찬", "빛찬", "아람", "겨레"]

    static func randomName() -> String {
        (familyNames.randomElement() ?? "김") + (givenNames.randomElement() ?? "하준")
    }

    // MARK: 코치 (등급별 4명, 모두 이름과 고유 스킬이 다르다)

    static let coaches: [Coach] = [
        // S
        Coach(id: "s1", name: "백두산", title: "전설의 감독", grade: .s, emoji: "🧙‍♂️", skillName: "명장의 눈", effect: .successAll(12)),
        Coach(id: "s2", name: "천마루", title: "육성의 신", grade: .s, emoji: "🦸‍♂️", skillName: "황금 커리큘럼", effect: .gainAll(2)),
        Coach(id: "s3", name: "한불꽃", title: "승부사", grade: .s, emoji: "🔥", skillName: "각성의 순간", effect: .greatChance(15)),
        Coach(id: "s4", name: "노을빛", title: "철인 트레이너", grade: .s, emoji: "🦾", skillName: "지옥의 스프링캠프", effect: .extraTraining(3)),
        // A
        Coach(id: "a1", name: "강타석", title: "타격·구속 코치", grade: .a, emoji: "💪", skillName: "풀스윙 이론", effect: .gainSkill(.power, 2)),
        Coach(id: "a2", name: "정밀한", title: "정확도 코치", grade: .a, emoji: "🎯", skillName: "핀포인트", effect: .gainSkill(.accuracy, 2)),
        Coach(id: "a3", name: "안다침", title: "재활 코치", grade: .a, emoji: "🩹", skillName: "안전 제일", effect: .failGuard(45)),
        Coach(id: "a4", name: "금협상", title: "슈퍼 에이전트", grade: .a, emoji: "💼", skillName: "대박 계약", effect: .salaryBonus(30)),
        // B
        Coach(id: "b1", name: "변화무", title: "기술 코치", grade: .b, emoji: "🌀", skillName: "마구 연구소", effect: .gainSkill(.technique, 1)),
        Coach(id: "b2", name: "철벽수", title: "수비 코치", grade: .b, emoji: "🧤", skillName: "천 번의 펑고", effect: .gainSkill(.defense, 1)),
        Coach(id: "b3", name: "별모아", title: "홍보 팀장", grade: .b, emoji: "⭐️", skillName: "스타 마케팅", effect: .starBonus(30)),
        Coach(id: "b4", name: "큰경기", title: "경기 운영 코치", grade: .b, emoji: "🏟️", skillName: "빅게임 플랜", effect: .seasonBoost(4)),
        // C
        Coach(id: "c1", name: "마음편", title: "멘탈 코치", grade: .c, emoji: "🧘", skillName: "평정심", effect: .successSkill(.mental, 15)),
        Coach(id: "c2", name: "달려라", title: "주루·체력 코치", grade: .c, emoji: "🏃", skillName: "인터벌 러닝", effect: .successSkill(.physical, 15)),
        Coach(id: "c3", name: "오래가", title: "컨디셔닝 코치", grade: .c, emoji: "🥗", skillName: "롱런 식단", effect: .agingSlow(40)),
        Coach(id: "c4", name: "차분히", title: "수석 코치", grade: .c, emoji: "📋", skillName: "기본기 점검", effect: .successAll(5)),
        // D
        Coach(id: "d1", name: "힘내라", title: "웨이트 보조", grade: .d, emoji: "🏋️", skillName: "한 세트 더", effect: .successSkill(.power, 10)),
        Coach(id: "d2", name: "잘보자", title: "전력 분석원", grade: .d, emoji: "🔍", skillName: "영상 분석", effect: .successSkill(.technique, 10)),
        Coach(id: "d3", name: "꼭잡아", title: "수비 보조", grade: .d, emoji: "🥎", skillName: "글러브 길들이기", effect: .successSkill(.defense, 10)),
        Coach(id: "d4", name: "운좋아", title: "행운의 매니저", grade: .d, emoji: "🍀", skillName: "네잎클로버", effect: .greatChance(4)),
        // E
        Coach(id: "e1", name: "나신입", title: "신입 코치", grade: .e, emoji: "🐣", skillName: "열정 하나", effect: .successAll(2)),
        Coach(id: "e2", name: "물당번", title: "불펜 보조", grade: .e, emoji: "🚰", skillName: "수분 보충", effect: .failGuard(10)),
        Coach(id: "e3", name: "공줍기", title: "훈련 보조", grade: .e, emoji: "🧺", skillName: "볼보이 출신", effect: .successSkill(.accuracy, 6)),
        Coach(id: "e4", name: "응원해", title: "응원 단장", grade: .e, emoji: "📣", skillName: "목청껏 응원", effect: .starBonus(8)),
    ]

    static func coach(_ id: String) -> Coach? { coaches.first { $0.id == id } }

    /// 코치 뽑기 확률(%). 화면에 그대로 공개한다.
    static let pullRates: [(Grade, Int)] = [(.s, 2), (.a, 8), (.b, 15), (.c, 25), (.d, 25), (.e, 25)]
    static let pullCost = 100
    static let pullTenCost = 900
    static let maxEquipped = 3
    static let maxCoachLevel = 5

    // MARK: 스카우트

    /// 유망주 잠재력 확률(%)
    static let potentialRates: [(Grade, Int)] = [(.s, 3), (.a, 10), (.b, 22), (.c, 30), (.d, 22), (.e, 13)]
    static let scoutRefreshCost = 30
    static let maxRoster = 6
    static let baseTraining = 12

    static func roll(_ table: [(Grade, Int)]) -> Grade {
        let total = table.reduce(0) { $0 + $1.1 }
        var r = Int.random(in: 0..<max(total, 1))
        for (g, w) in table {
            if r < w { return g }
            r -= w
        }
        return .e
    }
}
