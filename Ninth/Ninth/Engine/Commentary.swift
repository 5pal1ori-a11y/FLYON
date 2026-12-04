import Foundation

/// 캐스터 스타일 중계·뉴스 문장.
/// 원칙: 엔진이 확정한 이벤트만 입력으로 받는다. 여기서 경기 결과를 만들거나 바꾸지 않으며,
/// 문장 선택에 쓰는 난수도 경기 난수와 분리되어 있다(시드 + 이벤트 번호).
enum Commentary {
    static func line(_ e: MatchEvent, seed: UInt64, awayName: String, homeName: String, extra: String = "") -> String {
        var r = SeededRNG(seed: SeededRNG.mix(seed, UInt64(e.id), 77))
        let b = e.batter
        let p = e.pitcher
        var s: String
        switch e.kind {
        case .inningStart:
            let team = e.top ? awayName : homeName
            return "\(e.inning)회\(e.top ? "초" : "말"), \(team)의 공격입니다."
        case .gameEnd:
            if e.away == e.home { return "경기 종료! \(e.away) 대 \(e.home), 무승부로 끝납니다." }
            let w = e.away > e.home ? awayName : homeName
            return "경기 종료! \(w)의 승리입니다. 최종 스코어 \(e.away) 대 \(e.home)."
        case .pitchingChange:
            return "투수 교체입니다. \(extra) 내려가고 \(p) 올라옵니다."
        case .strikeout:
            s = r.pick(["\(p) 와인드업, 헛스윙 삼진! \(b) 물러납니다.",
                        "바깥쪽 꽉 찬 공! \(b) 루킹 삼진입니다.",
                        "\(e.pitches)구 승부 끝에 삼진! \(p)의 승리입니다."])
        case .walk:
            s = r.pick(["볼넷입니다. \(b) 침착하게 골라냈습니다.", "\(p) 제구가 흔들립니다. \(b) 볼넷으로 걸어 나갑니다."])
        case .ibb:
            s = "벤치에서 사인이 나옵니다. \(b) 고의사구로 내보냅니다."
        case .hbp:
            s = "몸에 맞는 공! \(b) 1루로 걸어 나갑니다."
        case .single:
            s = r.pick(["쳤습니다! 깨끗한 안타! \(b) 1루에 나갑니다.", "\(b) 받아쳤습니다, 내야를 빠져나가는 안타!", "밀어친 타구, 외야 앞에 떨어집니다. 안타!"])
        case .double:
            s = r.pick(["타격했습니다! 우중간을 가르는 타구! \(b) 2루타!", "좌익선상 깊숙한 타구! \(b) 여유 있게 2루까지!"])
        case .triple:
            s = "외야 깊숙이 굴러갑니다! \(b) 3루까지 달립니다, 3루타!"
        case .homer:
            s = r.pick(["큽니다, 큽니다! 담장을 넘어갑니다! \(b)의 홈런!", "\(b) 제대로 걸렸습니다! 쭉쭉 뻗어 갑니다, 홈런!", "타구 높이 뜹니다! 넘어갔습니다! \(b) 아치를 그립니다!"])
        case .groundout:
            s = r.pick(["내야 땅볼, 1루 송구 아웃입니다.", "\(b) 땅볼로 물러납니다."])
        case .flyout:
            s = r.pick(["높이 뜬 타구, 외야수 자리 잡고 잡아냅니다.", "외야 뒤로 달려갑니다! 펜스 앞에서 잡아냅니다!"])
        case .lineout:
            s = "잘 맞은 타구! 하지만 야수 정면, 직선타 아웃입니다."
        case .popout:
            s = "내야에 높이 뜬 공, 가볍게 처리합니다."
        case .doublePlay:
            s = "땅볼! 2루 거쳐 1루까지, 병살타입니다!"
        case .fieldersChoice:
            s = "땅볼, 2루에서 선행 주자 아웃. \(b) 1루에 살았습니다."
        case .sacFly:
            s = "외야 뜬공, 3루 주자 태그업! 홈인! \(b)의 희생플라이입니다."
        case .sacBunt:
            s = "\(b) 번트 댑니다. 주자를 보내는 희생 번트 성공."
        case .buntFail:
            s = "번트 실패! \(b) 주자를 보내지 못하고 아웃됩니다."
        case .error:
            s = "아, 실책입니다! \(b) 그 사이 1루에 나갑니다."
        case .stolenBase:
            s = "\(b) 스타트! 2루 송구, 세이프! 도루 성공입니다."
        case .caughtStealing:
            s = "\(b) 뛰었습니다! 포수 송구, 아웃! 도루 실패입니다."
        }
        if e.runs > 0 {
            let who = e.top ? awayName : homeName
            s += e.runs >= 4 ? " 만루 홈런! 4점이 들어옵니다!" : " \(who) \(e.runs)점 추가! \(e.away) 대 \(e.home)."
        }
        return s
    }

    /// 경기 후 뉴스 제목 — 확정된 경기 결과만 사용한다.
    static func headline(_ res: MatchResult, seed: UInt64) -> String {
        var r = SeededRNG(seed: SeededRNG.mix(seed, 991))
        let a = res.away
        let h = res.home
        if a.runs == h.runs { return "\(a.name)·\(h.name), \(res.innings)회 접전 끝 \(a.runs)-\(h.runs) 무승부" }
        let w = a.runs > h.runs ? a : h
        let l = a.runs > h.runs ? h : a
        let diff = w.runs - l.runs
        let star = w.lineup.max { ($0.line.hr * 3 + $0.line.h + $0.line.rbi) < ($1.line.hr * 3 + $1.line.h + $1.line.rbi) }
        var tail = ""
        if let s = star, s.line.h >= 2 || s.line.hr >= 1 {
            tail = s.line.hr > 0 ? " — \(s.name) 홈런 포함 \(s.line.h)안타 \(s.line.rbi)타점" : " — \(s.name) \(s.line.h)안타 맹타"
        }
        if l.runs == 0 { return "\(w.name), \(l.name)에 \(w.runs)-0 영봉승" + tail }
        if diff >= 7 { return "\(w.name) 타선 폭발, \(l.name)를 \(w.runs)-\(l.runs)로 대파" + tail }
        if diff == 1 { return r.pick(["\(w.name), \(l.name)에 \(w.runs)-\(l.runs) 한 점 차 신승", "\(w.name) 짜릿한 한 점 차 승리, \(w.runs)-\(l.runs)"]) + tail }
        return "\(w.name), \(l.name) 꺾고 \(w.runs)-\(l.runs) 승리" + tail
    }
}
