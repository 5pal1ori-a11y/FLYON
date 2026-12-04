import Foundation

// CI용 엔진 검증 실행 파일: 밸런스 통계, 재현 테스트, 장기 리그·커리어 시뮬레이션.
// swiftc Ninth/Ninth/Engine/*.swift Ninth/EngineCheck/main.swift -o ninthcheck
let started = Date()
let report = EngineCheck.run(games: 600, seasons: 3, careerYears: 75)
for line in report.lines { print(line) }
print(String(format: "소요 시간 %.1f초", Date().timeIntervalSince(started)))
print(report.ok ? "ENGINE CHECK OK" : "ENGINE CHECK FAILED")
exit(report.ok ? 0 : 1)
